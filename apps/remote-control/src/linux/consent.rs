//! Local, one-use desktop grants. A saved device alone never grants a screen.
use std::{
    process::Stdio,
    sync::atomic::{AtomicUsize, Ordering},
    time::Duration,
};

use iroh::endpoint::Connection;
use tokio::{io::AsyncWriteExt, process::Command};

#[derive(Debug, PartialEq, Eq)]
pub(crate) enum Approval {
    Allowed,
    Denied,
    NoAnswer,
    Busy,
    Locked,
    SessionUnavailable,
    Unavailable,
}

static ACTIVE_PROMPTS: AtomicUsize = AtomicUsize::new(0);

pub(crate) fn is_prompt_active() -> bool {
    ACTIVE_PROMPTS.load(Ordering::Acquire) > 0
}

struct PromptGuard;

impl PromptGuard {
    fn enter() -> Self {
        ACTIVE_PROMPTS.fetch_add(1, Ordering::AcqRel);
        Self
    }
}

impl Drop for PromptGuard {
    fn drop(&mut self) {
        ACTIVE_PROMPTS.fetch_sub(1, Ordering::AcqRel);
    }
}

async fn monitored(peer: &str, purpose: &str, preview: Option<&str>) -> Approval {
    let login = match crate::wayland::Login::connect().await {
        Ok(login) => login,
        Err(e) => {
            crate::log!("desktop: cannot monitor local approval: {e:#}");
            return Approval::SessionUnavailable;
        }
    };
    let active = async || match login.active().await {
        Ok(true) => Approval::Allowed,
        Ok(false) => Approval::Locked,
        Err(e) => {
            crate::log!("desktop: cannot verify local approval: {e:#}");
            Approval::SessionUnavailable
        }
    };
    match active().await {
        Approval::Allowed => {}
        other => return other,
    }
    tokio::select! {
        biased;
        revoked = login.revoked() => match revoked {
            Err(e) if e.is::<crate::wayland::Locked>() => Approval::Locked,
            other => {
                crate::log!("desktop: lost approval monitor: {other:?}");
                Approval::SessionUnavailable
            }
        },
        answer = ask(peer, purpose, preview) => match answer {
            Approval::Allowed => active().await,
            other => other,
        }
    }
}

async fn ask(peer: &str, purpose: &str, preview: Option<&str>) -> Approval {
    let _guard = PromptGuard::enter();
    ask_zenity(Command::new("zenity"), peer, purpose, preview).await
}

// A foreground host without a lobby still requires explicit local consent.
async fn ask_zenity(mut prompt: Command, peer: &str, purpose: &str, preview: Option<&str>) -> Approval {
    let device_label = crate::i18n::tr("设备", "Device");
    let title = format!("--title={}", crate::i18n::tr("远程控制", "Remote Control"));
    let mut text = format!("{device_label}: {peer}\n\n{purpose}");
    if let Some(preview) = preview {
        let checkbox = format!("--checkbox={}", crate::i18n::tr("同意接收这段文字", "Accept this text"));
        prompt.args(["--text-info", &title, &checkbox]).stdin(Stdio::piped());
        text.push_str("\n\n");
        text.push_str(preview);
    } else {
        prompt.args(["--question", "--no-markup", "--default-cancel", &title, "--text", &text]);
    }
    let mut child = match prompt.kill_on_drop(true).spawn() {
        Ok(child) => child,
        Err(e) => {
            crate::log!("desktop: local approval requires the lobby or zenity: {e}");
            return Approval::Unavailable;
        }
    };
    let delivered = match child.stdin.take() {
        Some(mut stdin) => stdin.write_all(text.as_bytes()).await.is_ok(),
        None => true,
    };
    match child.wait().await {
        Ok(status) if status.success() => if delivered { Approval::Allowed } else { Approval::Unavailable },
        Ok(status) if status.code() == Some(1) => Approval::Denied,
        Ok(status) => {
            crate::log!("desktop: zenity exited unexpectedly: {status}");
            Approval::Unavailable
        }
        Err(e) => {
            crate::log!("desktop: waiting for zenity failed: {e}");
            Approval::Unavailable
        }
    }
}

#[cfg(test)]
#[test]
fn prompt_guard_tracks_active_dialog_count() {
    assert!(!is_prompt_active());
    let first = PromptGuard::enter();
    assert!(is_prompt_active());
    let second = PromptGuard::enter();
    assert!(is_prompt_active());
    drop(first);
    assert!(is_prompt_active());
    drop(second);
    assert!(!is_prompt_active());
}

#[cfg(test)]
#[tokio::test]
async fn zenity_text_requires_checkbox_and_sends_the_whole_body_only_on_stdin() {
    let device = crate::i18n::tr("设备", "Device");
    let title = crate::i18n::tr("远程控制", "Remote Control");
    let checkbox = crate::i18n::tr("同意接收这段文字", "Accept this text");
    let preview = "<b>literal</b>\n--example";
    for (code, expected) in [("0", Approval::Allowed), ("1", Approval::Denied), ("2", Approval::Unavailable)] {
        let mut prompt = Command::new("sh");
        prompt.args(["-c", r#"
            [ "$#" = 3 ] && [ "$1" = --text-info ] &&
            [ "$2" = "--title=$TITLE" ] && [ "$3" = "--checkbox=$CHECKBOX" ] &&
            [ "$(cat)" = "$BODY" ] || exit 3
            exit "$CODE"
        "#, "zenity"])
            .env("TITLE", title).env("CHECKBOX", checkbox).env("CODE", code)
            .env("BODY", format!("{device}: peer\n\npurpose\n\n{preview}"));
        assert_eq!(ask_zenity(prompt, "peer", "purpose", Some(preview)).await, expected);
    }
}

pub(super) async fn approved(conn: &Connection, peer: &str, purpose: &str, preview: Option<&str>) -> Approval {
    tokio::select! {
        biased;
        _ = conn.closed() => Approval::NoAnswer,
        a = tokio::time::timeout(Duration::from_secs(30), monitored(peer, purpose, preview)) => a.unwrap_or(Approval::NoAnswer),
    }
}
