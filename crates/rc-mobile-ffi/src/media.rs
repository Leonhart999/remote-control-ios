//! Native sinks opt in only when they can report actual presentation/discard or playback.
use std::{num::NonZeroU32, time::Instant};

use rc_mobile::media::{
    annex_b::{self, Codec, Kind},
    audio_budget::AudioBudget,
    media_gate::{FrameTicket, MediaGate},
};

use super::*;

#[derive(Default, Deserialize)]
#[serde(rename_all = "snake_case")]
pub(super) enum PixelFormat {
    #[default]
    Rgba,
    Argb,
}

pub(super) fn dock_layout(
    width: u16, height: u16, mut pixels: Vec<[u8; 4]>, format: PixelFormat,
    fit: rc_mobile::media::dock_icon::Fit, canvas: u16,
) -> serde_json::Value {
    if matches!(format, PixelFormat::Argb) {
        for pixel in &mut pixels { pixel.rotate_left(1); }
    }
    match rc_mobile::media::dock_icon::layout(&mut pixels, width.into(), height.into(), canvas, fit) {
        Some(layout) => json!({"ok":true,"crop":layout.crop,"dest":layout.dest,"pixels":pixels}),
        None => json!({"ok":false,"error":"invalid or empty dock icon"}),
    }
}

#[derive(Default)]
pub(super) struct Outputs {
    video: Option<Video>,
    audio: Option<Audio>,
}

struct Video {
    sink: i64,
    gate: MediaGate,
    pending: Vec<((u32, u32), FrameTicket)>,
    stream: Option<(u32, i32)>,
    clock: Instant,
}

struct Audio {
    sink: i64,
    rate: u32,
    channels: u8,
    budget: AudioBudget,
}

impl Outputs {
    pub(super) fn video(
        &mut self,
        codec: i32,
        key: bool,
        epoch: u32,
        frame: u32,
        bytes: &[u8],
    ) -> Option<bool> {
        let Some(v) = &mut self.video else {
            return Some(key);
        };
        if v.stream.replace((epoch, codec)) != Some((epoch, codec)) {
            v.gate.require_key();
        }
        let id = (epoch, frame);
        if v.pending.iter().any(|(k, _)| *k == id) {
            return None;
        }
        let key = key
            || v.gate.needs_key()
                && match codec {
                    0 | 1 => {
                        annex_b::units(if codec == 0 { Codec::H264 } else { Codec::Hevc }, bytes)
                            .any(|u| matches!(u.kind, Kind::Idr | Kind::OtherRandomAccess))
                    }
                    _ => false,
                };
        let ticket = v.gate.submit(key, v.clock.elapsed())?;
        v.pending.push((id, ticket));
        Some(key)
    }

    pub(super) fn audio(&mut self, rate: u32, channels: u8, bytes: usize) -> bool {
        let Some(a) = &mut self.audio else {
            return true;
        };
        if (a.rate, a.channels) != (rate, channels) {
            // Deliver the first packet of the new format so native can reopen its output.
            self.audio = None;
            return true;
        }
        let stride = usize::from(channels) * 2;
        bytes.is_multiple_of(stride)
            && u32::try_from(bytes / stride).is_ok_and(|n| a.budget.admit(n))
    }

    pub(super) fn report(&mut self, kind: u8, sink: i64, w: i32, h: i32) -> i32 {
        if sink <= 0 {
            return RC_ERR_INVALID_ARG;
        }
        match kind {
            RC_MEDIA_VIDEO_OPEN => {
                self.video = Some(Video {
                    sink,
                    gate: MediaGate::default(),
                    pending: Vec::with_capacity(4),
                    stream: None,
                    clock: Instant::now(),
                });
            }
            RC_MEDIA_AUDIO_OPEN => {
                let Some(rate) = u32::try_from(w).ok().and_then(NonZeroU32::new) else {
                    return RC_ERR_INVALID_ARG;
                };
                if !(1..=8).contains(&h) {
                    return RC_ERR_INVALID_ARG;
                }
                self.audio = Some(Audio {
                    sink,
                    rate: rate.get(),
                    channels: h as u8,
                    budget: AudioBudget::new(rate),
                });
            }
            RC_MEDIA_VIDEO_PRESENTED | RC_MEDIA_VIDEO_DISCARDED => {
                let Some(v) = self.video.as_mut().filter(|v| v.sink == sink) else {
                    return RC_ERR_REJECTED;
                };
                let Some(i) = v
                    .pending
                    .iter()
                    .position(|(k, _)| *k == (w as u32, h as u32))
                else {
                    return RC_ERR_REJECTED;
                };
                v.gate.finish(
                    v.pending.swap_remove(i).1,
                    kind == RC_MEDIA_VIDEO_PRESENTED,
                    v.clock.elapsed(),
                );
            }
            RC_MEDIA_AUDIO_CONSUMED | RC_MEDIA_AUDIO_DISCARDED => {
                let Some(a) = self.audio.as_mut().filter(|a| a.sink == sink) else {
                    return RC_ERR_REJECTED;
                };
                let Ok(frames) = u32::try_from(w) else {
                    return RC_ERR_INVALID_ARG;
                };
                if kind == RC_MEDIA_AUDIO_CONSUMED {
                    a.budget.consume(frames);
                } else if !a.budget.discard(frames) {
                    return RC_ERR_INVALID_ARG;
                }
            }
            RC_MEDIA_VIDEO_CLOSE if self.video.as_ref().is_some_and(|v| v.sink == sink) => {
                self.video = None
            }
            RC_MEDIA_AUDIO_CLOSE if self.audio.as_ref().is_some_and(|a| a.sink == sink) => {
                self.audio = None
            }
            _ => return RC_ERR_REJECTED,
        }
        RC_OK
    }

    pub(super) fn need_key(&mut self, sink: i64) -> Option<bool> {
        let v = self.video.as_mut().filter(|v| v.sink == sink)?;
        let due = v.gate.request_keyframe(v.clock.elapsed());
        if due { v.pending.clear(); }
        Some(due)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Duration;

    #[test]
    fn recovery_poll_replaces_callback_tickets_and_rejects_late_reports() {
        let mut o = Outputs::default();
        assert_eq!(o.report(RC_MEDIA_VIDEO_OPEN, 1, 0, 0),RC_OK);
        for frame in 0..4 { assert_eq!(o.video(0, frame == 0, 7, frame, &[]),Some(frame == 0)); }
        o.video.as_mut().unwrap().clock = Instant::now() - Duration::from_secs(2);
        assert_eq!(o.need_key(1),Some(true));
        assert_eq!(o.video(0,false,7,4,&[]),None);
        assert_eq!(o.video(0,true,7,5,&[]),Some(true));
        assert_eq!(o.report(RC_MEDIA_VIDEO_PRESENTED,1,7,0),RC_ERR_REJECTED);
        assert_eq!(o.report(RC_MEDIA_VIDEO_DISCARDED,1,7,2),RC_ERR_REJECTED);
        assert_eq!(o.report(RC_MEDIA_VIDEO_PRESENTED,1,7,5),RC_OK);
    }
}
