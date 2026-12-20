//! Explicit, connection-scoped microphone uplink. Never replay a request or PCM
//! on redial, including when the UI retains its session token across the switch.
use std::{
    sync::{Arc, Mutex, mpsc},
    time::{Duration, Instant},
};

use iroh::endpoint::Connection;
use rc_audio::{FRAME_SAMPLES, microphone::{Encoder, FrameBudget, MAX_AGE}};
use rc_net::net::{PathKind, SEND_BUFFER, selected_path};
use rc_proto::proto::Msg;
use tokio::sync::{Notify, mpsc::UnboundedSender};

const ACK_TIMEOUT: Duration = Duration::from_secs(5);
type Frame = (Instant, [i16; FRAME_SAMPLES]);

#[derive(Default)]
struct State {
    // Set only by Info on this connection; not the session's redial-capable queue.
    control: Option<UnboundedSender<Msg>>,
    stream: u32,
    pending: Option<Instant>,
    frames: Option<mpsc::SyncSender<Frame>>,
    budget: FrameBudget,
}

impl State {
    fn code(&self) -> u8 {
        if self.control.is_none() { 0 } else if self.frames.is_some() { 3 }
        else if self.pending.is_some() { 2 } else { 1 }
    }

    fn stop(&mut self, notify_host: bool) {
        if notify_host && self.code() >= 2 && let Some(tx) = &self.control {
            let _ = tx.send(Msg::Microphone { stream: self.stream, enabled: false });
        }
        self.pending = None;
        self.frames = None;
    }
}

#[derive(Default)]
pub(crate) struct Microphone {
    state: Mutex<State>,
    changed: Notify,
}

impl Microphone {
    pub fn code(&self) -> u8 {
        self.state.lock().unwrap().code()
    }

    pub fn advertise(&self, supported: bool, tx: &UnboundedSender<Msg>) {
        let mut s = self.state.lock().unwrap();
        if supported == s.control.is_some() { return; }
        s.stop(true);
        s.control = supported.then(|| tx.clone());
        self.changed.notify_one();
    }

    pub fn reset(&self) {
        let mut s = self.state.lock().unwrap();
        s.stop(false);
        s.control = None;
        self.changed.notify_one();
    }

    pub fn set(&self, enabled: bool) -> bool {
        let mut s = self.state.lock().unwrap();
        if !enabled {
            s.stop(true);
        } else {
            if s.code() != 1 { return false; }
            s.stream = s.stream.wrapping_add(1).max(1);
            if s.control.as_ref().unwrap().send(Msg::Microphone { stream: s.stream, enabled }).is_err() {
                s.control = None;
                self.changed.notify_one();
                return false;
            }
            s.pending = Some(Instant::now() + ACK_TIMEOUT);
        }
        self.changed.notify_one();
        true
    }

    /// Called on the capture thread: never wait for control, encoding or transport.
    pub fn push(&self, samples: &[i16]) -> bool {
        let Ok(pcm) = <&[i16; FRAME_SAMPLES]>::try_from(samples) else { return false };
        let Ok(mut s) = self.state.try_lock() else { return false };
        let now = Instant::now();
        if s.frames.is_none() || !s.budget.accept(now) { return false; }
        s.frames.as_ref().unwrap().try_send((now, *pcm)).is_ok()
    }

    /// A matching success is the only transition that makes PCM admissible.
    pub fn reply(self: &Arc<Self>, stream: u32, active: bool, conn: &Connection) {
        let mut s = self.state.lock().unwrap();
        if stream != s.stream || s.code() < 2 { return; }
        if !active {
            s.stop(false);
        } else if let Some(deadline) = s.pending {
            if Instant::now() >= deadline || conn.close_reason().is_some() {
                s.stop(true);
            } else {
                let (tx, rx) = mpsc::sync_channel::<Frame>(3);
                let (mic, conn) = (Arc::downgrade(self), conn.clone());
                let worker = std::thread::Builder::new().name("rc-mic-opus".into()).spawn(move || {
                    let Ok(mut encoder) = Encoder::new() else {
                        if let Some(mic) = mic.upgrade() { mic.failed(stream); }
                        return;
                    };
                    let mut seq = 0u16;
                    while let Ok((at, pcm)) = rx.recv() {
                        if Instant::now().saturating_duration_since(at) > MAX_AGE { continue; }
                        let Ok(packet) = encoder.encode(stream, seq, &pcm) else {
                            if let Some(mic) = mic.upgrade() { mic.failed(stream); }
                            break;
                        };
                        seq = seq.wrapping_add(1);
                        let Some(mic) = mic.upgrade() else { break };
                        let current = mic.state.lock().unwrap();
                        if current.stream != stream || current.frames.is_none() || conn.close_reason().is_some() { break; }
                        // Match the desktop media policy: self-hosted relays are allowed,
                        // but never transmit while a public relay is the selected path.
                        // Also yield to ACKs rather than filling the large video QUIC buffer.
                        if at.elapsed() <= MAX_AGE && conn.datagram_send_buffer_space() >= SEND_BUFFER - 512
                            && matches!(selected_path(&conn).0, PathKind::Direct | PathKind::Relay) {
                            let _ = conn.send_datagram(packet);
                        }
                    }
                });
                if worker.is_ok() {
                    s.pending = None;
                    s.budget = FrameBudget::default();
                    s.frames = Some(tx);
                } else {
                    s.stop(true);
                }
            }
        }
        self.changed.notify_one();
    }

    fn failed(&self, stream: u32) {
        let mut s = self.state.lock().unwrap();
        if s.stream == stream {
            s.stop(true);
            self.changed.notify_one();
        }
    }

    /// The session task delivers platform callbacks, never an engine-lock holder.
    pub async fn changed(&self) {
        let deadline = self.state.lock().unwrap().pending;
        if let Some(deadline) = deadline {
            if tokio::time::timeout_at(deadline.into(), self.changed.notified()).await.is_err() {
                let mut s = self.state.lock().unwrap();
                if s.pending == Some(deadline) { s.stop(true); }
            }
        } else {
            self.changed.notified().await;
        }
    }
}

/// Drop before returning on any terminal path. Emit reset before a redial can
/// advertise again, even if the UI has not observed the previous notification.
pub(crate) struct Events<'a> {
    mic: &'a Microphone,
    cb: &'a dyn crate::session::Callback,
    token: u64,
    last: u8,
}

impl<'a> Events<'a> {
    pub fn new(mic: &'a Microphone, cb: &'a dyn crate::session::Callback, token: u64) -> Self {
        Self { mic, cb, token, last: 0 }
    }

    pub fn publish(&mut self) {
        let code = self.mic.code();
        if code != self.last {
            self.last = code;
            self.cb.on_microphone_state(self.token, code);
        }
    }

    pub fn reset(&mut self) {
        self.mic.reset();
        self.publish();
    }
}

impl Drop for Events<'_> {
    fn drop(&mut self) { self.reset(); }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn microphone_opt_in_is_not_replayed_on_disconnect_or_capability_loss() {
        let mic = Microphone::default();
        let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel();
        mic.advertise(false, &tx);
        assert!(!mic.set(true));
        assert_eq!(mic.code(), 0);
        assert!(rx.try_recv().is_err());
        mic.advertise(true, &tx);
        assert_eq!(mic.code(), 1);
        assert!(mic.set(true));
        assert_eq!(mic.code(), 2);
        assert!(!mic.set(true));
        assert!(!mic.push(&[1; FRAME_SAMPLES]));
        assert!(matches!(rx.try_recv(), Ok(Msg::Microphone { stream: 1, enabled: true })));
        mic.advertise(true, &tx);
        assert_eq!(mic.code(), 2);
        mic.advertise(false, &tx);
        assert!(matches!(rx.try_recv(), Ok(Msg::Microphone { stream: 1, enabled: false })));
        mic.reset();
        mic.advertise(true, &tx);
        assert_eq!(mic.code(), 1);
        assert!(rx.try_recv().is_err());
        assert!(mic.set(true));
        assert!(matches!(rx.try_recv(), Ok(Msg::Microphone { stream: 2, enabled: true })));
        mic.reset();
        assert!(!mic.set(true));
        assert!(rx.try_recv().is_err());
    }

    #[tokio::test]
    async fn microphone_timeout_cancels_activation_without_enabling_capture() {
        let mic = Microphone::default();
        let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel();
        mic.advertise(true, &tx);
        assert!(mic.set(true));
        assert!(matches!(rx.try_recv(), Ok(Msg::Microphone { stream: 1, enabled: true })));
        mic.changed().await;
        mic.state.lock().unwrap().pending = Some(Instant::now());
        mic.changed().await;
        assert_eq!(mic.code(), 1);
        assert!(!mic.push(&[0; FRAME_SAMPLES]));
        assert!(matches!(rx.try_recv(), Ok(Msg::Microphone { stream: 1, enabled: false })));
    }

    #[test]
    fn microphone_push_is_exact_nonblocking_and_bounded() {
        let mic = Microphone::default();
        let (tx, _ctrl) = tokio::sync::mpsc::unbounded_channel();
        mic.advertise(true, &tx);
        let (tx, frames) = mpsc::sync_channel(1);
        mic.state.lock().unwrap().frames = Some(tx);
        let frame = [123; FRAME_SAMPLES];
        assert!(!mic.push(&frame[..FRAME_SAMPLES - 1]));
        assert!(!mic.push(&[0; FRAME_SAMPLES + 1]));
        let busy = mic.state.lock().unwrap();
        assert!(!mic.push(&frame));
        drop(busy);
        assert!(mic.push(&frame));
        assert!(!mic.push(&frame));
        assert_eq!(frames.try_recv().unwrap().1, frame);
        assert!(mic.set(false));
        assert!(!mic.push(&frame));
        assert_eq!(mic.code(), 1);
        assert!(matches!(frames.try_recv(), Err(mpsc::TryRecvError::Disconnected)));
    }
}
