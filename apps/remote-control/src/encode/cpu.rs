//! CPU H.264 for Windows hosts without a registered software encoder.
use anyhow::{Context, Result, ensure};
use openh264::{
    OpenH264API, Timestamp,
    encoder::{BitRate, Complexity, Encoder, EncoderConfig, FrameRate, FrameType, RateControlMode, UsageType, VuiConfig},
    formats::YUVSlices,
};
use openh264_sys2::{
    ENCODER_OPTION_BITRATE, ENCODER_OPTION_MAX_BITRATE, SBitrateInfo, SPATIAL_LAYER_0, SPATIAL_LAYER_ALL,
};

use super::{BitstreamNormalizer, Encoded};

#[derive(Debug)]
pub(crate) struct UnsupportedFormat;

impl std::fmt::Display for UnsupportedFormat {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("OpenH264 needs even dimensions from 16x16 to 3840x2160 or 2160x3840, at most 60 fps")
    }
}

impl std::error::Error for UnsupportedFormat {}

pub(super) struct CpuEncoder {
    codec: Option<Encoder>,
    width: usize,
    height: usize,
    fps: u32,
    index: i64,
    chroma: Vec<u8>,
}

impl CpuEncoder {
    pub(super) fn new(width: u32, height: u32, fps: u32) -> Result<Self> {
        // The binding checks its limits only on the first frame. Reject here so
        // the pipeline can retry at its regular software fallback size and rate.
        ensure!(
            (16..=2160).contains(&width.min(height)) && width.max(height) <= 3840
                && width.is_multiple_of(2) && height.is_multiple_of(2) && fps <= 60,
            UnsupportedFormat
        );
        Ok(Self {
            codec: None,
            width: width as usize,
            height: height as usize,
            fps: fps.max(1),
            index: 0,
            chroma: vec![0; (width * height / 2) as usize],
        })
    }

    pub(super) fn sample_time(&self) -> (i64, i64) {
        let duration = 10_000_000 / i64::from(self.fps);
        (self.index * duration, duration)
    }

    pub(super) fn request_key(&mut self) {
        // OpenH264 starts with an IDR and accepts requests after initialization.
        if let Some(codec) = &mut self.codec {
            codec.force_intra_frame();
        }
    }

    pub(super) fn set_bitrate(&mut self, previous: u32, bps: u32) -> bool {
        if bps == 0 || bps > i32::MAX as u32 {
            return false;
        }
        // The host often lowers the initial rate before submitting a picture.
        let Some(codec) = &mut self.codec else { return true; };
        let mut rate = SBitrateInfo { iLayer: SPATIAL_LAYER_0, iBitrate: bps as i32 };
        // SAFETY: Both options synchronously consume SBitrateInfo. Only rate
        // control changes, leaving the binding's cached picture geometry valid.
        unsafe {
            let api = codec.raw_api();
            if bps > previous && api.set_option(ENCODER_OPTION_MAX_BITRATE, (&raw mut rate).cast()) != 0 {
                return false;
            }
            rate.iLayer = SPATIAL_LAYER_ALL;
            api.set_option(ENCODER_OPTION_BITRATE, (&raw mut rate).cast()) == 0
        }
    }

    pub(super) fn encode(
        &mut self, nv12: &[u8], bitrate: u32, normalizer: &mut BitstreamNormalizer,
    ) -> Result<Option<Encoded>> {
        let (w, h) = (self.width, self.height);
        let expected = w * h * 3 / 2;
        ensure!(nv12.len() >= expected, "NV12 buffer too small: got {}, need {expected}", nv12.len());
        let (y, uv) = nv12[..expected].split_at(w * h);
        // NV12 and I420 share Y. Split only the interleaved chroma into reusable planes.
        let (u, v) = self.chroma.split_at_mut(w * h / 4);
        for ((u, v), pair) in u.iter_mut().zip(v.iter_mut()).zip(uv.chunks_exact(2)) {
            *u = pair[0];
            *v = pair[1];
        }
        let picture = YUVSlices::new((y, u, v), (w, h), (w, w / 2, w / 2));
        let timestamp = Timestamp::from_millis(self.index as u64 * 1000 / u64::from(self.fps));
        let codec = match &mut self.codec {
            Some(codec) => codec,
            None => {
                let config = EncoderConfig::new()
                    .usage_type(UsageType::ScreenContentRealTime)
                    .adaptive_quantization(false)
                    .background_detection(false)
                    .complexity(Complexity::Low)
                    .rate_control_mode(RateControlMode::Bitrate)
                    .bitrate(BitRate::from_bps(bitrate))
                    .max_frame_rate(FrameRate::from_hz(self.fps as f32))
                    .skip_frames(true)
                    .vui(VuiConfig::bt709());
                self.codec.insert(Encoder::with_api_config(OpenH264API::from_source(), config)?)
            }
        };
        let frame = codec.encode_at(&picture, timestamp).context("OpenH264 encode")?;
        self.index += 1;
        if frame.frame_type() == FrameType::Skip {
            return Ok(None);
        }
        let data = frame.to_vec();
        Ok((!data.is_empty()).then(|| normalizer.frame(data, None)))
    }
}
