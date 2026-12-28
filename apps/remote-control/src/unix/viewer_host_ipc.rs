//! The lobby gives its child one full-duplex socket as stdin. The UI owns the
//! main thread. Each device gets its own session worker and lifecycle.
use std::{
    collections::HashMap,
    io::{BufRead, BufReader, Write},
    os::{fd::AsFd, unix::net::UnixStream},
    path::{Path, PathBuf},
    sync::{Arc, Mutex, OnceLock},
    time::{Duration, Instant},
};

use anyhow::{Context, Result, ensure};
use iroh::{EndpointId, SecretKey};
use serde::{Deserialize, Serialize, de::DeserializeOwned};

use crate::{log, tabs::OpenTarget, view, window::ViewerWindowHandle};

#[derive(Serialize, Deserialize)]
pub(crate) enum LobbyToHost {
    NewSession {
        id: EndpointId,
        name: String,
        session_key: [u8; 32],
        proof: String,
        dial: String,
        view_args: Vec<String>,
        target: OpenTarget,
        click_at_ms: u64,
    },
    CancelSession { id: EndpointId },
    RevealSession { id: EndpointId },
}

#[derive(Serialize, Deserialize)]
pub(crate) enum HostToLobby {
    Status { id: EndpointId, line: String },
    ShowLobby,
}

pub(crate) fn send(socket: &Mutex<UnixStream>, msg: &impl Serialize) -> Result<()> {
    let mut line = serde_json::to_vec(msg)?;
    line.push(b'\n');
    socket.lock().unwrap().write_all(&line).context("write viewer-host IPC message")
}

pub(crate) fn receive<T: DeserializeOwned>(reader: &mut impl BufRead) -> Result<Option<T>> {
    let mut line = String::new();
    if reader.read_line(&mut line)? == 0 { return Ok(None); }
    Ok(Some(serde_json::from_str(&line)?))
}

static LOBBY: OnceLock<Mutex<UnixStream>> = OnceLock::new();

fn notify(msg: HostToLobby) {
    if let Some(writer) = LOBBY.get()
        && let Err(e) = send(writer, &msg)
    {
        log!("viewer-host: {e:#}");
    }
}

pub(crate) fn show_lobby() {
    notify(HostToLobby::ShowLobby);
}

pub(crate) fn start(key: &Path, on_disconnect: impl FnOnce() + Send + 'static) -> Result<()> {
    let prefs = crate::store::Settings::load_read_only(&crate::store::settings_path(key))?;
    crate::i18n::set_pref(prefs.language);
    crate::theme::set_axes(prefs.theme_axes);
    crate::theme::set_pref(crate::theme::ThemePref::Dark);
    #[cfg(target_os = "macos")]
    crate::macviewer::init_keys(key);

    let socket = UnixStream::from(std::io::stdin().as_fd().try_clone_to_owned()?);
    socket.peer_addr().context("viewer-host requires an inherited lobby socket")?;
    ensure!(LOBBY.set(Mutex::new(socket.try_clone()?)).is_ok(), "viewer-host already running");
    let key = key.to_owned();
    std::thread::Builder::new().name("viewer-host-ipc".into()).spawn(move || {
        if let Err(e) = serve(socket, key, prefs.cmd_as_ctrl) {
            log!("viewer-host: {e:#}");
        }
        on_disconnect();
    })?;
    Ok(())
}

fn serve(socket: UnixStream, key: PathBuf, cmd_as_ctrl: bool) -> Result<()> {
    let mut reader = BufReader::new(socket);
    // A pending entry reserves the device before the UI creates its window.
    let sessions = Arc::new(Mutex::new(HashMap::<EndpointId, Option<ViewerWindowHandle>>::new()));
    while let Some(msg) = receive(&mut reader)? {
        match msg {
            LobbyToHost::CancelSession { id } => {
                let window = sessions.lock().unwrap().remove(&id).flatten();
                if let Some(window) = window { window.close(); }
            }
            LobbyToHost::RevealSession { id } => {
                let window = sessions.lock().unwrap().get(&id).cloned().flatten();
                if let Some(window) = window { window.reveal(); }
            }
            LobbyToHost::NewSession { id, name, session_key, proof, dial, view_args, target, click_at_ms } => {
                let now = Instant::now();
                let click_at = now.checked_sub(Duration::from_millis(click_at_ms)).unwrap_or(now);
                sessions.lock().unwrap().insert(id, None);
                let registry = sessions.clone();
                let key = key.clone();
                let worker = std::thread::Builder::new().name("viewer-session".into()).spawn(move || {
                    let path = key.with_file_name(format!("session-{}.log", id.fmt_short()));
                    let sink = crate::lobby::open_session_log(&path)
                        .map(crate::session_log::Sink::new).unwrap_or(crate::session_log::Sink::Stderr);
                    // Delay the terminal event until teardown so a retry cannot receive
                    // status from an older connection to the same device.
                    let closed = Arc::new(Mutex::new(None));
                    let reason = closed.clone();
                    let pending = registry.clone();
                    let result = crate::session_log::root(sink, || {
                        let plan = view::DialPlan::from_node(&dial)?;
                        let args = view::ViewArgs::lobby_session(id, name, &plan, key, &view_args)?;
                        let launch = view::UnixHostedLaunch {
                            secret: SecretKey::from_bytes(&session_key),
                            proof, click_at, target, cmd_as_ctrl,
                            status_sink: Arc::new(move |line| {
                                if line.starts_with("@status closed") {
                                    *reason.lock().unwrap() = Some(line);
                                } else {
                                    notify(HostToLobby::Status { id, line });
                                }
                            }),
                            register: Box::new(move |window| {
                                let mut entries = pending.lock().unwrap();
                                let Some(slot) = entries.get_mut(&id) else { return false };
                                *slot = Some(window);
                                true
                            }),
                        };
                        view::run_unix_hosted(args, launch)
                    });
                    registry.lock().unwrap().remove(&id);
                    let line = closed.lock().unwrap().take().unwrap_or_else(|| match result {
                        Ok(()) => "@status closed".into(),
                        Err(e) => format!("@status failed\t{e:#}"),
                    });
                    notify(HostToLobby::Status { id, line });
                });
                if let Err(e) = worker {
                    sessions.lock().unwrap().remove(&id);
                    notify(HostToLobby::Status { id, line: format!("@status failed\t{e}") });
                }
            }
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn socket_keeps_session_boundaries_and_open_target() -> Result<()> {
        let (tx, rx) = UnixStream::pair()?;
        let tx = Mutex::new(tx);
        let peer = SecretKey::generate().public();
        let session_key = SecretKey::generate().to_bytes();
        send(&tx, &LobbyToHost::NewSession {
            id: peer, name: "Office\nPC".into(), session_key, proof: "proof".into(),
            dial: "127.0.0.1:4433\t\t\t1".into(), view_args: vec!["--view-only".into()],
            target: OpenTarget::NewWindow, click_at_ms: 42,
        })?;
        send(&tx, &LobbyToHost::CancelSession { id: peer })?;
        drop(tx);
        let mut reader = BufReader::new(rx);
        let Some(LobbyToHost::NewSession { id, session_key: key, target, dial, .. }) = receive(&mut reader)?
            else { panic!("expected session") };
        assert_eq!((id, key, target), (peer, session_key, OpenTarget::NewWindow));
        assert_eq!(view::DialPlan::from_node(&dial)?.addrs.len(), 1);
        assert!(matches!(receive(&mut reader)?, Some(LobbyToHost::CancelSession { id }) if id == peer));
        assert!(receive::<LobbyToHost>(&mut reader)?.is_none());
        Ok(())
    }
}
