use bytes::Bytes;
use rc_stream::wire::T_AUDIO_PCM24;
use tokio::{
    io::{AsyncRead, AsyncReadExt},
    sync::mpsc::Sender,
};

pub mod agent;
pub mod codec;
pub mod config;
pub mod red;
#[cfg_attr(target_os = "macos", path = "../mac/audio.rs")]
#[cfg_attr(target_os = "linux", path = "../linux/audio.rs")]
pub mod wasapi;

const PCM24_HEADER: usize = 8;
const MAX_LOSSLESS_FRAME: usize = 65_536;

/// STREAM_AUDIO uses a big-endian length, unlike the local audio-agent pipe.
pub(crate) fn pack_pcm24(seq: u16, ch: u8, rate: u32, payload: &[u8]) -> Vec<u8> {
    let body_len = PCM24_HEADER + payload.len();
    let mut wire = Vec::with_capacity(4 + body_len);
    wire.extend_from_slice(&(body_len as u32).to_be_bytes());
    wire.push(codec::CODEC_PCM24);
    wire.extend_from_slice(&seq.to_be_bytes());
    wire.push(ch);
    wire.extend_from_slice(&rate.to_be_bytes());
    wire.extend_from_slice(payload);
    wire
}

/// Own the QUIC stream so an early return stops unread data with code 0 on drop.
pub(crate) async fn recv_lossless_stream(mut recv: impl AsyncRead + Unpin, tx: Sender<Bytes>) {
    while let Ok(len) = recv.read_u32().await {
        let len = len as usize;
        if !(PCM24_HEADER..=MAX_LOSSLESS_FRAME).contains(&len) {
            return;
        }
        let mut body = vec![0; len];
        if recv.read_exact(&mut body).await.is_err() {
            return;
        }
        if body[0] != codec::CODEC_PCM24 {
            continue;
        }
        body[0] = T_AUDIO_PCM24;
        if !crate::uni_demux::offer_audio(&tx, Bytes::from(body)) {
            return;
        }
    }
}

/// RAII guard for Windows multimedia timer resolution (`timeBeginPeriod` / `timeEndPeriod`).
pub struct TimerPeriodGuard {
    period_ms: Option<u32>,
}

impl TimerPeriodGuard {
    pub fn enter(period_ms: u32) -> Self {
        let period_ms = period_ms.max(1);
        #[cfg(windows)]
        let ok = unsafe { windows::Win32::Media::timeBeginPeriod(period_ms) } == 0;
        // macOS timers are already fine-grained.
        #[cfg(not(windows))]
        let ok = false;
        Self { period_ms: ok.then_some(period_ms) }
    }
}

impl Drop for TimerPeriodGuard {
    fn drop(&mut self) {
        if let Some(_p) = self.period_ms.take() {
            #[cfg(windows)]
            unsafe {
                windows::Win32::Media::timeEndPeriod(_p)
            };
        }
    }
}

/// Control flags are sticky even if Windows coalesces multiple wake events.
pub struct PlayerSignal {
    stop: std::sync::atomic::AtomicBool,
    reset: std::sync::atomic::AtomicBool,
    #[cfg(windows)]
    wake: std::sync::Arc<wasapi::Event>,
}

impl PlayerSignal {
    pub fn new() -> anyhow::Result<Self> {
        Ok(Self {
            stop: false.into(),
            reset: false.into(),
            #[cfg(windows)]
            wake: wasapi::Event::new()?,
        })
    }

    pub fn request_stop(&self) {
        self.stop.store(true, std::sync::atomic::Ordering::Release);
        #[cfg(windows)]
        self.wake.signal();
    }

    pub fn request_reset(&self) {
        self.reset.store(true, std::sync::atomic::Ordering::Release);
        #[cfg(windows)]
        self.wake.signal();
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use tokio::sync::mpsc;

    #[tokio::test]
    async fn pcm24_wire() {
        let frame = pack_pcm24(0x1234, 1, 48_000, &[4, 5, 6]);
        assert_eq!(frame, [0, 0, 0, 11, 1, 0x12, 0x34, 1, 0, 0, 0xbb, 0x80, 4, 5, 6]);
        let mut stream = frame.clone();
        stream[4] = codec::CODEC_OPUS;
        stream.extend_from_slice(&frame);
        let (tx, mut rx) = mpsc::channel(2);
        recv_lossless_stream(stream.as_slice(), tx).await;
        let packet = rx.try_recv().unwrap();
        assert_eq!(packet[0], T_AUDIO_PCM24);
        assert_eq!(&packet[1..], &frame[5..]);
        assert!(rx.try_recv().is_err());

        for truncated in [&frame[..3], &frame[..frame.len() - 1]] {
            let (tx, mut rx) = mpsc::channel(1);
            recv_lossless_stream(truncated, tx).await;
            assert!(rx.try_recv().is_err());
        }
        for len in [7, 8, 65_536, 65_537] {
            let mut wire = (len as u32).to_be_bytes().to_vec();
            wire.resize(4 + len, codec::CODEC_PCM24);
            let (tx, mut rx) = mpsc::channel(1);
            recv_lossless_stream(wire.as_slice(), tx).await;
            assert_eq!(rx.try_recv().is_ok(), matches!(len, 8 | 65_536));
        }
    }
}
