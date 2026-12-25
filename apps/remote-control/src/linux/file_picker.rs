//! Local open dialog shared by the lobby and viewer. Call `pick` on a worker thread.
use std::path::PathBuf;

use anyhow::{Context, Result, ensure};
use crate::i18n::tr;

pub(crate) fn pick(folder: bool) -> Result<Vec<PathBuf>> {
    tokio::runtime::Builder::new_current_thread().enable_all().build()?.block_on(pick_async(folder))
}

pub(crate) async fn pick_async(folder: bool) -> Result<Vec<PathBuf>> {
    #[cfg(feature = "wayland-host")]
    {
        use ashpd::{Error, PortalError, desktop::{ResponseError, file_chooser::SelectedFiles}};

        // The sync entry's runtime is short-lived: don't bind ashpd's shared session bus to it.
        let result = async {
            let bus = zbus::Connection::session().await?;
            SelectedFiles::open_file().connection(Some(bus))
                .title(if folder { tr("选择文件夹", "Select folder") } else { tr("选择文件", "Select files") })
                .directory(folder).multiple(!folder).send().await?.response()
        }.await;
        match result {
            Ok(selection) => return selection.uris().iter().map(|uri| local_path(uri.as_str())).collect(),
            Err(Error::Response(ResponseError::Cancelled) | Error::Portal(PortalError::Cancelled(_))) => return Ok(Vec::new()),
            Err(e) if portal_unavailable(&e) => {}
            Err(e) => return Err(e.into()),
        }
    }
    let mut picker = tokio::process::Command::new("zenity");
    picker.arg("--file-selection");
    if folder {
        picker.arg("--directory");
    } else {
        picker.args(["--multiple", "--separator=//"]);
    }
    let output = picker.output().await.context(tr("无法启动 zenity 文件选择器", "Could not start the zenity file picker"))?;
    if output.status.code() == Some(1) {
        return Ok(Vec::new());
    }
    ensure!(output.status.success(), "zenity ({}): {}", output.status, String::from_utf8_lossy(&output.stderr).trim());
    let text = std::str::from_utf8(&output.stdout)?;
    let paths = text.strip_suffix('\n').unwrap_or(text);
    Ok(paths.split("//").filter(|s| !s.is_empty()).map(PathBuf::from).collect())
}

#[cfg(feature = "wayland-host")]
fn local_path(uri: &str) -> Result<PathBuf> {
    let url = reqwest::Url::parse(uri)?;
    let local = tr("请选择本地文件或文件夹", "Select a local file or folder");
    ensure!(url.scheme() == "file", "{local}");
    url.to_file_path().ok().context(local)
}

#[cfg(feature = "wayland-host")]
fn portal_unavailable(error: &ashpd::Error) -> bool {
    use ashpd::{Error, PortalError};
    use zbus::fdo::Error as Fdo;
    match error {
        Error::PortalNotFound(_) => true,
        Error::Zbus(bus) | Error::Portal(PortalError::ZBus(bus)) => match bus {
            zbus::Error::InputOutput(e) => matches!(e.kind(), std::io::ErrorKind::NotFound | std::io::ErrorKind::ConnectionRefused),
            zbus::Error::FDO(e) => matches!(**e, Fdo::ServiceUnknown(_) | Fdo::NameHasNoOwner(_) | Fdo::UnknownInterface(_) | Fdo::UnknownMethod(_)),
            _ => false,
        },
        _ => false,
    }
}

#[cfg(all(test, feature = "wayland-host"))]
mod tests {
    use super::*;

    #[test]
    fn portal_selection_is_local_and_decoded() {
        assert_eq!(local_path("file:///tmp/a%20b%23%25").unwrap(), PathBuf::from("/tmp/a b#%"));
        assert!(local_path("https://localhost/tmp/a").is_err());
        assert!(local_path("file://elsewhere/tmp/a").is_err());
    }

    #[test]
    fn absent_service_can_fall_back_but_denial_cannot() {
        use ashpd::{Error, PortalError, desktop::ResponseError};
        let bus = zbus::Error::FDO(Box::new(zbus::fdo::Error::ServiceUnknown(String::new())));
        assert!(portal_unavailable(&Error::Portal(PortalError::ZBus(bus))));
        assert!(!portal_unavailable(&Error::Portal(PortalError::NotAllowed(String::new()))));
        assert!(!portal_unavailable(&Error::Response(ResponseError::Cancelled)));
    }
}
