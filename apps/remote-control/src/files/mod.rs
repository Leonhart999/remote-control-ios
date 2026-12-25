//! Minimal M2 file transfer built on `rc-files` (`rc/files/2`).

pub mod api;
#[cfg(any(feature = "desktop", test))]
pub(crate) mod client;
mod host;
mod platform;

pub(crate) use api::*;
pub(crate) use host::Host;
#[cfg(linux_desktop)]
pub(crate) use platform::{clip_child, clip_fd_path, clip_parent};
#[cfg(feature = "desktop")]
pub(crate) use platform::open_containing_folder;

/// Opens the host's configured or default file-transfer directory in the active user's file manager,
/// creating it first if needed.
#[cfg(feature = "desktop")]
pub(crate) fn open_host_transfer_dir(service: bool, key_path: Option<&std::path::Path>) -> Result<()> {
    let key = key_path.map(std::path::Path::to_path_buf).unwrap_or_else(crate::net::default_key_path);
    let settings = crate::store::Settings::load(&crate::store::settings_path(&key));
    let dir = crate::term_proc::as_file_user(service, |home| {
        platform::default_dir(home, settings.file_save_dir.as_deref(), true)
    })?;
    #[cfg(windows)]
    {
        if crate::winlist::focus_explorer_for_dir(&dir) {
            return Ok(());
        }
        crate::term_proc::open_folder_as_user(service, &dir)
    }
    #[cfg(not(windows))]
    {
        platform::open_containing_folder(&dir)
    }
}

use std::time::Duration;

use anyhow::{Result, anyhow, bail};
use iroh::endpoint::Connection;
use rc_proto::files::{WireMsg, decode_msg, encode_msg, validate_text};
use tokio::time::timeout;

const TEXT_IO_WAIT: Duration = Duration::from_secs(30);

pub(crate) fn new_batch_id() -> Result<[u8; 16]> {
    let mut bytes = [0u8; 16];
    getrandom::fill(&mut bytes).map_err(|e| anyhow!("{e}"))?;
    Ok(bytes)
}

pub(crate) fn new_nonce() -> Result<u128> {
    Ok(u128::from_be_bytes(new_batch_id()?))
}

pub(crate) fn new_job_id() -> Result<String> {
    Ok(format!("{:032x}", new_nonce()?))
}

/// Receives a single `TextPush` message on a dedicated text-intent connection.
/// Rejects any non-text message so a text connection can never write files.
pub(crate) async fn receive_text(
    conn: &Connection,
    receive: impl AsyncFnOnce(String) -> Result<(), u16>,
) -> Result<()> {
    let (mut out, mut input) = timeout(TEXT_IO_WAIT, conn.accept_bi()).await??;
    let mut len_buf = [0u8; 4];
    timeout(TEXT_IO_WAIT, input.read_exact(&mut len_buf)).await??;
    let len = u32::from_be_bytes(len_buf) as usize;
    anyhow::ensure!(len <= rc_proto::files::MAX_MSG, "text control frame too large");
    let mut body = vec![0u8; len];
    timeout(TEXT_IO_WAIT, input.read_exact(&mut body)).await??;
    let WireMsg::TextPush { text } = decode_msg(&body)? else {
        bail!("expected TextPush on text connection");
    };
    validate_text(&text)?;
    let reply = match receive(text).await {
        Ok(()) => WireMsg::BatchDone,
        Err(_) => WireMsg::Error { message: "对方未接受文字".into() },
    };
    timeout(TEXT_IO_WAIT, out.write_all(&encode_msg(&reply)?)).await??;
    out.finish()?;
    let _ = timeout(TEXT_IO_WAIT, out.stopped()).await;
    Ok(())
}
