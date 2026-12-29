//! Direct NVENC encoder loaded from nvEncodeAPI64.dll.
//!
//! This module deliberately uses only the stable v11 NVENC ABI. No NVIDIA SDK
//! headers or import libraries are required at build time, which also lets a
//! Hyper-V GPU-P guest discover the driver copy in HostDriverStore.

#![allow(unsafe_op_in_unsafe_fn)]

use std::{
    collections::HashMap,
    ffi::{CStr, c_void},

    path::{Path, PathBuf},
    sync::OnceLock,
    time::{Duration, Instant},
};

use anyhow::{Result, anyhow, bail};
use windows::{
    Win32::{
        Foundation::{HMODULE, LUID},
        Graphics::{
            Direct3D11::{ID3D11Device, ID3D11Texture2D},
            Dxgi::{Common::{DXGI_FORMAT_AYUV, DXGI_FORMAT_NV12}, CreateDXGIFactory1, IDXGIFactory1},
        },
        System::LibraryLoader::{GetProcAddress, LoadLibraryW},
    },
    core::{GUID, HSTRING, Interface, PCSTR},
};

use crate::{
    encode::{BitstreamNormalizer, EncOptions, Encoded},
    mf::Codec,
};

const NVENCAPI_MAJOR_VERSION: u32 = 11;
const NVENCAPI_MINOR_VERSION: u32 = 0;
const NVENCAPI_VERSION: u32 = NVENCAPI_MAJOR_VERSION | (NVENCAPI_MINOR_VERSION << 24);
const NVENC_INFINITE_GOPLENGTH: u32 = u32::MAX;
const NV_ENC_SUCCESS: i32 = 0;
const NV_ENC_ERR_NEED_MORE_INPUT: i32 = 17;
const NV_ENC_ERR_ENCODER_BUSY: i32 = 18;
const NV_ENC_DEVICE_TYPE_DIRECTX: u32 = 0;
const NV_ENC_INPUT_RESOURCE_TYPE_DIRECTX: u32 = 0;
const NV_ENC_INPUT_IMAGE: u32 = 0;
const NV_ENC_PARAMS_RC_CBR: u32 = 2;
const NV_ENC_BUFFER_FORMAT_NV12: u32 = 1;
const NV_ENC_BUFFER_FORMAT_AYUV: u32 = 0x0400_0000;
const NV_ENC_PIC_FLAG_FORCEIDR: u32 = 2;
const NV_ENC_PIC_FLAG_OUTPUT_SPSPPS: u32 = 4;
const NV_ENC_PIC_STRUCT_FRAME: u32 = 1;
const NV_ENC_TUNING_INFO_ULTRA_LOW_LATENCY: u32 = 3;
const NV_ENCODE_API_FUNCTION_LIST_VER: u32 = struct_version(2);
const NV_ENC_OPEN_ENCODE_SESSION_EX_PARAMS_VER: u32 = struct_version(1);
const NV_ENC_INITIALIZE_PARAMS_VER: u32 = struct_version_flag(5);
const NV_ENC_CONFIG_VER: u32 = struct_version_flag(7);
const NV_ENC_PRESET_CONFIG_VER: u32 = struct_version_flag(4);
const NV_ENC_PIC_PARAMS_VER: u32 = struct_version_flag(4);
const NV_ENC_RC_PARAMS_VER: u32 = struct_version(1);
const NV_ENC_LOCK_BITSTREAM_VER: u32 = struct_version(1);
const NV_ENC_CREATE_BITSTREAM_BUFFER_VER: u32 = struct_version(1);
const NV_ENC_REGISTER_RESOURCE_VER: u32 = struct_version(3);
const NV_ENC_MAP_INPUT_RESOURCE_VER: u32 = struct_version(4);
const NV_ENC_RECONFIGURE_PARAMS_VER: u32 = struct_version_flag(1);

const NV_ENC_CODEC_H264_GUID: GUID = GUID::from_values(
    0x6bc82762, 0x4e63, 0x4ca4, [0xaa, 0x85, 0x1e, 0x50, 0xf3, 0x21, 0xf6, 0xbf],
);
const NV_ENC_CODEC_HEVC_GUID: GUID = GUID::from_values(
    0x790cdc88, 0x4522, 0x4d7b, [0x94, 0x25, 0xbd, 0xa9, 0x97, 0x5f, 0x76, 0x03],
);
const NV_ENC_HEVC_PROFILE_FREXT_GUID: GUID = GUID::from_values(
    0x51ec32b5, 0x1b4c, 0x453c, [0x9c, 0xbd, 0xb6, 0x16, 0xbd, 0x62, 0x13, 0x41],
);
const NV_ENC_PRESET_P1_GUID: GUID = GUID::from_values(
    0xfc0a8d3e, 0x45f8, 0x4cf8, [0x80, 0xc7, 0x29, 0x88, 0x71, 0x59, 0x0e, 0xbf],
);
const NV_ENC_PRESET_P2_GUID: GUID = GUID::from_values(
    0xf581cfb8, 0x88d6, 0x4381, [0x93, 0xf0, 0xdf, 0x13, 0xf9, 0xc2, 0x7d, 0xab],
);
const NV_ENC_PRESET_P3_GUID: GUID = GUID::from_values(
    0x36850110, 0x3a07, 0x441f, [0x94, 0xd5, 0x36, 0x70, 0x63, 0x1f, 0x91, 0xf6],
);
const NV_ENC_PRESET_P4_GUID: GUID = GUID::from_values(
    0x90a7b826, 0xdf06, 0x4862, [0xb9, 0xd2, 0xcd, 0x6d, 0x73, 0xa0, 0x86, 0x81],
);

type NvencStatus = i32;
type NvencPtr = *mut c_void;
type NvencInputPtr = *mut c_void;
type NvencOutputPtr = *mut c_void;
type NvencRegisteredPtr = *mut c_void;

#[repr(C)]
#[derive(Clone, Copy)]
#[allow(dead_code)]
struct NvencHintCounts {
    counts: u32,
    reserved: [u32; 3],
}

#[repr(C)]
#[derive(Clone, Copy)]
#[allow(dead_code)]
struct NvencQp {
    qp_inter_p: u32,
    qp_inter_b: u32,
    qp_intra: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
#[allow(dead_code)]
struct NvencRcParams {
    version: u32,
    rate_control_mode: u32,
    const_qp: NvencQp,
    average_bit_rate: u32,
    max_bit_rate: u32,
    vbv_buffer_size: u32,
    vbv_initial_delay: u32,
    flags: u32,
    min_qp: NvencQp,
    max_qp: NvencQp,
    initial_rc_qp: NvencQp,
    temporal_layer_idx_mask: u32,
    temporal_layer_qp: [u8; 8],
    target_quality: u8,
    target_quality_lsb: u8,
    lookahead_depth: u16,
    low_delay_key_frame_scale: u8,
    reserved1: [u8; 3],
    qp_map_mode: u32,
    multi_pass: u32,
    alpha_layer_bitrate_ratio: u32,
    reserved: [u32; 5],
}

#[repr(C)]
#[derive(Clone, Copy)]
#[allow(dead_code)]
struct NvencHevcConfig {
    level: u32,
    tier: u32,
    min_cu_size: u32,
    max_cu_size: u32,
    flags: u32,
    idr_period: u32,
    intra_refresh_period: u32,
    intra_refresh_cnt: u32,
    max_num_ref_frames_in_dpb: u32,
    ltr_num_frames: u32,
    vps_id: u32,
    sps_id: u32,
    pps_id: u32,
    slice_mode: u32,
    slice_mode_data: u32,
    max_temporal_layers_minus1: u32,
    hevc_vui_parameters: [u32; 28],
    ltr_trust_mode: u32,
    use_b_frames_as_ref: u32,
    num_ref_l0: u32,
    num_ref_l1: u32,
    reserved1: [u32; 214],
    reserved2: [*mut c_void; 64],
}

#[repr(C)]
#[derive(Clone, Copy)]
#[allow(dead_code)]
struct NvencConfig {
    version: u32,
    profile_guid: GUID,
    gop_length: u32,
    frame_interval_p: i32,
    mono_chrome_encoding: u32,
    frame_field_mode: u32,
    mv_precision: u32,
    rc_params: NvencRcParams,
    codec_config: [u8; 1792],
    reserved: [u32; 278],
    reserved2: [*mut c_void; 64],
}

#[repr(C)]
#[derive(Clone, Copy)]
#[allow(dead_code)]
struct NvencOpenSession {
    version: u32,
    device_type: u32,
    device: NvencPtr,
    reserved: NvencPtr,
    api_version: u32,
    reserved1: [u32; 253],
    reserved2: [*mut c_void; 64],
}

#[repr(C)]
#[derive(Clone, Copy)]
#[allow(dead_code)]
struct NvencInitialize {
    version: u32,
    encode_guid: GUID,
    preset_guid: GUID,
    encode_width: u32,
    encode_height: u32,
    dar_width: u32,
    dar_height: u32,
    frame_rate_num: u32,
    frame_rate_den: u32,
    enable_encode_async: u32,
    enable_ptd: u32,
    flags: u32,
    priv_data_size: u32,
    priv_data: NvencPtr,
    encode_config: *mut NvencConfig,
    max_encode_width: u32,
    max_encode_height: u32,
    max_me_hint_counts_per_block: [NvencHintCounts; 2],
    tuning_info: u32,
    reserved: [u32; 288],
    reserved2: [*mut c_void; 64],
}

#[repr(C)]
#[derive(Clone, Copy)]
#[allow(dead_code)]
struct NvencPresetConfig {
    version: u32,
    preset_cfg: NvencConfig,
    reserved1: [u32; 255],
    reserved2: [*mut c_void; 64],
}

#[repr(C)]
#[derive(Clone, Copy)]
#[allow(dead_code)]
struct NvencReconfigure {
    version: u32,
    reinit: NvencInitialize,
    flags: u32,
}

#[repr(C)]
#[derive(Clone, Copy)]
#[allow(dead_code)]
struct NvencPic {
    version: u32,
    input_width: u32,
    input_height: u32,
    input_pitch: u32,
    encode_pic_flags: u32,
    frame_idx: u32,
    input_time_stamp: u64,
    input_duration: u64,
    input_buffer: NvencInputPtr,
    output_bitstream: NvencOutputPtr,
    completion_event: NvencPtr,
    buffer_fmt: u32,
    picture_struct: u32,
    picture_type: u32,
    codec_pic_params: NvencCodecPicParams,
    me_hint_counts_per_block: [NvencHintCounts; 2],
    me_external_hints: NvencPtr,
    reserved1: [u32; 6],
    reserved2: [*mut c_void; 2],
    qp_delta_map: *mut i8,
    qp_delta_map_size: u32,
    reserved_bit_fields: u32,
    me_hint_ref_pic_dist: [u16; 2],
    alpha_buffer: NvencInputPtr,
    reserved3: [u32; 286],
    reserved4: [*mut c_void; 59],
}

#[repr(C)]
#[derive(Clone, Copy)]
#[allow(dead_code)]
struct NvencRegisterResource {
    version: u32,
    resource_type: u32,
    width: u32,
    height: u32,
    pitch: u32,
    sub_resource_index: u32,
    resource_to_register: NvencPtr,
    registered_resource: NvencRegisteredPtr,
    buffer_format: u32,
    buffer_usage: u32,
    reserved1: [u32; 247],
    reserved2: [*mut c_void; 62],
}

#[repr(C)]
#[derive(Clone, Copy)]
#[allow(dead_code)]
struct NvencMapResource {
    version: u32,
    sub_resource_index: u32,
    input_resource: NvencPtr,
    registered_resource: NvencRegisteredPtr,
    mapped_resource: NvencInputPtr,
    mapped_buffer_fmt: u32,
    reserved1: [u32; 251],
    reserved2: [*mut c_void; 63],
}

#[repr(C, align(8))]
#[derive(Clone, Copy)]
#[allow(dead_code)]
struct NvencCodecPicParams([u8; 1536]);

#[repr(C)]
#[derive(Clone, Copy)]
#[allow(dead_code)]
struct NvencCreateBitstream {
    version: u32,
    size: u32,
    memory_heap: u32,
    reserved: u32,
    bitstream_buffer: NvencOutputPtr,
    bitstream_buffer_ptr: NvencPtr,
    reserved1: [u32; 58],
    reserved2: [*mut c_void; 64],
}

#[repr(C)]
#[derive(Clone, Copy)]
#[allow(dead_code)]
struct NvencLockBitstream {
    version: u32,
    flags: u32,
    output_bitstream: NvencOutputPtr,
    slice_offsets: *mut u32,
    frame_idx: u32,
    hw_encode_status: u32,
    num_slices: u32,
    bitstream_size_in_bytes: u32,
    output_time_stamp: u64,
    output_duration: u64,
    bitstream_buffer_ptr: *mut u8,
    picture_type: u32,
    picture_struct: u32,
    frame_avg_qp: u32,
    frame_satd: u32,
    ltr_frame_idx: u32,
    ltr_frame_bitmap: u32,
    reserved: [u32; 13],
    intra_mb_count: u32,
    inter_mb_count: u32,
    average_mv_x: i32,
    average_mv_y: i32,
    alpha_layer_size_in_bytes: u32,
    reserved1: [u32; 218],
    reserved2: [*mut c_void; 64],
}

type VoidFn = unsafe extern "system" fn();
type OpenSessionFn = unsafe extern "system" fn(NvencPtr, u32, *mut NvencPtr) -> NvencStatus;
type OpenSessionExFn = unsafe extern "system" fn(*mut NvencOpenSession, *mut NvencPtr) -> NvencStatus;
type GetEncodeGuidCountFn = unsafe extern "system" fn(NvencPtr, *mut u32) -> NvencStatus;
type GetEncodeGuidsFn = unsafe extern "system" fn(NvencPtr, *mut GUID, u32, *mut u32) -> NvencStatus;
type GetInputFormatCountFn = unsafe extern "system" fn(NvencPtr, GUID, *mut u32) -> NvencStatus;
type GetInputFormatsFn = unsafe extern "system" fn(NvencPtr, GUID, *mut u32, u32, *mut u32) -> NvencStatus;
type GetPresetConfigExFn = unsafe extern "system" fn(NvencPtr, GUID, GUID, u32, *mut NvencPresetConfig) -> NvencStatus;
type InitializeFn = unsafe extern "system" fn(NvencPtr, *mut NvencInitialize) -> NvencStatus;
type CreateBitstreamFn = unsafe extern "system" fn(NvencPtr, *mut NvencCreateBitstream) -> NvencStatus;
type DestroyBitstreamFn = unsafe extern "system" fn(NvencPtr, NvencOutputPtr) -> NvencStatus;
type EncodePictureFn = unsafe extern "system" fn(NvencPtr, *mut NvencPic) -> NvencStatus;
type LockBitstreamFn = unsafe extern "system" fn(NvencPtr, *mut NvencLockBitstream) -> NvencStatus;
type UnlockBitstreamFn = unsafe extern "system" fn(NvencPtr, NvencOutputPtr) -> NvencStatus;
type MapResourceFn = unsafe extern "system" fn(NvencPtr, *mut NvencMapResource) -> NvencStatus;
type UnmapResourceFn = unsafe extern "system" fn(NvencPtr, NvencInputPtr) -> NvencStatus;
type DestroyEncoderFn = unsafe extern "system" fn(NvencPtr) -> NvencStatus;
type RegisterResourceFn = unsafe extern "system" fn(NvencPtr, *mut NvencRegisterResource) -> NvencStatus;
type UnregisterResourceFn = unsafe extern "system" fn(NvencPtr, NvencRegisteredPtr) -> NvencStatus;
type ReconfigureFn = unsafe extern "system" fn(NvencPtr, *mut NvencReconfigure) -> NvencStatus;

#[repr(C)]
#[allow(dead_code)]
struct NvencFunctionList {
    version: u32,
    reserved: u32,
    nv_enc_open_encode_session: OpenSessionFn,
    nv_enc_get_encode_guid_count: GetEncodeGuidCountFn,
    nv_enc_get_encode_profile_guid_count: VoidFn,
    nv_enc_get_encode_profile_guids: VoidFn,
    nv_enc_get_encode_guids: GetEncodeGuidsFn,
    nv_enc_get_input_format_count: GetInputFormatCountFn,
    nv_enc_get_input_formats: GetInputFormatsFn,
    nv_enc_get_encode_caps: VoidFn,
    nv_enc_get_encode_preset_count: VoidFn,
    nv_enc_get_encode_preset_guids: VoidFn,
    nv_enc_get_encode_preset_config: VoidFn,
    nv_enc_initialize_encoder: InitializeFn,
    nv_enc_create_input_buffer: VoidFn,
    nv_enc_destroy_input_buffer: VoidFn,
    nv_enc_create_bitstream_buffer: CreateBitstreamFn,
    nv_enc_destroy_bitstream_buffer: DestroyBitstreamFn,
    nv_enc_encode_picture: EncodePictureFn,
    nv_enc_lock_bitstream: LockBitstreamFn,
    nv_enc_unlock_bitstream: UnlockBitstreamFn,
    nv_enc_lock_input_buffer: VoidFn,
    nv_enc_unlock_input_buffer: VoidFn,
    nv_enc_get_encode_stats: VoidFn,
    nv_enc_get_sequence_params: VoidFn,
    nv_enc_register_async_event: VoidFn,
    nv_enc_unregister_async_event: VoidFn,
    nv_enc_map_input_resource: MapResourceFn,
    nv_enc_unmap_input_resource: UnmapResourceFn,
    nv_enc_destroy_encoder: DestroyEncoderFn,
    nv_enc_invalidate_ref_frames: VoidFn,
    nv_enc_open_encode_session_ex: OpenSessionExFn,
    nv_enc_register_resource: RegisterResourceFn,
    nv_enc_unregister_resource: UnregisterResourceFn,
    nv_enc_reconfigure_encoder: ReconfigureFn,
    reserved1: NvencPtr,
    nv_enc_create_mv_buffer: VoidFn,
    nv_enc_destroy_mv_buffer: VoidFn,
    nv_enc_run_motion_estimation_only: VoidFn,
    nv_enc_get_last_error_string: VoidFn,
    nv_enc_set_io_cuda_streams: VoidFn,
    nv_enc_get_encode_preset_config_ex: GetPresetConfigExFn,
    nv_enc_get_sequence_param_ex: VoidFn,
    reserved2: [*mut c_void; 277],
}

type GetMaxVersionFn = unsafe extern "system" fn(*mut u32) -> NvencStatus;
type CreateInstanceFn = unsafe extern "system" fn(*mut NvencFunctionList) -> NvencStatus;

struct NvencApi {
    _module: HMODULE,
    functions: NvencFunctionList,
}
unsafe impl Send for NvencApi {}
unsafe impl Sync for NvencApi {}

struct NvencSessionGuard<'a> {
    api: &'a NvencApi,
    session: NvencPtr,
}

impl NvencSessionGuard<'_> {
    fn disarm(&mut self) {
        self.session = std::ptr::null_mut();
    }
}

impl Drop for NvencSessionGuard<'_> {
    fn drop(&mut self) {
        if !self.session.is_null() {
            unsafe {
                let _ = (self.api.functions.nv_enc_destroy_encoder)(self.session);
            }
        }
    }
}

static API: OnceLock<Option<NvencApi>> = OnceLock::new();

const fn struct_version(layout: u32) -> u32 {
    NVENCAPI_VERSION | (layout << 16) | (0x7 << 28)
}

const fn struct_version_flag(layout: u32) -> u32 {
    struct_version(layout) | (1 << 31)
}

fn status(status: NvencStatus, operation: &str) -> Result<()> {
    if status == NV_ENC_SUCCESS {
        Ok(())
    } else {
        Err(anyhow!("NVENC {operation} failed ({status})"))
    }
}

fn load_api() -> Option<&'static NvencApi> {
    API.get_or_init(|| {
        for path in nvenc_dll_candidates() {
            if let Some(api) = unsafe { try_load_api(&path) } {
                return Some(api);
            }
        }
        None
    }).as_ref()
}

unsafe fn try_load_api(path: &Path) -> Option<NvencApi> {
    let module = LoadLibraryW(&HSTRING::from(path.as_os_str())).ok()?;
    macro_rules! proc {
        ($name:literal, $ty:ty) => {{
            let name = CStr::from_bytes_with_nul_unchecked(concat!($name, "\0").as_bytes());
            let p = GetProcAddress(module, PCSTR(name.as_ptr() as *const u8))?;
            std::mem::transmute::<unsafe extern "system" fn() -> isize, $ty>(p)
        }};
    }
    let get_max: GetMaxVersionFn = proc!("NvEncodeAPIGetMaxSupportedVersion", GetMaxVersionFn);
    let create: CreateInstanceFn = proc!("NvEncodeAPICreateInstance", CreateInstanceFn);
    let mut max_version = 0;
    status(get_max(&mut max_version), "NvEncodeAPIGetMaxSupportedVersion").ok()?;
    if !supports_api_version(max_version) {
        return None;
    }
    let mut functions = std::mem::MaybeUninit::<NvencFunctionList>::zeroed();
    (*functions.as_mut_ptr()).version = NV_ENCODE_API_FUNCTION_LIST_VER;
    status(create(functions.as_mut_ptr()), "NvEncodeAPICreateInstance").ok()?;
    let functions = functions.assume_init();
    Some(NvencApi { _module: module, functions })
}

fn supports_api_version(version: u32) -> bool {
    version >= ((NVENCAPI_MAJOR_VERSION << 4) | NVENCAPI_MINOR_VERSION)
}

fn nvenc_dll_candidates() -> Vec<PathBuf> {
    let mut paths = vec![PathBuf::from("nvEncodeAPI64.dll")];
    if let Some(root) = std::env::var_os("SystemRoot") {
        paths.extend(host_driver_store_paths(&PathBuf::from(root).join("System32").join("HostDriverStore").join("FileRepository")));
    }
    paths
}

fn host_driver_store_paths(root: &Path) -> Vec<PathBuf> {
    let mut result = Vec::new();
    scan_driver_store(root, 0, &mut result);
    result
}

fn scan_driver_store(dir: &Path, depth: usize, result: &mut Vec<PathBuf>) {
    if depth > 2 {
        return;
    }
    let Ok(entries) = std::fs::read_dir(dir) else { return };
    for entry in entries.flatten() {
        let path = entry.path();
        if path.is_file() && path.file_name().is_some_and(|name| name.eq_ignore_ascii_case("nvEncodeAPI64.dll")) {
            result.push(path);
        } else if path.is_dir() && depth < 2 {
            scan_driver_store(&path, depth + 1, result);
        }
    }
}

fn nvidia_adapter(luid: LUID) -> bool {
    unsafe {
        let Ok(factory) = CreateDXGIFactory1::<IDXGIFactory1>() else { return false };
        let mut index = 0;
        while let Ok(adapter) = factory.EnumAdapters1(index) {
            if let Ok(desc) = adapter.GetDesc1()
                && desc.AdapterLuid.LowPart == luid.LowPart
                && desc.AdapterLuid.HighPart == luid.HighPart
            {
                return desc.VendorId == 0x10DE;
            }
            index += 1;
        }
        false
    }
}

pub fn is_available(luid: LUID) -> bool {
    nvidia_adapter(luid) && load_api().is_some()
}

fn preset_for(speed: Option<u32>, fps: u32) -> (u32, GUID) {
    let p = match speed {
        Some(v) if v >= 75 => 4,
        Some(v) if v >= 50 => 3,
        Some(v) if v >= 25 => 2,
        Some(_) => 1,
        None if fps > 100 => 1,
        None if fps > 60 => 2,
        None if fps <= 30 => 4,
        None => 3,
    };
    let guid = match p {
        1 => NV_ENC_PRESET_P1_GUID,
        2 => NV_ENC_PRESET_P2_GUID,
        3 => NV_ENC_PRESET_P3_GUID,
        _ => NV_ENC_PRESET_P4_GUID,
    };
    (p, guid)
}

fn codec_guid(codec: Codec) -> GUID {
    match codec {
        Codec::H264 => NV_ENC_CODEC_H264_GUID,
        Codec::Hevc => NV_ENC_CODEC_HEVC_GUID,
    }
}

fn has_guid(api: &NvencApi, session: NvencPtr, wanted: GUID) -> Result<()> {
    let mut count = 0;
    status(unsafe { (api.functions.nv_enc_get_encode_guid_count)(session, &mut count) }, "get encode GUID count")?;
    let mut guids = vec![GUID::zeroed(); count as usize];
    let mut returned = 0;
    status(unsafe { (api.functions.nv_enc_get_encode_guids)(session, guids.as_mut_ptr(), count, &mut returned) }, "get encode GUIDs")?;
    if guids[..returned as usize].contains(&wanted) {
        Ok(())
    } else {
        bail!("NVIDIA encoder does not support requested codec")
    }
}

fn input_formats(api: &NvencApi, session: NvencPtr, codec: GUID) -> Result<Vec<u32>> {
    let mut count = 0;
    status(unsafe { (api.functions.nv_enc_get_input_format_count)(session, codec, &mut count) }, "get input format count")?;
    let mut formats = vec![0u32; count as usize];
    let mut returned = 0;
    status(unsafe { (api.functions.nv_enc_get_input_formats)(session, codec, formats.as_mut_ptr(), count, &mut returned) }, "get input formats")?;
    formats.truncate(returned as usize);
    Ok(formats)
}

fn set_rc(config: &mut NvencConfig, bitrate: u32, fps: u32) {
    config.rc_params.version = NV_ENC_RC_PARAMS_VER;
    config.rc_params.rate_control_mode = NV_ENC_PARAMS_RC_CBR;
    config.rc_params.average_bit_rate = bitrate;
    config.rc_params.max_bit_rate = bitrate;
    let frame_bits = (bitrate / fps.max(1)).max(1);
    config.rc_params.vbv_buffer_size = frame_bits;
    config.rc_params.vbv_initial_delay = frame_bits;
    config.rc_params.flags = 1 << 9;
}

unsafe fn set_codec_options(config: &mut NvencConfig, codec: Codec, yuv444: bool) {
    let words = config.codec_config.as_mut_ptr() as *mut u32;
    match codec {
        Codec::H264 => {
            // NV_ENC_CONFIG_H264::repeatSPSPPS is bit 12. Its VUI starts at
            // byte 72: video signal + BT.709 primaries/transfer/matrix.
            *words |= 1 << 12;
            let vui = words.add(18);
            *vui.add(2) = 1;
            *vui.add(3) = 5;
            *vui.add(5) = 1;
            *vui.add(6) = 1;
            *vui.add(7) = 1;
            *vui.add(8) = 1;
        }
        Codec::Hevc => {
            let hevc = &mut *(config.codec_config.as_mut_ptr() as *mut NvencHevcConfig);
            if yuv444 {
                config.profile_guid = NV_ENC_HEVC_PROFILE_FREXT_GUID;
            }
            hevc.flags = (hevc.flags & !(0b11 << 9)) | (1 << 7) | ((if yuv444 { 3 } else { 1 }) << 9);
            hevc.hevc_vui_parameters[2] = 1;
            hevc.hevc_vui_parameters[3] = 5;
            hevc.hevc_vui_parameters[5] = 1;
            hevc.hevc_vui_parameters[6] = 1;
            hevc.hevc_vui_parameters[7] = 1;
            hevc.hevc_vui_parameters[8] = 1;
        }
    }
}

pub struct NvencEncoder {
    api: &'static NvencApi,
    session: NvencPtr,
    bitstream: NvencOutputPtr,
    resources: HashMap<usize, (ID3D11Texture2D, NvencRegisteredPtr)>,
    config: NvencConfig,
    initialize: NvencInitialize,
    width: u32,
    height: u32,
    fps: u32,
    frame_idx: u32,
    key_next: bool,
    rate_changed: bool,
    pub name: String,
    pub format: Codec,
    pub bitrate: u32,
    yuv444_mode: bool,
}

impl NvencEncoder {
    pub fn try_new(device: &ID3D11Device, _luid: LUID, width: u32, height: u32, fps: u32, bitrate: u32, opts: EncOptions) -> Result<Self> {
        let api = load_api().ok_or_else(|| anyhow!("nvEncodeAPI64.dll v11.0 is unavailable"))?;
        let mut open = NvencOpenSession {
            version: NV_ENC_OPEN_ENCODE_SESSION_EX_PARAMS_VER,
            device_type: NV_ENC_DEVICE_TYPE_DIRECTX,
            device: device.as_raw(),
            api_version: NVENCAPI_VERSION,
            ..unsafe { std::mem::zeroed() }
        };
        let mut session = std::ptr::null_mut();
        status(unsafe { (api.functions.nv_enc_open_encode_session_ex)(&mut open, &mut session) }, "open encode session")?;
        let mut session_guard = NvencSessionGuard { api, session };
        let session = session_guard.session;
        has_guid(api, session, codec_guid(opts.codec))?;
        let formats = input_formats(api, session, codec_guid(opts.codec))?;
        let yuv444_mode = opts.yuv444;
        let input_format = if yuv444_mode {
            if opts.codec != Codec::Hevc {
                bail!("NVENC 4:4:4 is HEVC only");
            }
            if !formats.contains(&NV_ENC_BUFFER_FORMAT_AYUV) {
                bail!("NVENC adapter does not support D3D11 AYUV input");
            }
            NV_ENC_BUFFER_FORMAT_AYUV
        } else {
            if !formats.contains(&NV_ENC_BUFFER_FORMAT_NV12) {
                bail!("NVENC adapter does not support D3D11 NV12 input");
            }
            NV_ENC_BUFFER_FORMAT_NV12
        };
        let (_, preset_guid) = preset_for(opts.speed, fps);
        let mut preset = NvencPresetConfig { version: NV_ENC_PRESET_CONFIG_VER, ..unsafe { std::mem::zeroed() } };
        preset.preset_cfg.version = NV_ENC_CONFIG_VER;
        status(unsafe { (api.functions.nv_enc_get_encode_preset_config_ex)(session, codec_guid(opts.codec), preset_guid, NV_ENC_TUNING_INFO_ULTRA_LOW_LATENCY, &mut preset) }, "get preset config")?;
        let mut config = preset.preset_cfg;
        config.version = NV_ENC_CONFIG_VER;
        config.gop_length = NVENC_INFINITE_GOPLENGTH;
        config.frame_interval_p = 1;
        set_rc(&mut config, bitrate, fps);
        unsafe { set_codec_options(&mut config, opts.codec, yuv444_mode) };
        let mut initialize = NvencInitialize {
            version: NV_ENC_INITIALIZE_PARAMS_VER,
            encode_guid: codec_guid(opts.codec),
            preset_guid,
            encode_width: width,
            encode_height: height,
            dar_width: width,
            dar_height: height,
            frame_rate_num: fps.max(1),
            frame_rate_den: 1,
            enable_encode_async: 0,
            enable_ptd: 1,
            encode_config: &mut config,
            max_encode_width: width,
            max_encode_height: height,
            tuning_info: NV_ENC_TUNING_INFO_ULTRA_LOW_LATENCY,
            ..unsafe { std::mem::zeroed() }
        };
        status(unsafe { (api.functions.nv_enc_initialize_encoder)(session, &mut initialize) }, "initialize encoder")?;
        let mut create = NvencCreateBitstream { version: NV_ENC_CREATE_BITSTREAM_BUFFER_VER, ..unsafe { std::mem::zeroed() } };
        status(unsafe { (api.functions.nv_enc_create_bitstream_buffer)(session, &mut create) }, "create bitstream buffer")?;
        if create.bitstream_buffer.is_null() {
            bail!("NVENC returned a null bitstream buffer");
        }
        let name = format!("NVIDIA NVENC {} (direct)", opts.codec.name());
        session_guard.disarm();
        Ok(Self {
            api,
            session,
            bitstream: create.bitstream_buffer,
            resources: HashMap::new(),
            config,
            initialize,
            width,
            height,
            fps: fps.max(1),
            frame_idx: 0,
            key_next: true,
            rate_changed: false,
            name,
            format: opts.codec,
            bitrate,
            yuv444_mode: input_format == NV_ENC_BUFFER_FORMAT_AYUV,
        })
    }

    pub fn yuv444(&self) -> bool { self.yuv444_mode }

    pub fn request_key(&mut self) { self.key_next = true; }

    pub fn set_bitrate(&mut self, bitrate: u32) {
        let old = self.config;
        set_rc(&mut self.config, bitrate, self.fps);
        self.initialize.encode_config = &mut self.config;
        let mut reconfigure = NvencReconfigure {
            version: NV_ENC_RECONFIGURE_PARAMS_VER,
            reinit: self.initialize,
            flags: 0,
        };
        let result = unsafe { (self.api.functions.nv_enc_reconfigure_encoder)(self.session, &mut reconfigure) };
        if result == NV_ENC_SUCCESS {
            self.bitrate = bitrate;
            self.rate_changed = true;
        } else {
            self.config = old;
            self.initialize.encode_config = &mut self.config;
            crate::log!("NVENC set_bitrate({bitrate}) failed ({result})");
        }
    }

    pub fn encode(&mut self, input: &ID3D11Texture2D, timeout: Duration, norm: &mut BitstreamNormalizer, rekeys_on_rate_change: &mut bool) -> Result<Option<Encoded>> {
        let mut desc = windows::Win32::Graphics::Direct3D11::D3D11_TEXTURE2D_DESC::default();
        unsafe { input.GetDesc(&mut desc) };
        let expected_format = if self.yuv444_mode { DXGI_FORMAT_AYUV } else { DXGI_FORMAT_NV12 };
        anyhow::ensure!(desc.Format == expected_format && desc.Width >= self.width && desc.Height >= self.height, "NVENC expected {expected_format:?} at least {}x{}, got {:?} {}x{}", self.width, self.height, desc.Format, desc.Width, desc.Height);
        let key = input.as_raw() as usize;
        let registered = if let Some((_, registered)) = self.resources.get(&key) {
            *registered
        } else {
            if self.resources.len() >= 16 {
                if let Some(old_key) = self.resources.keys().next().copied() {
                    if let Some((_, old_registered)) = self.resources.get(&old_key) {
                        let _ = unsafe { (self.api.functions.nv_enc_unregister_resource)(self.session, *old_registered) };
                    }
                    self.resources.remove(&old_key);
                }
            }
            let mut register = NvencRegisterResource {
                version: NV_ENC_REGISTER_RESOURCE_VER,
                resource_type: NV_ENC_INPUT_RESOURCE_TYPE_DIRECTX,
                width: desc.Width,
                height: desc.Height,
                resource_to_register: input.as_raw(),
                buffer_format: if self.yuv444_mode { NV_ENC_BUFFER_FORMAT_AYUV } else { NV_ENC_BUFFER_FORMAT_NV12 },
                buffer_usage: NV_ENC_INPUT_IMAGE,
                ..unsafe { std::mem::zeroed() }
            };
            status(unsafe { (self.api.functions.nv_enc_register_resource)(self.session, &mut register) }, "register input resource")?;
            let registered = register.registered_resource;
            anyhow::ensure!(!registered.is_null(), "NVENC returned a null registration handle");
            self.resources.insert(key, (input.clone(), registered));
            registered
        };
        let mut map = NvencMapResource {
            version: NV_ENC_MAP_INPUT_RESOURCE_VER,
            registered_resource: registered,
            ..unsafe { std::mem::zeroed() }
        };
        status(unsafe { (self.api.functions.nv_enc_map_input_resource)(self.session, &mut map) }, "map input resource")?;
        let asked_key = std::mem::replace(&mut self.key_next, false);
        let mut pic = NvencPic {
            version: NV_ENC_PIC_PARAMS_VER,
            input_width: self.width,
            input_height: self.height,
            input_pitch: desc.Width,
            input_buffer: map.mapped_resource,
            output_bitstream: self.bitstream,
            buffer_fmt: map.mapped_buffer_fmt,
            picture_struct: NV_ENC_PIC_STRUCT_FRAME,
            frame_idx: self.frame_idx,
            encode_pic_flags: if asked_key { NV_ENC_PIC_FLAG_FORCEIDR | NV_ENC_PIC_FLAG_OUTPUT_SPSPPS } else { 0 },
            ..unsafe { std::mem::zeroed() }
        };
        let deadline = Instant::now() + timeout;
        let encoded_status = loop {
            let result = unsafe { (self.api.functions.nv_enc_encode_picture)(self.session, &mut pic) };
            if result != NV_ENC_ERR_ENCODER_BUSY || Instant::now() >= deadline {
                break result;
            }
            std::thread::sleep(Duration::from_micros(200));
        };
        if encoded_status == NV_ENC_ERR_ENCODER_BUSY {
            let _ = unsafe { (self.api.functions.nv_enc_unmap_input_resource)(self.session, map.mapped_resource) };
            if asked_key { self.key_next = true; }
            return Ok(None);
        }
        if encoded_status != NV_ENC_SUCCESS && encoded_status != NV_ENC_ERR_NEED_MORE_INPUT {
            let _ = unsafe { (self.api.functions.nv_enc_unmap_input_resource)(self.session, map.mapped_resource) };
            if asked_key { self.key_next = true; }
            return Err(anyhow!("NVENC encode picture failed ({encoded_status})"));
        }
        if encoded_status == NV_ENC_ERR_NEED_MORE_INPUT {
            let _ = unsafe { (self.api.functions.nv_enc_unmap_input_resource)(self.session, map.mapped_resource) };
            self.frame_idx = self.frame_idx.wrapping_add(1);
            return Ok(None);
        }
        let mut lock = NvencLockBitstream {
            version: NV_ENC_LOCK_BITSTREAM_VER,
            flags: 0,
            output_bitstream: self.bitstream,
            ..unsafe { std::mem::zeroed() }
        };
        let lock_status = unsafe { (self.api.functions.nv_enc_lock_bitstream)(self.session, &mut lock) };
        let _ = unsafe { (self.api.functions.nv_enc_unmap_input_resource)(self.session, map.mapped_resource) };
        status(lock_status, "lock bitstream")?;
        let bytes = if lock.bitstream_buffer_ptr.is_null() {
            Vec::new()
        } else {
            unsafe { std::slice::from_raw_parts(lock.bitstream_buffer_ptr, lock.bitstream_size_in_bytes as usize).to_vec() }
        };
        let picture_type = lock.picture_type;
        status(unsafe { (self.api.functions.nv_enc_unlock_bitstream)(self.session, self.bitstream) }, "unlock bitstream")?;
        self.frame_idx = self.frame_idx.wrapping_add(1);
        let after_change = std::mem::take(&mut self.rate_changed);
        if after_change && picture_type == 3 && !asked_key {
            *rekeys_on_rate_change = true;
        }
        Ok(Some(norm.frame(bytes, None)))
    }
}

impl Drop for NvencEncoder {
    fn drop(&mut self) {
        unsafe {
            for (_, registered) in self.resources.values() {
                let _ = (self.api.functions.nv_enc_unregister_resource)(self.session, *registered);
            }
            self.resources.clear();
            if !self.bitstream.is_null() {
                let _ = (self.api.functions.nv_enc_destroy_bitstream_buffer)(self.session, self.bitstream);
            }
            if !self.session.is_null() {
                let _ = (self.api.functions.nv_enc_destroy_encoder)(self.session);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::mem::{offset_of, size_of};

    #[test]
    fn api_version_and_struct_versions() {
        assert_eq!(NVENCAPI_VERSION, 0x0B);
        assert_eq!(NV_ENC_ERR_NEED_MORE_INPUT, 17);
        assert_eq!(NV_ENC_ERR_ENCODER_BUSY, 18);
        assert_eq!(struct_version(1), NVENCAPI_VERSION | (1 << 16) | (0x7 << 28));
        assert_eq!(NV_ENC_RC_PARAMS_VER, struct_version(1));
        assert_eq!(NV_ENC_INITIALIZE_PARAMS_VER & (1 << 31), 1 << 31);
        assert_eq!(NV_ENC_CONFIG_VER & (1 << 31), 1 << 31);
        assert_eq!(NV_ENC_PIC_PARAMS_VER & (1 << 31), 1 << 31);
        assert_eq!(NV_ENC_RECONFIGURE_PARAMS_VER & (1 << 31), 1 << 31);
        assert!(!supports_api_version(0x1B));
        assert!(!supports_api_version(0x10));
        assert!(supports_api_version(0xB0));
        assert!(supports_api_version(0xC0));
        assert_eq!(size_of::<NvencOpenSession>(), 1552);
        assert_eq!(size_of::<NvencRegisterResource>(), 1536);
        assert_eq!(size_of::<NvencMapResource>(), 1544);
        assert_eq!(size_of::<NvencPic>(), 3344);
        assert_eq!(size_of::<NvencLockBitstream>(), 1544);
        assert_eq!(size_of::<NvencConfig>(), 3584);
        assert_eq!(size_of::<NvencHevcConfig>(), 1560);
        assert_eq!(size_of::<NvencPresetConfig>(), 5128);
        assert_eq!(size_of::<NvencInitialize>(), 1808);
        assert_eq!(offset_of!(NvencPic, input_buffer), 40);
        assert_eq!(offset_of!(NvencPic, buffer_fmt), 64);
        assert_eq!(offset_of!(NvencPic, codec_pic_params), 80);
        assert_eq!(offset_of!(NvencRegisterResource, resource_to_register), 24);
    }

    #[test]
    fn preset_mapping_is_deterministic() {
        assert_eq!(preset_for(None, 30).0, 4);
        assert_eq!(preset_for(None, 60).0, 3);
        assert_eq!(preset_for(None, 61).0, 2);
        assert_eq!(preset_for(None, 144).0, 1);
        assert_eq!(preset_for(Some(0), 60).0, 1);
        assert_eq!(preset_for(Some(100), 60).0, 4);
    }

    #[test]
    fn host_driver_store_scan_is_two_levels() {
        let root = std::env::temp_dir().join(format!("nvenc-scan-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(root.join("a").join("b")).unwrap();
        std::fs::create_dir_all(root.join("a").join("b").join("c")).unwrap();
        std::fs::write(root.join("nvEncodeAPI64.dll"), b"").unwrap();
        std::fs::write(root.join("a").join("nvEncodeAPI64.dll"), b"").unwrap();
        std::fs::write(root.join("a").join("b").join("nvEncodeAPI64.dll"), b"").unwrap();
        std::fs::write(root.join("a").join("b").join("c").join("nvEncodeAPI64.dll"), b"").unwrap();
        let files = host_driver_store_paths(&root);
        assert_eq!(files.len(), 3);
        let _ = std::fs::remove_dir_all(root);
    }
}
