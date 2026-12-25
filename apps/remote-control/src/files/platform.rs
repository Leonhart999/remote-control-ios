use std::path::{Path, PathBuf};

#[cfg(windows)]
use anyhow::Context;
use anyhow::Result;

#[cfg(linux_desktop)]
use std::{
    ffi::{CStr, CString},
    fs::File,
    io,
    os::unix::{
        ffi::OsStrExt,
        io::{AsRawFd, FromRawFd},
    },
};

pub(crate) fn default_dir(home: &Path, configured: Option<&str>, create: bool) -> Result<PathBuf> {
    if let Some(dir) = configured.filter(|s| !s.is_empty()) {
        let path = Path::new(dir);
        if path.is_absolute() && path.is_dir() {
            #[cfg(unix)]
            if let Ok(canon) = path.canonicalize() {
                return Ok(canon);
            }
            return Ok(path.to_owned());
        }
        crate::log!("file save directory unavailable; using default");
    }

    let downloads = base_downloads_dir(home);
    #[cfg(unix)]
    let dest = {
        let base = if downloads.exists() {
            downloads.canonicalize().unwrap_or(downloads)
        } else if home.exists() {
            let rel = downloads.strip_prefix(home).unwrap_or(Path::new("Downloads"));
            home.canonicalize().unwrap_or_else(|_| home.to_owned()).join(rel)
        } else {
            downloads
        };
        base.join("RemoteControl")
    };
    #[cfg(not(unix))]
    let dest = downloads.join("RemoteControl");

    if create {
        std::fs::create_dir_all(&dest)?;
    }
    Ok(dest)
}

fn base_downloads_dir(home: &Path) -> PathBuf {
    #[cfg(all(target_os = "linux", not(feature = "desktop")))]
    {
        home.to_owned()
    }
    #[cfg(all(target_os = "linux", feature = "desktop"))]
    {
        if let Some(env) = std::env::var_os("XDG_DOWNLOAD_DIR").filter(|v| !v.is_empty()) {
            let p = PathBuf::from(env);
            if p.is_absolute() {
                return p;
            }
        }
        let cfg = home.join(".config").join("user-dirs.dirs");
        if let Ok(text) = std::fs::read_to_string(cfg)
            && let Some(dir) = parse_xdg_download_dir(&text, home)
        {
            return dir;
        }
        home.join("Downloads")
    }
    #[cfg(not(target_os = "linux"))]
    {
        home.join("Downloads")
    }
}

#[cfg(any(all(target_os = "linux", feature = "desktop"), test))]
fn parse_xdg_download_dir(contents: &str, home: &Path) -> Option<PathBuf> {
    for raw in contents.lines() {
        let line = raw.trim();
        let Some(rest) = line.strip_prefix("XDG_DOWNLOAD_DIR=") else {
            continue;
        };
        let val = rest.trim().trim_matches('"');
        if val.is_empty() {
            return None;
        }
        if let Some(sub) = val.strip_prefix("$HOME/") {
            return Some(home.join(sub));
        }
        if val == "$HOME" {
            return Some(home.to_owned());
        }
        let p = PathBuf::from(val);
        if val.starts_with('/') || p.is_absolute() {
            return Some(p);
        }
    }
    None
}

#[cfg(windows)]
pub(crate) fn public_download_dir() -> Result<PathBuf> {
    let public = PathBuf::from(std::env::var_os("PUBLIC").context("missing Public folder")?);
    let dest = public.join("Downloads").join("RemoteControl");
    std::fs::create_dir_all(&dest)?;
    Ok(dest)
}

/// Opens the system file manager revealing `path` (or opening it if it is a directory).
/// Never executes received files.
#[cfg(feature = "desktop")]
pub(crate) fn open_containing_folder(path: &Path) -> Result<()> {
    #[cfg(windows)]
    {
        use std::os::windows::ffi::OsStrExt;
        use windows::Win32::{
            System::Com::{COINIT_APARTMENTTHREADED, CoInitializeEx, CoUninitialize},
            UI::Shell::{ILCreateFromPathW, ILFree, SHOpenFolderAndSelectItems},
        };
        use windows::core::PCWSTR;

        if path.is_dir() {
            std::process::Command::new("explorer.exe").arg(path).spawn()?;
            return Ok(());
        }
        let wide: Vec<u16> = path.as_os_str().encode_wide().chain(Some(0)).collect();
        let selected = unsafe {
            let coinit = CoInitializeEx(None, COINIT_APARTMENTTHREADED).is_ok();
            let pidl = ILCreateFromPathW(PCWSTR(wide.as_ptr()));
            let ok = if !pidl.is_null() {
                let res = SHOpenFolderAndSelectItems(pidl, None, 0).is_ok();
                ILFree(Some(pidl));
                res
            } else {
                false
            };
            if coinit {
                CoUninitialize();
            }
            ok
        };
        if !selected {
            std::process::Command::new("explorer.exe")
                .arg(format!("/select,{}", path.display()))
                .spawn()?;
        }
        Ok(())
    }
    #[cfg(target_os = "macos")]
    {
        let mut cmd = std::process::Command::new("/usr/bin/open");
        if !path.is_dir() {
            cmd.arg("-R");
        }
        cmd.arg(path).spawn()?;
        Ok(())
    }
    #[cfg(target_os = "linux")]
    {
        let dir = if path.is_dir() { path } else { path.parent().unwrap_or(path) };
        std::process::Command::new("xdg-open").arg(dir).spawn()?;
        Ok(())
    }
}

#[cfg(linux_desktop)]
fn checked(n: libc::c_int) -> io::Result<libc::c_int> {
    if n < 0 { Err(io::Error::last_os_error()) } else { Ok(n) }
}

#[cfg(linux_desktop)]
fn open_at(fd: &File, name: &CStr, flags: i32) -> io::Result<File> {
    let raw = checked(unsafe {
        libc::openat(fd.as_raw_fd(), name.as_ptr(), flags | libc::O_CLOEXEC | libc::O_NOFOLLOW | libc::O_NONBLOCK, 0o600i32)
    })?;
    Ok(unsafe { File::from_raw_fd(raw) })
}

#[cfg(linux_desktop)]
pub(crate) fn clip_child(parent: &File, name: &str) -> Result<File> {
    rc_proto::files::validate_relative_path(name)?;
    anyhow::ensure!(!name.contains('/'), "expected single path component");
    Ok(open_at(parent, &CString::new(name)?, libc::O_PATH)?)
}

#[cfg(linux_desktop)]
pub(crate) fn clip_parent(path: &Path) -> Result<File> {
    anyhow::ensure!(path.is_absolute(), "directory must be absolute");
    let mut fd = File::open("/")?;
    for part in path.components() {
        if let std::path::Component::Normal(name) = part {
            fd = open_at(&fd, &CString::new(name.as_bytes())?, libc::O_DIRECTORY)?;
        }
    }
    Ok(fd)
}

#[cfg(linux_desktop)]
pub(crate) fn clip_fd_path(file: &File) -> PathBuf {
    PathBuf::from(format!("/proc/self/fd/{}", file.as_raw_fd()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_xdg_user_dirs_extracts_home_and_absolute_paths() {
        let home = Path::new("/home/alice");
        let sample = "# comment\nXDG_DESKTOP_DIR=\"$HOME/Desktop\"\nXDG_DOWNLOAD_DIR=\"$HOME/下载\"\n";
        assert_eq!(parse_xdg_download_dir(sample, home), Some(home.join("下载")));
        assert_eq!(
            parse_xdg_download_dir("XDG_DOWNLOAD_DIR=\"/mnt/data/dl\"\n", home),
            Some(PathBuf::from("/mnt/data/dl")),
        );
        assert_eq!(parse_xdg_download_dir("XDG_DOWNLOAD_DIR=\"relative\"\n", home), None);
    }

    #[test]
    fn default_dir_uses_configured_when_available_and_falls_back() -> Result<()> {
        let root = std::env::temp_dir().join(format!("rc-plat-{:032x}", crate::files::new_nonce()?));
        std::fs::create_dir_all(&root)?;
        let custom = root.join("custom");
        std::fs::create_dir_all(&custom)?;

        let chosen = default_dir(&root, Some(custom.to_str().unwrap()), false)?;
        #[cfg(unix)]
        assert_eq!(chosen, custom.canonicalize()?);
        #[cfg(not(unix))]
        assert_eq!(chosen, custom);

        let fallback = default_dir(&root, Some(root.join("missing").to_str().unwrap()), true)?;
        assert!(fallback.ends_with("RemoteControl"));
        assert!(fallback.is_dir());

        std::fs::remove_dir_all(&root)?;
        Ok(())
    }
}
