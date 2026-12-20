//! Windows sink for an authorized viewer's microphone. The local process must
//! opt in to an exact render endpoint. No default device, recording, or driver.
use std::{
    sync::{Arc, Mutex, OnceLock, atomic::{AtomicBool, Ordering}, mpsc},
    time::{Duration, Instant},
};

use anyhow::{Result, bail, ensure};
use bytes::Bytes;
use iroh::endpoint::Connection;
use rc_audio::{
    AudioPlayout, DecodedFrame, FRAME_SAMPLES, PlayoutPacket, SAMPLE_RATE,
    microphone::{self, FrameBudget, MAX_AGE},
};
use tokio::sync::mpsc::UnboundedSender;
use windows::Win32::{
    Devices::FunctionDiscovery::PKEY_Device_FriendlyName,
    Media::Audio::{
        AUDCLNT_SHAREMODE_SHARED, AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM,
        AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY, DEVICE_STATE_ACTIVE, IAudioClient,
        IAudioRenderClient, IMMDevice, IMMDeviceEnumerator, MMDeviceEnumerator, eRender,
    },
    System::Com::{
        CLSCTX_ALL, CoCreateInstance, CoTaskMemFree, STGM_READ,
        StructuredStorage::{PropVariantClear, PropVariantToStringAlloc},
    },
};

use super::wasapi::{ComGuard, device_id, stereo_f32_wfx};
use crate::proto::Msg;

// Only the interactive CLI may set this, never a viewer, paired peer or service.
static OUTPUT: OnceLock<String> = OnceLock::new();
static IN_USE: AtomicBool = AtomicBool::new(false);

fn endpoints() -> Result<Vec<(String, IMMDevice)>> {
    let enumerator: IMMDeviceEnumerator = unsafe { CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL) }?;
    let devices = unsafe { enumerator.EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE) }?;
    let mut outputs = Vec::new();
    for i in 0..unsafe { devices.GetCount() }? {
        if let Ok(device) = unsafe { devices.Item(i) }
            && let Ok(id) = device_id(&device) && !id.is_empty()
        {
            outputs.push((id, device));
        }
    }
    Ok(outputs)
}

fn name(device: &IMMDevice) -> Result<String> {
    unsafe {
        let props = device.OpenPropertyStore(STGM_READ)?;
        let mut value = props.GetValue(&PKEY_Device_FriendlyName)?;
        let text = PropVariantToStringAlloc(&value);
        let _ = PropVariantClear(&mut value);
        let text = text?;
        let result = text.to_string();
        CoTaskMemFree(Some(text.0.cast()));
        Ok(result?)
    }
}

pub fn list_outputs() -> Result<()> {
    let _com = ComGuard::init()?;
    println!("Windows render endpoints (virtual input requires an existing audio cable driver):");
    for (id, device) in endpoints()? {
        println!("{}\t{id}", name(&device).unwrap_or_else(|_| "(unnamed)".into()));
    }
    Ok(())
}

fn exact_output(selected: &str) -> Result<IMMDevice> {
    for (id, device) in endpoints()? {
        if id == selected { return Ok(device); }
    }
    bail!("Microphone output is not an active render endpoint; see microphone-outputs")
}

pub fn select_output(id: &str) -> Result<()> {
    let _com = ComGuard::init()?;
    exact_output(id)?;
    ensure!(OUTPUT.set(id.to_owned()).is_ok(), "Microphone output already selected");
    Ok(())
}

type Packet = (Instant, PlayoutPacket);

struct Slot {
    stream: u32,
    ready: bool,
    packets: mpsc::SyncSender<Packet>,
    budget: FrameBudget,
    cancelled: Arc<AtomicBool>,
}

impl Drop for Slot {
    fn drop(&mut self) {
        self.cancelled.store(true, Ordering::Release);
    }
}

#[derive(Default)]
struct State {
    offered: bool,
    last_stream: u32,
    last_open: Option<Instant>,
    slot: Option<Slot>,
}

impl State {
    fn reserve(&mut self, stream: u32, now: Instant) -> bool {
        if !self.offered || self.slot.is_some() || stream <= self.last_stream
            || self.last_open.is_some_and(|at| now.saturating_duration_since(at) < Duration::from_millis(500))
        {
            return false;
        }
        self.last_stream = stream;
        self.last_open = Some(now);
        true
    }

    fn stop(&mut self, stream: u32) {
        if self.slot.as_ref().is_some_and(|slot| slot.stream == stream) { self.slot = None; }
    }
}

/// Owned by this authenticated desktop connection's existing datagram reader.
#[derive(Default)]
pub(crate) struct Receiver(Mutex<State>);

// A renderer or codec failure must not strand the output lease or leave the
// viewer sending indefinitely. A stopped stream cannot revoke its successor.
struct OutputLease {
    receiver: std::sync::Weak<Receiver>,
    stream: u32,
    reply: UnboundedSender<Msg>,
}

impl Drop for OutputLease {
    fn drop(&mut self) {
        if let Some(receiver) = self.receiver.upgrade() {
            receiver.0.lock().unwrap().stop(self.stream);
        }
        IN_USE.store(false, Ordering::Release);
        let _ = self.reply.send(Msg::MicrophoneState { stream: self.stream, active: false });
    }
}

fn can_offer(primary: bool, read_only: bool, service: bool, selected: bool) -> bool {
    primary && !read_only && !service && selected
}

impl Receiver {
    pub fn offer(&self, primary: bool, read_only: bool, service: bool) -> bool {
        let enabled = can_offer(primary, read_only, service, OUTPUT.get().is_some());
        self.0.lock().unwrap().offered = enabled;
        enabled
    }

    pub fn stop(&self) {
        self.0.lock().unwrap().slot = None;
    }

    pub fn request(self: &Arc<Self>, stream: u32, enabled: bool, available: bool,
        conn: &Connection, out: &UnboundedSender<Msg>) {
        let mut state = self.0.lock().unwrap();
        if !enabled {
            state.stop(stream);
            return;
        }
        let reject = Msg::MicrophoneState { stream, active: false };
        let Some(id) = OUTPUT.get() else { return };
        if !available || !state.reserve(stream, Instant::now()) || IN_USE.swap(true, Ordering::AcqRel) {
            let _ = out.send(reject);
            return;
        }
        // At most one WASAPI worker per host, including while a slow COM open is pending.
        let (packets, rx) = mpsc::sync_channel(5);
        let cancelled = Arc::new(AtomicBool::new(false));
        state.slot = Some(Slot { stream, ready: false, packets, budget: FrameBudget::default(), cancelled: cancelled.clone() });
        let (receiver, conn, reply) = (Arc::downgrade(self), conn.clone(), out.clone());
        let result = std::thread::Builder::new().name("rc-mic-output".into()).spawn(move || {
            let lease = OutputLease { receiver, stream, reply };
            let run = play(id, &rx, &cancelled, &conn, || {
                let Some(receiver) = lease.receiver.upgrade() else { return false };
                let mut state = receiver.0.lock().unwrap();
                let Some(slot) = state.slot.as_mut().filter(|s| s.stream == stream) else { return false };
                slot.ready = lease.reply.send(Msg::MicrophoneState { stream, active: true }).is_ok();
                slot.ready
            });
            if let Err(e) = run { crate::log!("remote microphone output stopped: {e:#}"); }
        });
        if result.is_err() {
            IN_USE.store(false, Ordering::Release);
            state.stop(stream);
            let _ = out.send(reject);
        }
    }

    /// The feedback task also handles video ACKs: no decode, waits or I/O here.
    pub fn push(&self, data: &Bytes) {
        let Ok(mut state) = self.0.try_lock() else { return };
        let Some(slot) = state.slot.as_mut().filter(|s| s.ready) else { return };
        let Some(packet) = microphone::parse(data, slot.stream) else { return };
        let now = Instant::now();
        if slot.budget.accept(now) { let _ = slot.packets.try_send((now, packet)); }
    }
}

fn play(id: &str, rx: &mpsc::Receiver<Packet>, cancelled: &AtomicBool, conn: &Connection,
    ready: impl FnOnce() -> bool) -> Result<()> {
    let _com = ComGuard::init()?;
    // Re-resolve by ID at every start. Device removal fails closed, never redirects.
    let device = exact_output(id)?;
    let client: IAudioClient = unsafe { device.Activate(CLSCTX_ALL, None) }?;
    let flags = AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM | AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY;
    let format = stereo_f32_wfx(SAMPLE_RATE);
    unsafe { client.Initialize(AUDCLNT_SHAREMODE_SHARED, flags, 800_000, 0, &format, None) }?;
    let capacity = unsafe { client.GetBufferSize() }? as usize;
    ensure!(capacity >= FRAME_SAMPLES, "Output buffer smaller than one microphone frame");
    let render: IAudioRenderClient = unsafe { client.GetService() }?;
    let mut playout = AudioPlayout::new(true)?;
    if cancelled.load(Ordering::Acquire) || conn.close_reason().is_some() { return Ok(()); }
    unsafe { client.Start() }?;
    if !ready() { return Ok(()); }
    let mut last = Instant::now();
    while !cancelled.load(Ordering::Acquire) && conn.close_reason().is_none() {
        match rx.recv_timeout(Duration::from_millis(8)) {
            Ok((at, packet)) if at.elapsed() <= MAX_AGE => {
                last = at;
                playout.push_packet(packet, at, true);
            }
            Ok(_) | Err(mpsc::RecvTimeoutError::Timeout) => {}
            Err(mpsc::RecvTimeoutError::Disconnected) => break,
        }
        if last.elapsed() > Duration::from_secs(8) || cancelled.load(Ordering::Acquire) { break; }
        let now = Instant::now();
        playout.tick_and_prime(now);
        let padding = unsafe { client.GetCurrentPadding() }? as usize;
        if padding + FRAME_SAMPLES > capacity || padding > FRAME_SAMPLES * 2 { continue; }
        let buffered_ms = (padding * 1000 / SAMPLE_RATE as usize) as u32;
        let Some(DecodedFrame::Opus { ch: 1, samples }) = playout.next_frame(now, buffered_ms) else {
            playout.check_idle(now, true, padding == 0);
            continue;
        };
        if samples.len() != FRAME_SAMPLES || cancelled.load(Ordering::Acquire) { continue; }
        // The initialized client format is always stereo float. Duplicate mono;
        // WASAPI handles shared-mode sample rate / channel conversion if needed.
        unsafe {
            let dst = render.GetBuffer(FRAME_SAMPLES as u32)?;
            let stereo = std::slice::from_raw_parts_mut(dst.cast::<f32>(), FRAME_SAMPLES * 2);
            for (pair, &sample) in stereo.chunks_exact_mut(2).zip(samples.iter()) {
                pair.fill(if sample.is_finite() { sample.clamp(-1.0, 1.0) } else { 0.0 });
            }
            render.ReleaseBuffer(FRAME_SAMPLES as u32, 0)?;
        }
    }
    unsafe { client.Stop()?; client.Reset()?; }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn microphone_cli_is_off_by_default_and_accepts_endpoint_ids_only_as_explicit_arguments() {
        use clap::Parser;
        use crate::{Cli, Cmd};
        let args = |values: &[&str]| Cli::try_parse_from(values).unwrap().cmd.unwrap();
        assert!(matches!(args(&["rc", "microphone-outputs"]), Cmd::MicrophoneOutputs));
        assert!(matches!(args(&["rc", "host"]), Cmd::Host(a) if a.microphone_output.is_none()));
        assert!(matches!(args(&["rc", "host", "--microphone-output", "id"]),
            Cmd::Host(a) if a.microphone_output.as_deref() == Some("id")));
        assert!(matches!(args(&["rc", "lobby", "--microphone-output", "id"]), Cmd::Lobby(_)));
        assert!(Cli::try_parse_from(["rc", "host", "--microphone-output"]).is_err());
    }

    #[test]
    fn microphone_requires_local_selection_and_limits_activation_attempts() {
        let receiver = Receiver::default();
        assert!(!receiver.offer(true, false, false));
        assert!(can_offer(true, false, false, true));
        assert!(!can_offer(false, false, false, true));
        assert!(!can_offer(true, true, false, true));
        assert!(!can_offer(true, false, true, true));
        let mut s = receiver.0.lock().unwrap();
        let now = Instant::now();
        assert!(!s.reserve(1, now));
        s.offered = true;
        assert!(!s.reserve(0, now));
        assert!(s.reserve(1, now));
        assert!(!s.reserve(2, now));
        assert!(!s.reserve(1, now + Duration::from_secs(1)));
        assert!(s.reserve(2, now + Duration::from_secs(1)));
    }

    #[test]
    fn microphone_drops_before_ack_after_disconnect_and_across_streams() {
        let receiver = Receiver::default();
        let (packets, rx) = mpsc::sync_channel(1);
        let cancelled = Arc::new(AtomicBool::new(false));
        receiver.0.lock().unwrap().slot = Some(Slot {
            stream: 7, ready: false, budget: FrameBudget::default(), packets, cancelled: cancelled.clone(),
        });
        let data = Bytes::from_static(&[microphone::TAG, 0, 0, 0, 7, 0, 1, 0xf8, 0xff, 0xfe]);
        receiver.push(&data);
        assert!(rx.try_recv().is_err());
        receiver.0.lock().unwrap().slot.as_mut().unwrap().ready = true;
        receiver.0.lock().unwrap().stop(6);
        receiver.push(&Bytes::from_static(&[microphone::TAG, 0, 0, 0, 6, 0, 1, 0xf8, 0xff, 0xfe]));
        assert!(rx.try_recv().is_err());
        receiver.push(&data);
        receiver.push(&data);
        assert_eq!(rx.try_recv().unwrap().1.seq, 1);
        assert!(rx.try_recv().is_err());
        receiver.stop();
        assert!(cancelled.load(Ordering::Acquire));
        receiver.push(&data);
        assert!(matches!(rx.try_recv(), Err(mpsc::TryRecvError::Disconnected)));
    }
}
