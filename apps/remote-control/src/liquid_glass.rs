//! Real-time GPU Liquid Glass overlay for the Windows D3D11 viewer.
//!
//! Renders Apple-style optical Liquid Glass (two-pass separable 17-tap Gaussian blur,
//! convex perimeter SDF refraction, RGB chromatic dispersion, adaptive luminance tint,
//! dual-ring specular rim, subtle frost micro-grain, and soft elevation shadow) directly
//! onto the D3D11 swapchain backbuffer right before `Present`.
//!
//! Zero GPU cost when no floating toolbar / popup / tooltip is visible: intermediate
//! textures are lazily allocated and both passes are skipped when the active rect list
//! is empty or when running on WARP software rendering.

use std::collections::HashMap;
use std::mem::size_of;
use std::sync::Mutex;

use anyhow::{Context, Result};
use windows::Win32::Foundation::HWND;
use windows::Win32::Graphics::Direct3D::D3D11_PRIMITIVE_TOPOLOGY_TRIANGLESTRIP;
use windows::Win32::Graphics::Direct3D11::*;
use windows::Win32::Graphics::Dxgi::Common::{DXGI_FORMAT_B8G8R8A8_UNORM, DXGI_SAMPLE_DESC};
use windows::core::s;

use crate::gpu::{Gpu, compile_hlsl};

pub const MAX_GLASS_RECTS: usize = 6;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct GlassRect {
    /// Top-left X in picture client physical pixels.
    pub x: f32,
    /// Top-left Y in picture client physical pixels.
    pub y: f32,
    /// Width in physical pixels.
    pub w: f32,
    /// Height in physical pixels.
    pub h: f32,
    /// Corner radius in physical pixels.
    pub radius: f32,
    /// Opacity multiplier (0.0..=1.0).
    pub alpha: f32,
    pub refract_px: f32,
}

#[derive(Clone, Debug, Default)]
struct OverlayEntry {
    gpu_ready: bool,
    dirty: bool,
    is_light: bool,
    ppp: f32,
    rects: Vec<GlassRect>,
}

static OVERLAYS: Mutex<Option<HashMap<usize, OverlayEntry>>> = Mutex::new(None);

fn with_overlays<R>(f: impl FnOnce(&mut HashMap<usize, OverlayEntry>) -> R) -> R {
    let mut g = OVERLAYS.lock().unwrap_or_else(|e| e.into_inner());
    f(g.get_or_insert_with(HashMap::new))
}

fn hwnd_key(hwnd: HWND) -> usize {
    hwnd.0 as usize
}

/// Marks whether `pic_hwnd` has an active hardware D3D11 presenter that has shown a frame.
pub fn set_gpu_ready(pic_hwnd: HWND, ready: bool) {
    let k = hwnd_key(pic_hwnd);
    if k == 0 {
        return;
    }
    with_overlays(|m| {
        if ready {
            m.entry(k).or_default().gpu_ready = true;
        } else if let Some(e) = m.get_mut(&k) {
            e.gpu_ready = false;
            e.rects.clear();
            e.dirty = false;
        }
    });
}

/// Removes overlay state when a presenter is destroyed.
pub fn remove_presenter(pic_hwnd: HWND) {
    let k = hwnd_key(pic_hwnd);
    if k == 0 {
        return;
    }
    with_overlays(|m| {
        m.remove(&k);
    });
}

/// True when hardware D3D11 Liquid Glass can be rendered behind floating windows over `pic_hwnd`.
pub fn is_gpu_ready(pic_hwnd: HWND) -> bool {
    let k = hwnd_key(pic_hwnd);
    if k == 0 {
        return false;
    }
    with_overlays(|m| m.get(&k).is_some_and(|e| e.gpu_ready))
}

/// Updates the active glass rectangles for `pic_hwnd`.
/// Returns `true` if the overlay changed (caller should wake the decode/present loop).
pub fn update_overlay(pic_hwnd: HWND, mut rects: Vec<GlassRect>, ppp: f32, is_light: bool) -> bool {
    let k = hwnd_key(pic_hwnd);
    if k == 0 {
        return false;
    }
    rects.truncate(MAX_GLASS_RECTS);
    with_overlays(|m| {
        let e = m.entry(k).or_default();
        let changed = e.rects != rects
            || (e.ppp - ppp).abs() > 0.001
            || e.is_light != is_light;
        if changed {
            e.rects = rects;
            e.ppp = ppp.max(1.0);
            e.is_light = is_light;
            e.dirty = true;
        }
        changed
    })
}

/// Clears all glass rectangles for `pic_hwnd`. Returns `true` if any were active.
pub fn clear_overlay(pic_hwnd: HWND) -> bool {
    let k = hwnd_key(pic_hwnd);
    if k == 0 {
        return false;
    }
    with_overlays(|m| {
        let Some(e) = m.get_mut(&k) else {
            return false;
        };
        if e.rects.is_empty() {
            return false;
        }
        e.rects.clear();
        e.dirty = true;
        true
    })
}

/// Consumes the dirty flag for `pic_hwnd` so an idle decode loop re-presents the cached frame.
pub fn take_dirty(pic_hwnd: HWND) -> bool {
    let k = hwnd_key(pic_hwnd);
    if k == 0 {
        return false;
    }
    with_overlays(|m| {
        m.get_mut(&k)
            .map(|e| std::mem::replace(&mut e.dirty, false))
            .unwrap_or(false)
    })
}

fn snapshot(pic_hwnd: HWND) -> Option<(Vec<GlassRect>, f32, bool)> {
    let k = hwnd_key(pic_hwnd);
    if k == 0 {
        return None;
    }
    with_overlays(|m| {
        let e = m.get(&k)?;
        if e.rects.is_empty() {
            return None;
        }
        Some((e.rects.clone(), e.ppp.max(1.0), e.is_light))
    })
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
struct GlassRectGpu {
    rect: [f32; 4],   // x, y, w, h in physical pixels
    params: [f32; 4], // corner_radius_px, alpha, signed refract_px, 0
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
struct GlassUniforms {
    screen_info: [f32; 4], // xy = screen_size_px, z = ppp, w = is_light
    flags: [f32; 4],       // x = rect_count, y = 0, zw = blur_tex_size_px
    rects: [GlassRectGpu; MAX_GLASS_RECTS],
}

const _: () = assert!(size_of::<GlassUniforms>() == 224);

const HLSL: &str = r#"
struct GlassRectGpu {
    float4 rect;
    float4 params;
};

cbuffer GlassUniforms : register(b0) {
    float4 screen_info; // xy = screen_size_px, z = ppp, w = is_light
    float4 flags;       // x = rect_count, y = 0, zw = blur_tex_size_px
    GlassRectGpu rects[6];
};

Texture2D<float4> t_sharp  : register(t0);
Texture2D<float4> t_blur_h : register(t1);
SamplerState s_lin         : register(s0);

static const float BLUR_RADIUS_PT = 5.0;
static const float BLUR_TAPS_HALF = 8.0;

struct VsOut {
    float4 pos      : SV_Position;
    nointerpolation uint rect_idx : TEXCOORD0;
};

float2 quad_corner(uint vid) {
    return float2((vid & 1u) ? 1.0 : 0.0, (vid & 2u) ? 1.0 : 0.0);
}

VsOut vs_blur_h(uint vid : SV_VertexID, uint inst : SV_InstanceID) {
    VsOut o;
    o.rect_idx = inst;
    float4 r = rects[inst].rect;
    float ppp = screen_info.z;
    float pad_x = 38.0 * ppp + 4.0;
    float pad_y = BLUR_RADIUS_PT * ppp + 38.0 * ppp + 4.0;

    float2 c = quad_corner(vid);
    float2 p = float2(
        lerp(r.x - pad_x, r.x + r.z + pad_x, c.x),
        lerp(r.y - pad_y, r.y + r.w + pad_y, c.y)
    );
    float2 ndc = float2(
        (p.x / screen_info.x) * 2.0 - 1.0,
        1.0 - (p.y / screen_info.y) * 2.0
    );
    o.pos = float4(ndc, 0.0, 1.0);
    return o;
}

float4 ps_blur_h(VsOut inp) : SV_Target {
    float2 uv = inp.pos.xy / flags.zw;
    float ppp = screen_info.z;
    float radius_uv = (BLUR_RADIUS_PT * ppp) / screen_info.x;
    float step_uv = radius_uv / BLUR_TAPS_HALF;

    float3 acc = float3(0.0, 0.0, 0.0);
    float w_sum = 0.0;
    [unroll]
    for (int i = -8; i <= 8; i++) {
        float fi = (float)i;
        float t = fi / BLUR_TAPS_HALF;
        float w = exp(-t * t * 2.45);
        float2 suv = clamp(uv + float2(fi * step_uv, 0.0), float2(0.001, 0.001), float2(0.999, 0.999));
        acc += t_sharp.Sample(s_lin, suv).rgb * w;
        w_sum += w;
    }
    return float4(acc / w_sum, 1.0);
}

VsOut vs_glass(uint vid : SV_VertexID, uint inst : SV_InstanceID) {
    VsOut o;
    o.rect_idx = inst;
    float4 r = rects[inst].rect;
    float ppp = screen_info.z;
    float pad_side = 24.0 * ppp;
    float pad_top  = 20.0 * ppp;
    float pad_bot  = 28.0 * ppp;

    float2 c = quad_corner(vid);
    float2 p = float2(
        lerp(r.x - pad_side, r.x + r.z + pad_side, c.x),
        lerp(r.y - pad_top,  r.y + r.w + pad_bot,  c.y)
    );
    float2 ndc = float2(
        (p.x / screen_info.x) * 2.0 - 1.0,
        1.0 - (p.y / screen_info.y) * 2.0
    );
    o.pos = float4(ndc, 0.0, 1.0);
    return o;
}

float sd_rounded_box(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + float2(r, r);
    return min(max(q.x, q.y), 0.0) + length(max(q, float2(0.0, 0.0))) - r;
}

float2 sd_rounded_box_grad(float2 p, float2 b, float r) {
    float eps = 0.75;
    float dx = sd_rounded_box(p + float2(eps, 0.0), b, r) - sd_rounded_box(p - float2(eps, 0.0), b, r);
    float dy = sd_rounded_box(p + float2(0.0, eps), b, r) - sd_rounded_box(p - float2(0.0, eps), b, r);
    float2 g = float2(dx, dy);
    float len = length(g);
    return (len > 0.0001) ? (g / len) : float2(0.0, -1.0);
}

float3 blur_v_at(float2 uv, float ppp) {
    float radius_uv = (BLUR_RADIUS_PT * ppp) / screen_info.y;
    float step_uv = radius_uv / BLUR_TAPS_HALF;
    float3 acc = float3(0.0, 0.0, 0.0);
    float w_sum = 0.0;
    [unroll]
    for (int i = -8; i <= 8; i++) {
        float fi = (float)i;
        float t = fi / BLUR_TAPS_HALF;
        float w = exp(-t * t * 2.45);
        float2 suv = clamp(uv + float2(0.0, fi * step_uv), float2(0.001, 0.001), float2(0.999, 0.999));
        acc += t_blur_h.Sample(s_lin, suv).rgb * w;
        w_sum += w;
    }
    return acc / w_sum;
}

float3 boost_saturation(float3 col, float factor) {
    float luma = dot(col, float3(0.2126, 0.7152, 0.0722));
    return saturate(lerp(float3(luma, luma, luma), col, factor));
}

float hash12(float2 p) {
    float3 p3 = frac(float3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return frac((p3.x + p3.y) * p3.z);
}

float4 ps_glass(VsOut inp) : SV_Target {
    GlassRectGpu g = rects[inp.rect_idx];
    float anim_alpha = g.params.y;
    if (anim_alpha <= 0.001) {
        discard;
    }

    float2 screen = screen_info.xy;
    float ppp = screen_info.z;
    bool is_light = screen_info.w > 0.5;

    float2 pos = inp.pos.xy;
    float2 half_ext = g.rect.zw * 0.5;
    float2 center = g.rect.xy + half_ext;
    float radius = min(g.params.x, min(half_ext.x, half_ext.y));
    float2 local = pos - center;
    float d = sd_rounded_box(local, half_ext, radius);

    // Soft two-layer elevation shadow outside the glass pill/panel, windowed to
    // reach 0.000 strictly before the expanded quad boundary (no rectangular clip).
    float inside = saturate(0.5 - d);
    float d_key = sd_rounded_box(local - float2(0.0, 4.5 * ppp), half_ext, radius);
    float d_key_pos = max(d_key, 0.0);
    float key_fade = 1.0 - smoothstep(10.0 * ppp, 22.0 * ppp, d_key_pos);
    float key_sh = exp(-d_key_pos / (7.5 * ppp)) * key_fade * (is_light ? 0.15 : 0.34);
    float contact_sh = exp(-max(d, 0.0) / (2.0 * ppp)) * (is_light ? 0.10 : 0.24);
    float sh_a = saturate(key_sh + contact_sh) * (1.0 - inside) * anim_alpha;

    if (inside <= 0.001) {
        if (sh_a <= 0.002) {
            discard;
        }
        return float4(0.0, 0.0, 0.0, sh_a);
    }

    float dist_in = max(-d, 0.0);
    // Apple-style Convex Squircle bezel (16-26dp) with C2-smooth flat interior.
    float bezel_px = clamp(min(half_ext.x, half_ext.y) * 0.34, 16.0 * ppp, 26.0 * ppp);
    float x = saturate(dist_in / bezel_px); // 0 at outer rim, 1 at flat interior
    float inv_x = 1.0 - x;
    float inv_x2 = inv_x * inv_x;
    float inv_x4 = inv_x2 * inv_x2;

    // 1. Convex Squircle height f(x) = (1 - (1 - x)^4)^(1/4) and analytical slope f'(x).
    float one_m_x4 = max(1.0 - inv_x4, 1e-4);
    float f_h = sqrt(sqrt(one_m_x4));
    float f_slope = (inv_x2 * inv_x) / max(f_h * f_h * f_h, 1e-3);
    float s = f_slope * 1.15; // dome thickness / bezel width (T / B)

    // Transcendental-free thick-slab Snell deviation (IOR = 1.50, tan_max = sqrt(n^2 - 1)).
    static const float GLASS_IOR = 1.50;
    static const float SNELL_MAX = 1.118034;
    float inv_hypot = rsqrt(1.0 + s * s);
    float sin_i = s * inv_hypot;
    float cos_i = inv_hypot;
    float sin_t = sin_i / GLASS_IOR;
    float cos_t = sqrt(max(1.0 - sin_t * sin_t, 1e-5));
    float tan_diff = (sin_i * cos_t - cos_i * sin_t) / max(cos_i * cos_t + sin_i * sin_t, 1e-4);
    float snell_norm = tan_diff / SNELL_MAX;
    float slab_depth = 0.50 + f_h; // base slab thickness T0 = 0.50 * B keeps rim refraction non-zero
    float bend = saturate((snell_norm * slab_depth) / 0.78) * smoothstep(1.0, 0.78, x);

    // True outer-silhouette gradient (used by the hairline specular rim below).
    float2 grad = sd_rounded_box_grad(local, half_ext, radius);

    // Extended-corner SDF normal blended with aspect-corrected radial normal (macOS 26A434),
    // so straight vertical edges acquire non-zero Y normal and curve horizontal background bands.
    float grad_r = min(max(radius * 1.528665, bezel_px * 1.25), min(half_ext.x, half_ext.y));
    float2 shape_grad = sd_rounded_box_grad(local, half_ext, grad_r);
    float2 norm_local = local / max(half_ext, float2(1.0, 1.0));
    float radial_len = length(norm_local);
    float2 radial = (radial_len > 1e-4) ? (norm_local / radial_len) : shape_grad;
    float2 ref_dir = normalize(lerp(shape_grad, radial, 0.45));

    // Positive convex-lens displacement: samples inward (pos - ref_dir * refract_px) so horizontal
    // background bands bend UPWARD along the upper left/right bezel like Apple macOS Tahoe.
    float refract_amp = clamp(abs(g.params.z) * 1.9, 0.0, 26.0 * ppp);
    float refract_px = bend * refract_amp;
    float2 uv_ref = clamp((pos - ref_dir * refract_px) / screen, float2(0.001, 0.001), float2(0.999, 0.999));

    // 2. Uniformly frosted optical interior sampled at refracted UV (same clarity at center and edge).
    float3 frosted = blur_v_at(uv_ref, ppp);

    // 3. Subtle chromatic dispersion strictly at the outer refractive rim (no center-vs-edge clarity step).
    float2 disp_uv = (ref_dir * (refract_px * 0.04)) / screen;
    float3 disp_rgb = float3(
        blur_v_at(clamp(uv_ref + disp_uv, float2(0.001, 0.001), float2(0.999, 0.999)), ppp).r,
        frosted.g,
        blur_v_at(clamp(uv_ref - disp_uv, float2(0.001, 0.001), float2(0.999, 0.999)), ppp).b
    );
    float3 bg = lerp(frosted, disp_rgb, inv_x2 * 0.55);

    // 4. Uniform saturation lift across the whole glass plane.
    bg = boost_saturation(bg, 1.30);

    // 5. Completely uniform, flat cool-toned optical glass transmission (edge == center, zero black-fog core).
    float bg_luma = dot(bg, float3(0.2126, 0.7152, 0.0722));
    float bg_light = smoothstep(0.14, 0.80, bg_luma);
    float3 col;
    if (is_light) {
        float tint_a = lerp(0.26, 0.16, bg_light);
        col = lerp(bg, float3(0.96, 0.98, 1.00), tint_a);
    } else {
        float absorb = lerp(0.58, 0.38, bg_light);
        float3 cool_filter = float3(0.92, 0.96, 1.05);
        float3 transmitted = bg * absorb * cool_filter;
        col = lerp(transmitted, float3(0.08, 0.10, 0.13), 0.06);
    }

    // 6. Keep the interior 100% flat; only a razor-thin specular edge catchlight on the outer rim.
    float rim_tight = inv_x4 * inv_x4;
    float omc = saturate(1.0 - cos_i);
    float omc2 = omc * omc;
    float fresnel = 0.04 + 0.96 * (omc2 * omc2 * omc);
    float rim_glow = fresnel * (is_light ? 0.06 : 0.035) * rim_tight;
    col += float3(0.94, 0.97, 1.0) * rim_glow;

    // 7. Restrained, low-key Mac hairline specular rim (delicate 1px edge, never blazing white).
    float rim_outer = smoothstep(0.95 * ppp, 0.0, dist_in);
    float rim_inner = smoothstep(1.35 * ppp, 0.45 * ppp, dist_in)
                    * smoothstep(0.0, 0.45 * ppp, dist_in);
    float2 light_dir = normalize(float2(-0.55, -0.83));
    float fresnel_dir = saturate(dot(grad, light_dir));
    float fresnel_opp = saturate(dot(grad, -light_dir)) * 0.45;
    float spec_w = saturate(0.24 + fresnel_dir * 0.65 + fresnel_opp * 0.35);
    float3 inner_col = float3(1.0, 1.0, 1.0) * (is_light ? 0.45 : 0.28) * spec_w;
    float outer_dark = is_light ? 0.12 : 0.24;
    col = lerp(col, float3(0.0, 0.0, 0.0), rim_outer * outer_dark);
    col += inner_col * rim_inner;

    // 8. Subtle frost micro-grain.
    float grain = (hash12(pos) - 0.5) * 0.006;
    col = saturate(col + float3(grain, grain, grain));

    float glass_a = inside * anim_alpha;
    float out_a = saturate(glass_a + sh_a);
    // Premultiplied RGB output (shadow contributes 0 to RGB).
    return float4(col * glass_a, out_a);
}
"#;

pub struct LiquidGlass {
    vs_blur_h: ID3D11VertexShader,
    ps_blur_h: ID3D11PixelShader,
    vs_glass: ID3D11VertexShader,
    ps_glass: ID3D11PixelShader,
    sampler: ID3D11SamplerState,
    rast: ID3D11RasterizerState,
    blend_none: ID3D11BlendState,
    blend_premul: ID3D11BlendState,
    cbuf: ID3D11Buffer,
    tex_size: (u32, u32),
    backdrop_tex: Option<ID3D11Texture2D>,
    backdrop_srv: Option<ID3D11ShaderResourceView>,
    blur_h_tex: Option<ID3D11Texture2D>,
    blur_h_rtv: Option<ID3D11RenderTargetView>,
    blur_h_srv: Option<ID3D11ShaderResourceView>,
}

impl LiquidGlass {
    pub fn new(gpu: &Gpu) -> Result<Self> {
        unsafe {
            let vs_bh_blob = compile_hlsl(HLSL, s!("vs_blur_h"), s!("vs_5_0"))?;
            let ps_bh_blob = compile_hlsl(HLSL, s!("ps_blur_h"), s!("ps_5_0"))?;
            let vs_gl_blob = compile_hlsl(HLSL, s!("vs_glass"), s!("vs_5_0"))?;
            let ps_gl_blob = compile_hlsl(HLSL, s!("ps_glass"), s!("ps_5_0"))?;

            let mut vs_blur_h = None;
            gpu.device
                .CreateVertexShader(&vs_bh_blob, None, Some(&mut vs_blur_h))
                .context("CreateVertexShader(blur_h)")?;
            let mut ps_blur_h = None;
            gpu.device
                .CreatePixelShader(&ps_bh_blob, None, Some(&mut ps_blur_h))
                .context("CreatePixelShader(blur_h)")?;
            let mut vs_glass = None;
            gpu.device
                .CreateVertexShader(&vs_gl_blob, None, Some(&mut vs_glass))
                .context("CreateVertexShader(glass)")?;
            let mut ps_glass = None;
            gpu.device
                .CreatePixelShader(&ps_gl_blob, None, Some(&mut ps_glass))
                .context("CreatePixelShader(glass)")?;

            let sd = D3D11_SAMPLER_DESC {
                Filter: D3D11_FILTER_MIN_MAG_MIP_LINEAR,
                AddressU: D3D11_TEXTURE_ADDRESS_CLAMP,
                AddressV: D3D11_TEXTURE_ADDRESS_CLAMP,
                AddressW: D3D11_TEXTURE_ADDRESS_CLAMP,
                MaxLOD: f32::MAX,
                ..Default::default()
            };
            let mut sampler = None;
            gpu.device
                .CreateSamplerState(&sd, Some(&mut sampler))
                .context("CreateSamplerState(glass)")?;

            let rd = D3D11_RASTERIZER_DESC {
                FillMode: D3D11_FILL_SOLID,
                CullMode: D3D11_CULL_NONE,
                DepthClipEnable: false.into(),
                ..Default::default()
            };
            let mut rast = None;
            gpu.device
                .CreateRasterizerState(&rd, Some(&mut rast))
                .context("CreateRasterizerState(glass)")?;

            let mut bd_none = D3D11_BLEND_DESC::default();
            bd_none.RenderTarget[0] = D3D11_RENDER_TARGET_BLEND_DESC {
                BlendEnable: false.into(),
                RenderTargetWriteMask: D3D11_COLOR_WRITE_ENABLE_ALL.0 as u8,
                ..Default::default()
            };
            let mut blend_none = None;
            gpu.device
                .CreateBlendState(&bd_none, Some(&mut blend_none))
                .context("CreateBlendState(none)")?;

            let mut bd_premul = D3D11_BLEND_DESC::default();
            bd_premul.RenderTarget[0] = D3D11_RENDER_TARGET_BLEND_DESC {
                BlendEnable: true.into(),
                SrcBlend: D3D11_BLEND_ONE,
                DestBlend: D3D11_BLEND_INV_SRC_ALPHA,
                BlendOp: D3D11_BLEND_OP_ADD,
                SrcBlendAlpha: D3D11_BLEND_ONE,
                DestBlendAlpha: D3D11_BLEND_INV_SRC_ALPHA,
                BlendOpAlpha: D3D11_BLEND_OP_ADD,
                RenderTargetWriteMask: D3D11_COLOR_WRITE_ENABLE_ALL.0 as u8,
            };
            let mut blend_premul = None;
            gpu.device
                .CreateBlendState(&bd_premul, Some(&mut blend_premul))
                .context("CreateBlendState(premul)")?;

            let cd = D3D11_BUFFER_DESC {
                ByteWidth: size_of::<GlassUniforms>() as u32,
                Usage: D3D11_USAGE_DYNAMIC,
                BindFlags: D3D11_BIND_CONSTANT_BUFFER.0 as u32,
                CPUAccessFlags: D3D11_CPU_ACCESS_WRITE.0 as u32,
                ..Default::default()
            };
            let mut cbuf = None;
            gpu.device
                .CreateBuffer(&cd, None, Some(&mut cbuf))
                .context("CreateBuffer(glass uniforms)")?;

            Ok(Self {
                vs_blur_h: vs_blur_h.context("no vs_blur_h")?,
                ps_blur_h: ps_blur_h.context("no ps_blur_h")?,
                vs_glass: vs_glass.context("no vs_glass")?,
                ps_glass: ps_glass.context("no ps_glass")?,
                sampler: sampler.context("no sampler")?,
                rast: rast.context("no rast")?,
                blend_none: blend_none.context("no blend_none")?,
                blend_premul: blend_premul.context("no blend_premul")?,
                cbuf: cbuf.context("no cbuf")?,
                tex_size: (0, 0),
                backdrop_tex: None,
                backdrop_srv: None,
                blur_h_tex: None,
                blur_h_rtv: None,
                blur_h_srv: None,
            })
        }
    }

    fn ensure_textures(&mut self, gpu: &Gpu, size: (u32, u32)) -> Result<()> {
        if self.tex_size == size && self.backdrop_tex.is_some() && self.blur_h_tex.is_some() {
            return Ok(());
        }
        unsafe {
            let sharp_desc = D3D11_TEXTURE2D_DESC {
                Width: size.0,
                Height: size.1,
                MipLevels: 1,
                ArraySize: 1,
                Format: DXGI_FORMAT_B8G8R8A8_UNORM,
                SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                Usage: D3D11_USAGE_DEFAULT,
                BindFlags: D3D11_BIND_SHADER_RESOURCE.0 as u32,
                ..Default::default()
            };
            let mut sharp_tex = None;
            gpu.device
                .CreateTexture2D(&sharp_desc, None, Some(&mut sharp_tex))
                .context("CreateTexture2D(glass backdrop)")?;
            let sharp_tex = sharp_tex.context("no glass backdrop tex")?;
            let mut sharp_srv = None;
            gpu.device
                .CreateShaderResourceView(&sharp_tex, None, Some(&mut sharp_srv))
                .context("CreateSRV(glass backdrop)")?;

            let bw = (size.0 / 2).max(1);
            let bh = (size.1 / 2).max(1);
            let blur_desc = D3D11_TEXTURE2D_DESC {
                Width: bw,
                Height: bh,
                MipLevels: 1,
                ArraySize: 1,
                Format: DXGI_FORMAT_B8G8R8A8_UNORM,
                SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                Usage: D3D11_USAGE_DEFAULT,
                BindFlags: (D3D11_BIND_RENDER_TARGET | D3D11_BIND_SHADER_RESOURCE).0 as u32,
                ..Default::default()
            };
            let mut blur_tex = None;
            gpu.device
                .CreateTexture2D(&blur_desc, None, Some(&mut blur_tex))
                .context("CreateTexture2D(glass blur_h)")?;
            let blur_tex = blur_tex.context("no glass blur_h tex")?;
            let mut blur_rtv = None;
            gpu.device
                .CreateRenderTargetView(&blur_tex, None, Some(&mut blur_rtv))
                .context("CreateRTV(glass blur_h)")?;
            let mut blur_srv = None;
            gpu.device
                .CreateShaderResourceView(&blur_tex, None, Some(&mut blur_srv))
                .context("CreateSRV(glass blur_h)")?;

            self.tex_size = size;
            self.backdrop_tex = Some(sharp_tex);
            self.backdrop_srv = Some(sharp_srv.context("no glass backdrop srv")?);
            self.blur_h_tex = Some(blur_tex);
            self.blur_h_rtv = Some(blur_rtv.context("no glass blur_h rtv")?);
            self.blur_h_srv = Some(blur_srv.context("no glass blur_h srv")?);
            Ok(())
        }
    }

    /// Renders active Liquid Glass overlays for `pic_hwnd` onto `back` / `back_rtv`.
    /// No-op when there are no active rects.
    pub fn draw(
        &mut self,
        gpu: &Gpu,
        pic_hwnd: HWND,
        back: &ID3D11Texture2D,
        back_rtv: &ID3D11RenderTargetView,
        size: (u32, u32),
    ) -> Result<()> {
        if size.0 == 0 || size.1 == 0 {
            return Ok(());
        }
        let Some((rects, ppp, is_light)) = snapshot(pic_hwnd) else {
            return Ok(());
        };
        let count = rects.len().min(MAX_GLASS_RECTS);
        if count == 0 {
            return Ok(());
        }

        self.ensure_textures(gpu, size)?;
        let bw = (size.0 / 2).max(1);
        let bh = (size.1 / 2).max(1);

        let mut uniforms = GlassUniforms {
            screen_info: [size.0 as f32, size.1 as f32, ppp, if is_light { 1.0 } else { 0.0 }],
            flags: [count as f32, 0.0, bw as f32, bh as f32],
            rects: [GlassRectGpu::default(); MAX_GLASS_RECTS],
        };
        for (i, r) in rects.iter().take(count).enumerate() {
            uniforms.rects[i] = GlassRectGpu {
                rect: [r.x, r.y, r.w, r.h],
                params: [r.radius, r.alpha, r.refract_px, 0.0],
            };
        }

        unsafe {
            let ctx = &gpu.ctx;

            // Upload uniforms.
            let mut mapped = D3D11_MAPPED_SUBRESOURCE::default();
            ctx.Map(&self.cbuf, 0, D3D11_MAP_WRITE_DISCARD, 0, Some(&mut mapped))
                .context("Map(glass cbuf)")?;
            std::ptr::copy_nonoverlapping(
                &uniforms as *const GlassUniforms as *const u8,
                mapped.pData as *mut u8,
                size_of::<GlassUniforms>(),
            );
            ctx.Unmap(&self.cbuf, 0);

            // Snapshot the current swapchain backbuffer (video + cursor + caption) into backdrop_tex.
            let sharp_tex = self.backdrop_tex.as_ref().expect("ensured above");
            ctx.CopyResource(sharp_tex, back);

            let sharp_srv = self.backdrop_srv.clone();
            let blur_rtv = self.blur_h_rtv.clone();
            let blur_srv = self.blur_h_srv.clone();
            let cbuf = Some(self.cbuf.clone());
            let samp = Some(self.sampler.clone());

            // Clear SRV slots before binding blur_h_rtv as render target.
            ctx.PSSetShaderResources(0, Some(&[None, None]));
            ctx.IASetInputLayout(None);
            ctx.IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLESTRIP);
            ctx.RSSetState(&self.rast);
            ctx.VSSetConstantBuffers(0, Some(&[cbuf.clone()]));
            ctx.PSSetConstantBuffers(0, Some(&[cbuf]));
            ctx.PSSetSamplers(0, Some(&[samp]));

            // Pass 1: horizontal 17-tap Gaussian blur into half-res blur_h_tex.
            let vp_blur = D3D11_VIEWPORT {
                TopLeftX: 0.0,
                TopLeftY: 0.0,
                Width: bw as f32,
                Height: bh as f32,
                MinDepth: 0.0,
                MaxDepth: 1.0,
            };
            ctx.RSSetViewports(Some(&[vp_blur]));
            ctx.OMSetRenderTargets(Some(&[blur_rtv]), None);
            ctx.OMSetBlendState(&self.blend_none, None, u32::MAX);
            ctx.VSSetShader(&self.vs_blur_h, None);
            ctx.PSSetShader(&self.ps_blur_h, None);
            ctx.PSSetShaderResources(0, Some(&[sharp_srv.clone()]));
            ctx.DrawInstanced(4, count as u32, 0, 0);

            // Pass 2: vertical 17-tap Gaussian blur + Liquid Glass optical shader onto backbuffer.
            let vp_full = D3D11_VIEWPORT {
                TopLeftX: 0.0,
                TopLeftY: 0.0,
                Width: size.0 as f32,
                Height: size.1 as f32,
                MinDepth: 0.0,
                MaxDepth: 1.0,
            };
            ctx.RSSetViewports(Some(&[vp_full]));
            ctx.OMSetRenderTargets(Some(&[Some(back_rtv.clone())]), None);
            ctx.OMSetBlendState(&self.blend_premul, None, u32::MAX);
            ctx.VSSetShader(&self.vs_glass, None);
            ctx.PSSetShader(&self.ps_glass, None);
            ctx.PSSetShaderResources(0, Some(&[sharp_srv, blur_srv]));
            ctx.DrawInstanced(4, count as u32, 0, 0);

            // Unbind SRVs & RTV so next frame's CopyResource / VideoProcessor has no hazards.
            ctx.PSSetShaderResources(0, Some(&[None, None]));
            ctx.OMSetRenderTargets(Some(&[None]), None);
            ctx.OMSetBlendState(None, None, u32::MAX);
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hlsl_shaders_compile() {
        compile_hlsl(HLSL, s!("vs_blur_h"), s!("vs_5_0")).expect("vs_blur_h");
        compile_hlsl(HLSL, s!("ps_blur_h"), s!("ps_5_0")).expect("ps_blur_h");
        compile_hlsl(HLSL, s!("vs_glass"), s!("vs_5_0")).expect("vs_glass");
        compile_hlsl(HLSL, s!("ps_glass"), s!("ps_5_0")).expect("ps_glass");
    }
}
