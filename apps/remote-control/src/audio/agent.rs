//! Host-side audio controller (`AudioHost`) and user-session `audio-agent`
//! subcommand for service mode.

use std::{
    fs::File,
    io::{BufRead, BufReader, Read, Write},
    sync::{
        Arc, Mutex,
        atomic::{AtomicBool, AtomicU8, Ordering},
    },
    thread::JoinHandle,
    time::{Duration, Instant},
};

use anyhow::Result;
use bytes::Bytes;
use iroh::endpoint::{Connection, SendStream};

use super::{
    codec::{CODEC_OPUS, CODEC_PCM24},
    red::{MAX_RED_DATAGRAM, RedEncoder},
    wasapi::{CaptureEvent, CaptureLoop, CaptureState},
};
use crate::{
    log,
    proto::{AudioCfg, HOST_VOL_UNCHANGED, Msg, STREAM_AUDIO},
    term_proc,
};

const CMD_CONFIG: u8 = 1;
const CMD_RED_LEVEL: u8 = 3;
#[cfg(win_mac_desktop)]
const CMD_CAPTURE_ENABLED: u8 = 4;
const EVT_HOST_AUDIO_STATE: u8 = 0xFE;

fn encode_cmd(cmd: u8, cfg: AudioCfg) -> [u8; 9] {
    let mut pkt = [0u8; 9];
    pkt[0] = cmd;
    pkt[1] = cfg.enabled as u8;
    pkt[2] = cfg.channels.clamp(1, 2);
    pkt[3] = cfg.lossless as u8;
    pkt[4..8].copy_from_slice(&cfg.max_rate_hz.to_be_bytes());
    pkt[8] = if cfg.host_volume <= 100 { cfg.host_volume } else { HOST_VOL_UNCHANGED };
    pkt
}

fn encode_red_cmd(level: u8) -> [u8; 9] {
    let mut pkt = [0u8; 9];
    pkt[0] = CMD_RED_LEVEL;
    pkt[1] = level.min(2);
    pkt
}

/// `remote-control audio-agent`: captures system audio in the logged-in user's
/// session and writes framed audio packets to stdout.
pub fn serve() -> Result<()> {
    crate::stats::LOG_STDERR.store(true, Ordering::Relaxed);
    let shared = Arc::new(CaptureState::new(false, 2, false));
    {
        let shared = shared.clone();
        std::thread::Builder::new()
            .name("audio-agent-in".into())
            .spawn(move || {
                let mut stdin = std::io::stdin().lock();
                let mut cmd = [0u8; 9];
                while stdin.read_exact(&mut cmd).is_ok() {
                    match cmd[0] {
                        CMD_CONFIG => {
                            let host_volume = if cmd[8] <= 100 { cmd[8] } else { HOST_VOL_UNCHANGED };
                            shared.channels.store(cmd[2].clamp(1, 2), Ordering::Relaxed);
                            shared.lossless.store(cmd[3] != 0, Ordering::Relaxed);
                            let max_rate = u32::from_be_bytes([cmd[4], cmd[5], cmd[6], cmd[7]]);
                            shared.max_rate_hz.store(max_rate, Ordering::Relaxed);
                            shared.host_volume.store(host_volume, Ordering::Relaxed);
                            if host_volume <= 100 {
                                shared.host_volume_gen.fetch_add(1, Ordering::Relaxed);
                            }
                            shared.enabled.store(cmd[1] != 0, Ordering::Release);
                            shared.notify();
                        }
                        CMD_RED_LEVEL => {
                            shared.red_level.store(cmd[1].min(2), Ordering::Relaxed);
                            shared.notify();
                        }
                        #[cfg(win_mac_desktop)]
                        CMD_CAPTURE_ENABLED => {
                            shared.enabled.store(cmd[1] != 0, Ordering::Release);
                            shared.notify();
                        }
                        _ => {}
                    }
                }
                shared.stop.store(true, Ordering::SeqCst);
                shared.notify();
                std::thread::sleep(Duration::from_millis(300));
                std::process::exit(0);
            })?;
    }

    let mut out = std::io::stdout().lock();
    let mut frame = Vec::with_capacity(4 + 8 + 16_384);
    CaptureLoop::run(&shared, |evt| match evt {
        CaptureEvent::Packet { codec, seq, ch, rate, payload } => {
            let body_len = 8 + payload.len();
            if body_len > 65_536 {
                return true;
            }
            frame.clear();
            frame.extend_from_slice(&(body_len as u32).to_le_bytes());
            frame.push(codec);
            frame.extend_from_slice(&seq.to_be_bytes());
            frame.push(ch);
            frame.extend_from_slice(&rate.to_be_bytes());
            frame.extend_from_slice(payload);
            out.write_all(&frame).is_ok() && out.flush().is_ok()
        }
        CaptureEvent::HostState { volume, muted } => {
            frame.clear();
            frame.extend_from_slice(&8u32.to_le_bytes());
            frame.extend_from_slice(&[EVT_HOST_AUDIO_STATE, volume.min(100), muted as u8, 0, 0, 0, 0, 0]);
            out.write_all(&frame).is_ok() && out.flush().is_ok()
        }
    })
}

struct AgentConfig {
    cfg: AudioCfg,
    paused: bool,
    stdin: Option<File>,
}

impl AgentConfig {
    fn capture_config(&self) -> AudioCfg {
        AudioCfg { enabled: self.cfg.enabled && !self.paused, ..self.cfg }
    }

    fn configure(&mut self, state: &CaptureState, new_cfg: AudioCfg) {
        let host_volume = if new_cfg.host_volume <= 100 { new_cfg.host_volume } else { HOST_VOL_UNCHANGED };
        self.cfg = AudioCfg { channels: new_cfg.channels.clamp(1, 2), host_volume, ..new_cfg };
        let new_cfg = self.capture_config();
        state.channels.store(new_cfg.channels, Ordering::Relaxed);
        state.lossless.store(new_cfg.lossless, Ordering::Relaxed);
        state.max_rate_hz.store(new_cfg.max_rate_hz, Ordering::Relaxed);
        state.host_volume.store(new_cfg.host_volume, Ordering::Relaxed);
        if new_cfg.host_volume <= 100 {
            state.host_volume_gen.fetch_add(1, Ordering::Relaxed);
        }
        state.enabled.store(new_cfg.enabled, Ordering::Release);
        state.notify();

        self.write(&encode_cmd(CMD_CONFIG, new_cfg));
    }

    fn write(&mut self, packet: &[u8; 9]) {
        if let Some(stdin) = &mut self.stdin
            && stdin.write_all(packet).and_then(|_| stdin.flush()).is_err()
        {
            self.stdin = None;
        }
    }

    #[cfg(win_mac_desktop)]
    fn set_paused(&mut self, paused: bool, state: &CaptureState) {
        self.paused = paused;
        if self.cfg.enabled {
            state.enabled.store(!paused, Ordering::Release);
            state.notify();
            // Only gate capture: replaying SetAudio would reapply the user's host volume.
            let mut packet = [0; 9];
            packet[0] = CMD_CAPTURE_ENABLED;
            packet[1] = (!paused) as u8;
            self.write(&packet);
        }
    }
}

pub struct AudioControl {
    state: CaptureState,
    agent: Mutex<AgentConfig>,
    proc: Mutex<Option<Arc<term_proc::Proc>>>,
    sender: Mutex<AudioSender>,
}

pub struct AudioHost {
    stop: Arc<AtomicBool>,
    pub control: Arc<AudioControl>,
    thread: Option<JoinHandle<()>>,
}

impl AudioHost {
    pub fn start(
        conn: Connection,
        rt: tokio::runtime::Handle,
        red_level: Arc<AtomicU8>,
        ctrl_tx: tokio::sync::mpsc::UnboundedSender<Msg>,
    ) -> Self {
        let stop = Arc::new(AtomicBool::new(false));
        let control = Arc::new(AudioControl {
            state: CaptureState::new_with_red_level(false, 2, false, red_level.clone()),
            agent: Mutex::new(AgentConfig {
                cfg: AudioCfg {
                    enabled: false, channels: 2, lossless: false, max_rate_hz: 0, host_volume: HOST_VOL_UNCHANGED,
                },
                paused: false,
                stdin: None,
            }),
            proc: Mutex::new(None),
            sender: Mutex::new(AudioSender::new(conn.clone(), rt, red_level)),
        });

        let thread = {
            let (stop, control) = (stop.clone(), control.clone());
            std::thread::Builder::new()
                .name("audio-host".into())
                .spawn(move || {
                    #[cfg(win_mac_desktop)]
                    if crate::desktop::enabled() {
                        return run_service_agent(conn, ctrl_tx, stop, control);
                    }
                    run_in_process(conn, ctrl_tx, stop, control);
                })
                .ok()
        };

        Self { stop, control, thread }
    }
}

impl AudioControl {
    fn kill_agent(&self) {
        if let Some(proc) = self.proc.lock().unwrap().take() {
            proc.kill();
        }
    }

    pub fn set_paused(&self, paused: bool) {
        {
            let mut sender = self.sender.lock().unwrap();
            sender.paused = paused;
            if paused {
                sender.close_stream();
                sender.red_enc.reset();
            }
        }
        #[cfg(win_mac_desktop)]
        self.agent.lock().unwrap().set_paused(paused, &self.state);
    }

    pub fn configure(&self, cfg: AudioCfg) {
        self.agent.lock().unwrap().configure(&self.state, cfg);
    }
}

impl Drop for AudioHost {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::SeqCst);
        self.control.state.stop.store(true, Ordering::SeqCst);
        self.control.state.notify();
        // Dropping stdin signals EOF to audio-agent-in without a blocking pipe write.
        if let Ok(mut agent) = self.control.agent.try_lock() {
            agent.stdin.take();
        }
        if let Some(t) = self.thread.take() {
            if self.control.proc.lock().unwrap().is_some() {
                let deadline = Instant::now() + Duration::from_millis(250);
                while !t.is_finished() && Instant::now() < deadline {
                    std::thread::sleep(Duration::from_millis(10));
                }
                self.control.kill_agent();
            }
            let _ = t.join();
        }
    }
}

/// Bounded queue depth for lossless PCM24 frames (~160 ms at 10 ms/frame).
const LOSSLESS_QUEUE_CAP: usize = 16;

struct AudioSender {
    conn: Connection,
    rt: tokio::runtime::Handle,
    paused: bool,
    red_level: Arc<AtomicU8>,
    red_enc: RedEncoder,
    started_at: Instant,
    lossless_tx: Option<tokio::sync::mpsc::Sender<Vec<u8>>>,
    /// Monotonic connection-wide sequence number, surviving `audio-agent` restarts.
    tx_seq: u16,
}

impl AudioSender {
    fn new(
        conn: Connection,
        rt: tokio::runtime::Handle,
        red_level: Arc<AtomicU8>,
    ) -> Self {
        Self {
            conn,
            rt,
            paused: false,
            red_level,
            red_enc: RedEncoder::new(),
            started_at: Instant::now(),
            lossless_tx: None,
            tx_seq: 0,
        }
    }

    fn close_stream(&mut self) {
        // Dropping the sender causes the async writer task to finish the QUIC stream and exit.
        self.lossless_tx = None;
    }

    fn send(&mut self, codec: u8, _seq: u16, ch: u8, rate: u32, payload: &[u8]) {
        if self.paused {
            return;
        }
        let seq = self.tx_seq;
        self.tx_seq = self.tx_seq.wrapping_add(1);
        if codec == CODEC_OPUS {
            self.close_stream();
            let level = self.red_level.load(Ordering::Relaxed);
            let now_ms = self.started_at.elapsed().as_millis() as u64;
            // Only redundant copies are constrained by the path MTU.
            let max_red = if level == 0 {
                MAX_RED_DATAGRAM
            } else {
                self.conn.max_datagram_size().unwrap_or(MAX_RED_DATAGRAM).min(MAX_RED_DATAGRAM)
            };
            let pkt = self.red_enc.encode_with_limit(seq, ch, payload, level, now_ms, max_red);
            if crate::video_tx::audio_datagram_admitted(&self.conn, pkt.len()) {
                let _ = self.conn.send_datagram(Bytes::from(pkt));
            }
        } else if codec == CODEC_PCM24 {
            self.red_enc.reset();
            let wire = super::pack_pcm24(seq, ch, rate, payload);

            if self.lossless_tx.as_ref().is_none_or(|tx| tx.is_closed()) {
                let (tx, mut rx) = tokio::sync::mpsc::channel::<Vec<u8>>(LOSSLESS_QUEUE_CAP);
                let conn = self.conn.clone();
                self.rt.spawn(async move {
                    let mut stream: Option<SendStream> = None;
                    while let Some(buf) = rx.recv().await {
                        let res: Result<SendStream> = async {
                            let mut s = match stream.take() {
                                Some(s) => s,
                                None => {
                                    let mut s = conn.open_uni().await?;
                                    let _ = s.set_priority(10);
                                    s.write_all(&[STREAM_AUDIO]).await?;
                                    s
                                }
                            };
                            s.write_all(&buf).await?;
                            Ok(s)
                        }
                        .await;
                        match res {
                            Ok(s) => stream = Some(s),
                            Err(_) => stream = None,
                        }
                    }
                    if let Some(mut s) = stream.take() {
                        let _ = s.finish();
                    }
                });
                self.lossless_tx = Some(tx);
            }
            if let Some(tx) = &self.lossless_tx {
                let _ = tx.try_send(wire);
            }
        }
    }
}

impl Drop for AudioSender {
    fn drop(&mut self) {
        self.close_stream();
    }
}

fn run_in_process(
    conn: Connection,
    ctrl_tx: tokio::sync::mpsc::UnboundedSender<Msg>,
    stop: Arc<AtomicBool>,
    control: Arc<AudioControl>,
) {
    let state = &control.state;
    while !stop.load(Ordering::Relaxed) && conn.close_reason().is_none() {
        let r = CaptureLoop::run(state, |evt| {
            if stop.load(Ordering::Relaxed) || conn.close_reason().is_some() {
                return false;
            }
            match evt {
                CaptureEvent::Packet { codec, seq, ch, rate, payload } => {
                    control.sender.lock().unwrap().send(codec, seq, ch, rate, payload);
                }
                CaptureEvent::HostState { volume, muted } => {
                    if !state.enabled.load(Ordering::Relaxed) {
                        control.sender.lock().unwrap().close_stream();
                    }
                    let _ = ctrl_tx.send(Msg::HostAudioState { volume, muted });
                }
            }
            true
        });
        control.sender.lock().unwrap().close_stream();
        if let Err(e) = r
            && !stop.load(Ordering::Relaxed)
        {
            log!("audio capture: {e:#}; retrying in 2s");
            for _ in 0..20 {
                if stop.load(Ordering::Relaxed) || conn.close_reason().is_some() {
                    return;
                }
                std::thread::sleep(Duration::from_millis(100));
            }
        }
    }
}

fn run_service_agent(
    conn: Connection,
    ctrl_tx: tokio::sync::mpsc::UnboundedSender<Msg>,
    stop: Arc<AtomicBool>,
    control: Arc<AudioControl>,
) {
    let red_level = &control.state.red_level;
    while !stop.load(Ordering::Relaxed) && conn.close_reason().is_none() {
        let exec = match term_proc::self_piped("audio-agent") {
            Ok(e) => e,
            Err(e) => {
                log!("audio agent spawn: {e:#}; retrying in 2s");
                sleep_interruptible(&stop, Duration::from_secs(2));
                continue;
            }
        };

        let term_proc::Exec { proc, mut stdin, mut stdout, stderr, .. } = exec;
        let proc = Arc::new(proc);
        *control.proc.lock().unwrap() = Some(proc.clone());
        let reap = || {
            control.kill_agent();
            proc.wait();
        };
        // Drop may have checked the empty slot while self_piped was spawning.
        if stop.load(Ordering::SeqCst) {
            reap();
            return;
        }
        let _ = std::thread::Builder::new().name("audio-agent-err".into()).spawn(move || {
            for line in BufReader::new(stderr).lines().map_while(Result::ok) {
                log!("audio agent: {line}");
            }
        });

        let mut agent = control.agent.lock().unwrap();
        let init_pkt = encode_cmd(CMD_CONFIG, agent.capture_config());
        let mut last_red = red_level.load(Ordering::Relaxed).min(2);
        let red_pkt = encode_red_cmd(last_red);
        if let Err(e) = stdin.write_all(&init_pkt).and_then(|_| stdin.write_all(&red_pkt)).and_then(|_| stdin.flush()) {
            drop(agent);
            drop(stdin);
            drop(stdout);
            log!("audio agent initialization: {e:#}; retrying in 2s");
            reap();
            sleep_interruptible(&stop, Duration::from_secs(2));
            continue;
        }
        agent.stdin = Some(stdin);
        drop(agent);

        let mut len_buf = [0u8; 4];
        let mut body = Vec::new();
        while !stop.load(Ordering::Relaxed) && conn.close_reason().is_none() {
            if stdout.read_exact(&mut len_buf).is_err() {
                break;
            }
            let len = u32::from_le_bytes(len_buf) as usize;
            if !(8..=65_536).contains(&len) {
                break;
            }
            body.resize(len, 0);
            if stdout.read_exact(&mut body).is_err() {
                break;
            }
            let cur_red = red_level.load(Ordering::Relaxed).min(2);
            if cur_red != last_red {
                last_red = cur_red;
                control.agent.lock().unwrap().write(&encode_red_cmd(cur_red));
            }
            if body[0] == EVT_HOST_AUDIO_STATE {
                let _ = ctrl_tx.send(Msg::HostAudioState {
                    volume: body[1].min(100),
                    muted: body[2] != 0,
                });
                if !control.state.enabled.load(Ordering::Relaxed) {
                    control.sender.lock().unwrap().close_stream();
                }
            } else {
                let codec = body[0];
                let seq = u16::from_be_bytes([body[1], body[2]]);
                let ch = body[3].clamp(1, 2);
                let rate = u32::from_be_bytes([body[4], body[5], body[6], body[7]]);
                control.sender.lock().unwrap().send(codec, seq, ch, rate, &body[8..]);
            }
        }

        control.sender.lock().unwrap().close_stream();
        drop(stdout);
        reap();
        control.agent.lock().unwrap().stdin.take();

        if !stop.load(Ordering::Relaxed) && conn.close_reason().is_none() {
            sleep_interruptible(&stop, Duration::from_secs(2));
        }
    }
}

fn sleep_interruptible(stop: &AtomicBool, total: Duration) {
    let steps = (total.as_millis() / 100).max(1);
    for _ in 0..steps {
        if stop.load(Ordering::Relaxed) {
            return;
        }
        std::thread::sleep(Duration::from_millis(100));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[cfg(all(windows, win_mac_desktop))]
    #[tokio::test]
    async fn drop_reaps_wedged_child_with_blocked_stdin_and_stdout() {
        use std::sync::mpsc::channel;

        let (_host, _viewer, mut links) = crate::sessions::window_links(1).await;
        let (conn, _peer) = links.pop().unwrap();
        let exec = term_proc::exec(false,
            "[Console]::OpenStandardOutput().WriteByte(33); Start-Sleep -Seconds 8", None).unwrap();
        let (mut stdout, proc) = (exec.stdout, Arc::new(exec.proc));
        let mut ready = [0];
        stdout.read_exact(&mut ready).unwrap();
        assert_eq!(ready, [33]);
        let state = CaptureState::new(false, 2, false);
        let sender = AudioSender::new(conn, tokio::runtime::Handle::current(), state.red_level.clone());
        let control = Arc::new(AudioControl {
            state, sender: Mutex::new(sender), proc: Mutex::new(Some(proc.clone())),
            agent: Mutex::new(AgentConfig { cfg: AudioCfg::default(), paused: false, stdin: Some(exec.stdin) }),
        });
        let (locked, lock_held) = channel();
        let writer = {
            let control = control.clone();
            std::thread::spawn(move || {
                let mut agent = control.agent.lock().unwrap();
                locked.send(()).unwrap();
                agent.stdin.as_mut().unwrap().write_all(&vec![0; 1 << 20])
            })
        };
        lock_held.recv().unwrap();
        let (eof, read) = channel();
        let host = AudioHost {
            stop: Arc::new(AtomicBool::new(false)), control,
            thread: Some(std::thread::spawn(move || { eof.send(stdout.read(&mut [0])).unwrap(); })),
        };

        let start = Instant::now();
        drop(host);
        assert!(start.elapsed() < Duration::from_secs(3), "drop took {:?}", start.elapsed());
        assert_eq!(read.recv().unwrap().unwrap(), 0);
        assert!(writer.join().unwrap().is_err());
        assert_eq!(proc.wait(), 1); // TerminateJobObject, not the child's natural exit.
    }

    #[cfg(windows)]
    #[test]
    fn pause_gates_capture_and_agent_without_changing_user_settings() {
        use std::os::windows::io::OwnedHandle;

        let (mut reader, writer) = std::io::pipe().unwrap();
        let on = AudioCfg { enabled: true, host_volume: 42, ..AudioCfg::default() };
        let off = AudioCfg { enabled: false, ..on };
        let state = CaptureState::new(false, 2, false);
        let mut agent = AgentConfig {
            cfg: off, paused: false, stdin: Some(File::from(OwnedHandle::from(writer))),
        };
        let mut expected = Vec::new();

        agent.configure(&state, on);
        assert!(state.enabled.load(Ordering::Acquire));
        expected.extend(encode_cmd(CMD_CONFIG, on));
        let volume_gen = state.host_volume_gen.load(Ordering::Relaxed);
        for paused in [true, false, true] {
            agent.set_paused(paused, &state);
            assert_eq!(state.enabled.load(Ordering::Acquire), !paused);
            assert_eq!(agent.capture_config().enabled, !paused); // includes a newly spawned agent
            assert!(agent.cfg.enabled);
            assert_eq!(state.host_volume_gen.load(Ordering::Relaxed), volume_gen);
            expected.extend([CMD_CAPTURE_ENABLED, (!paused) as u8, 0, 0, 0, 0, 0, 0, 0]);
        }

        agent.configure(&state, off);
        agent.configure(&state, on);
        assert!(!state.enabled.load(Ordering::Acquire));
        expected.extend(encode_cmd(CMD_CONFIG, off));
        expected.extend(encode_cmd(CMD_CONFIG, off));
        agent.configure(&state, off);
        agent.set_paused(false, &state);
        assert!(!state.enabled.load(Ordering::Acquire));
        assert!(!agent.capture_config().enabled);
        drop(agent);
        expected.extend(encode_cmd(CMD_CONFIG, off));
        let mut actual = Vec::new();
        reader.read_to_end(&mut actual).unwrap();
        assert_eq!(actual, expected);
    }

    #[test]
    fn encode_cmd_carries_host_volume_in_last_byte() {
        let cfg = AudioCfg {
            enabled: true,
            channels: 1,
            lossless: true,
            max_rate_hz: 96_000,
            host_volume: 42,
        };
        let pkt = encode_cmd(CMD_CONFIG, cfg);
        assert_eq!(pkt.len(), 9);
        assert_eq!(pkt[0], CMD_CONFIG);
        assert_eq!(pkt[1], 1);
        assert_eq!(pkt[2], 1);
        assert_eq!(pkt[3], 1);
        assert_eq!(u32::from_be_bytes([pkt[4], pkt[5], pkt[6], pkt[7]]), 96_000);
        assert_eq!(pkt[8], 42);

        let unchanged = encode_cmd(CMD_CONFIG, AudioCfg::default());
        assert_eq!(unchanged[8], HOST_VOL_UNCHANGED);

        let out_of_range = encode_cmd(CMD_CONFIG, AudioCfg { host_volume: 150, ..AudioCfg::default() });
        assert_eq!(out_of_range[8], HOST_VOL_UNCHANGED);

        let red = encode_red_cmd(5);
        assert_eq!(red.len(), 9);
        assert_eq!(red[0], CMD_RED_LEVEL);
        assert_eq!(red[1], 2);
    }
}
