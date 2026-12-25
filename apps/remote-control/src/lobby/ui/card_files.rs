use std::path::PathBuf;

use anyhow::Result;
#[cfg(not(windows))]
use anyhow::ensure;
use egui::Ui;
use crate::{
    files::api::{Phase, TransferJobSnapshot},
    i18n::{is_en, tr},
};

pub(super) struct TextSendModal {
    pub(super) id: iroh::EndpointId,
    pub(super) name: String,
    pub(super) body: String,
    pub(super) focus: bool,
}

impl TextSendModal {
    pub(super) fn new(id: iroh::EndpointId, name: String) -> Self {
        Self { id, name, body: String::new(), focus: true }
    }

    pub(super) fn error(&self) -> Option<&'static str> {
        use rc_proto::files::{MAX_TEXT, validate_text};
        if self.body.is_empty() || validate_text(&self.body).is_ok() {
            None
        } else if self.body.len() > MAX_TEXT {
            Some(tr("文字不能超过 64 KiB", "Text exceeds 64 KiB"))
        } else {
            Some(tr("文字含空字符", "Text contains NUL"))
        }
    }
}

// egui keeps undo data by widget id, even after the draft String is dropped.
pub(super) fn clear_text_input(ctx: &egui::Context) {
    ctx.data_mut(|d| d.remove::<egui::text_edit::TextEditState>(egui::Id::new("text_send_input")));
}

fn text_link(text: &str) -> Option<reqwest::Url> {
    let (scheme, rest) = text.split_once("://")?;
    if !(scheme.eq_ignore_ascii_case("http") || scheme.eq_ignore_ascii_case("https"))
        || rest.starts_with('/') || text.contains(['\\', '<', '>', '"'])
        || text.chars().any(|c| c.is_whitespace() || c.is_control())
    {
        return None;
    }
    let url = reqwest::Url::parse(text).ok()?;
    (url.has_host() && url.username().is_empty() && url.password().is_none()).then_some(url)
}

pub(super) fn text_card(ctx: &egui::Context, pending: &mut Option<(String, String)>) {
    let Some((from, text)) = pending.as_ref() else { return };
    let mut close = false;
    egui::Area::new(egui::Id::new("received_text"))
        .order(egui::Order::Foreground)
        .anchor(egui::Align2::RIGHT_BOTTOM, egui::vec2(-16.0, -16.0))
        .show(ctx, |ui| {
            egui::Frame::popup(ui.style()).inner_margin(14).show(ui, |ui| {
                ui.set_width(312.0f32.min(ctx.content_rect().width() - 60.0));
                let title = if is_en() { format!("Text from {from}") } else { format!("{from} 发来文字") };
                ui.add(egui::Label::new(egui::RichText::new(title).strong()).truncate());
                let mut job = egui::text::LayoutJob::simple(
                    text.chars().take(512).collect(), egui::FontId::proportional(14.0),
                    ui.visuals().text_color(), ui.available_width(),
                );
                job.wrap.max_rows = 3;
                job.wrap.break_anywhere = true;
                ui.add(egui::Label::new(ui.painter().layout_job(job)).selectable(false));
                ui.horizontal(|ui| {
                    close = ui.button(tr("关闭", "Dismiss")).clicked();
                    ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                        if ui.button(tr("复制", "Copy")).clicked() {
                            ctx.copy_text(text.clone());
                            close = true;
                        }
                        if let Some(url) = text_link(text)
                            && ui.button(tr("打开链接", "Open link")).clicked()
                        {
                            ctx.open_url(egui::OpenUrl::new_tab(url.as_str()));
                            close = true;
                        }
                    });
                });
            });
        });
    if close {
        *pending = None;
        ctx.request_repaint();
    }
}

pub(super) fn folder_message() -> &'static str {
    tr("仅在线电脑支持发送文件夹", "Folders can only be sent to online computers")
}

pub(super) fn drop_error(sources: &[PathBuf], online: bool, phone: bool) -> Option<&'static str> {
    if !online {
        Some(tr("设备离线，无法发送", "Device is offline"))
    } else if phone && sources.iter().any(|p| p.is_dir()) {
        Some(folder_message())
    } else {
        None
    }
}

pub(super) enum FileMenuAction {
    Cancel(String),
    Retry(String),
    OpenFolder(PathBuf),
}

pub(super) fn badge(jobs: &[&TransferJobSnapshot]) -> Option<String> {
    let active = jobs
        .iter()
        .copied()
        .filter_map(|job| {
            let priority = match job.phase {
                Phase::Transferring => 0,
                Phase::Reconnecting => 1,
                Phase::Preparing => 2,
                Phase::Failed => 3,
                Phase::Completed | Phase::Cancelled => return None,
            };
            Some((priority, job))
        })
        .min_by_key(|(priority, _)| *priority);
    let (_, job) = active?;
    let text = match job.phase {
        Phase::Transferring => job.progress_line(),
        Phase::Reconnecting => format!(
            "{} {}",
            tr("重连中…", "Reconnecting…"),
            job.progress_line()
        ),
        Phase::Preparing => tr("准备发送…", "Preparing…").to_owned(),
        Phase::Failed => tr("传输失败（点击重试）", "Transfer failed (click to retry)").to_owned(),
        Phase::Completed | Phase::Cancelled => return None,
    };
    Some(text)
}

pub(super) fn job_menu(button: &egui::Response, jobs: &[&TransferJobSnapshot]) -> Option<FileMenuAction> {
    let mut action = None;
    egui::Popup::menu(button).show(|ui| {
        ui.set_width(280.0);
        egui::ScrollArea::vertical().max_height(240.0).show(ui, |ui| {
            for job in jobs {
                ui.push_id(&job.job_id, |ui| {
                    ui.vertical(|ui| {
                        ui.horizontal(|ui| {
                            ui.add(egui::Label::new(egui::RichText::new(job.title.as_str()).strong()).truncate());
                            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                                match job.phase {
                                    Phase::Preparing | Phase::Transferring | Phase::Reconnecting => {
                                        if ui.button(tr("取消", "Cancel")).clicked() {
                                            action = Some(FileMenuAction::Cancel(job.job_id.clone()));
                                            ui.close();
                                        }
                                    }
                                    Phase::Failed | Phase::Cancelled if job.can_retry => {
                                        if ui.button(tr("重试", "Retry")).clicked() {
                                            action = Some(FileMenuAction::Retry(job.job_id.clone()));
                                            ui.close();
                                        }
                                    }
                                    Phase::Failed | Phase::Cancelled => {}
                                    Phase::Completed => {
                                        if let Some(target) = job.primary_saved_path.clone().or_else(|| job.saved_dir.clone())
                                            && ui.button(tr("打开所在文件夹", "Open folder")).clicked()
                                        {
                                            action = Some(FileMenuAction::OpenFolder(target));
                                            ui.close();
                                        }
                                    }
                                }
                            });
                        });
                        if job.bytes_total > 0 && matches!(job.phase, Phase::Transferring | Phase::Reconnecting) {
                            let frac = (job.bytes_done as f32 / job.bytes_total as f32).clamp(0.0, 1.0);
                            ui.add(egui::ProgressBar::new(frac).desired_height(6.0));
                        }
                        let detail = match job.phase {
                            Phase::Reconnecting => format!("{} · {}", tr("重连中…", "Reconnecting…"), job.progress_line()),
                            Phase::Failed => job.error_message.clone().unwrap_or_else(|| tr("传输失败", "Failed").into()),
                            Phase::Cancelled => tr("已取消", "Cancelled").into(),
                            Phase::Completed => tr("已完成", "Completed").into(),
                            _ => job.progress_line(),
                        };
                        ui.label(egui::RichText::new(detail).small().weak());
                    });
                    ui.separator();
                });
            }
        });
    });
    action
}

pub(crate) fn take_drop(ui: &Ui, rect: egui::Rect) -> Vec<PathBuf> {
    if ui.input(|i| i.raw.dropped_files.is_empty()) {
        return Vec::new();
    }
    // OLE may deliver paths without a CursorMoved event. Never use the previously hovered device.
    #[cfg(windows)]
    let pos = {
        let mut p = windows::Win32::Foundation::POINT::default();
        if unsafe { windows::Win32::UI::WindowsAndMessaging::GetCursorPos(&mut p) }.is_err() {
            return Vec::new();
        }
        ui.input(|i| i.viewport().inner_rect)
            .map(|r| egui::pos2(p.x as f32, p.y as f32) / ui.ctx().pixels_per_point() - r.min.to_vec2())
    };
    #[cfg(not(windows))]
    let pos = ui.ctx().pointer_latest_pos();
    if !pos.is_some_and(|p| rect.intersect(ui.clip_rect()).contains(p) && ui.ctx().layer_id_at(p) == Some(ui.layer_id())) {
        return Vec::new();
    }
    ui.ctx().input_mut(|i| std::mem::take(&mut i.raw.dropped_files)).into_iter().filter_map(|f| f.path).collect()
}

pub(super) type PickResult = std::sync::mpsc::Receiver<Result<Vec<PathBuf>>>;
#[cfg(feature = "desktop")]
pub(super) type SavePickResult = std::sync::mpsc::Receiver<Result<Option<PathBuf>>>;

pub(super) fn start_picker(ui: &Ui, folder: bool) -> PickResult {
    let (tx, rx) = std::sync::mpsc::channel();
    let ctx = ui.ctx().clone();
    #[cfg(windows)]
    let owner = unsafe { windows::Win32::UI::Input::KeyboardAndMouse::GetActiveWindow() }.0 as isize;
    std::thread::spawn(move || {
        #[cfg(windows)]
        let result = pick(folder, owner);
        #[cfg(not(windows))]
        let result = pick(folder);
        let _ = tx.send(result);
        ctx.request_repaint();
    });
    rx
}

/// Shows a native Save dialog and writes `content` atomically on the worker thread so the UI never blocks.
#[cfg(feature = "desktop")]
pub(super) fn start_save_text(ui: &Ui, default_name: &str, content: String) -> SavePickResult {
    let (tx, rx) = std::sync::mpsc::channel();
    let ctx = ui.ctx().clone();
    let default_name = default_name.to_owned();
    #[cfg(windows)]
    let owner = unsafe { windows::Win32::UI::Input::KeyboardAndMouse::GetActiveWindow() }.0 as isize;
    std::thread::spawn(move || {
        #[cfg(windows)]
        let picked = pick_save(&default_name, owner);
        #[cfg(not(windows))]
        let picked = pick_save(&default_name);
        let result = picked.and_then(|opt| match opt {
            Some(path) => crate::store::write_atomic(&path, content.as_bytes()).map(|()| Some(path)),
            None => Ok(None),
        });
        let _ = tx.send(result);
        ctx.request_repaint();
    });
    rx
}

#[cfg(windows)]
fn pick(folder: bool, owner: isize) -> Result<Vec<PathBuf>> {
    use std::{ffi::OsString, os::windows::ffi::OsStringExt};
    use windows::Win32::{
        Foundation::{ERROR_CANCELLED, HWND},
        System::Com::{CLSCTX_INPROC_SERVER, COINIT_APARTMENTTHREADED, CoCreateInstance, CoInitializeEx, CoTaskMemFree, CoUninitialize},
        UI::{
            Shell::{FOS_ALLOWMULTISELECT, FOS_FORCEFILESYSTEM, FOS_NOCHANGEDIR, FOS_PICKFOLDERS, FileOpenDialog, IFileOpenDialog, SIGDN_FILESYSPATH},
        },
    };

    unsafe {
        CoInitializeEx(None, COINIT_APARTMENTTHREADED).ok()?;
        let result = (|| -> Result<_> {
            let picker: IFileOpenDialog = CoCreateInstance(&FileOpenDialog, None, CLSCTX_INPROC_SERVER)?;
            let flags = if folder { FOS_PICKFOLDERS } else { FOS_ALLOWMULTISELECT };
            picker.SetOptions(picker.GetOptions()? | FOS_FORCEFILESYSTEM | FOS_NOCHANGEDIR | flags)?;
            if let Err(e) = picker.Show((owner != 0).then_some(HWND(owner as *mut _))) {
                if e.code() == ERROR_CANCELLED.to_hresult() {
                    return Ok(Vec::new());
                }
                return Err(e.into());
            }
            let items = picker.GetResults()?;
            let mut paths = Vec::new();
            for i in 0..items.GetCount()? {
                let p = items.GetItemAt(i)?.GetDisplayName(SIGDN_FILESYSPATH)?;
                paths.push(PathBuf::from(OsString::from_wide(p.as_wide())));
                CoTaskMemFree(Some(p.0.cast()));
            }
            Ok(paths)
        })();
        CoUninitialize();
        result
    }
}

#[cfg(target_os = "macos")]
pub(crate) fn pick(folder: bool) -> Result<Vec<PathBuf>> {
    let script = r#"
        function run(args) {
            const app = Application.currentApplication();
            app.includeStandardAdditions = true;
            try {
                const files = args[0] === 'folder' ? [app.chooseFolder()] : app.chooseFile({multipleSelectionsAllowed: true});
                return JSON.stringify(files.map(f => f.toString()));
            } catch(e) { if (e.errorNumber === -128) return "[]"; throw e; }
        }
    "#;
    let output = std::process::Command::new("/usr/bin/osascript")
        .args(["-l", "JavaScript", "-e", script, if folder { "folder" } else { "files" }]).output()?;
    ensure!(output.status.success(), "{}", String::from_utf8_lossy(&output.stderr));
    Ok(serde_json::from_slice(&output.stdout)?)
}

#[cfg(target_os = "linux")]
pub(crate) fn pick(folder: bool) -> Result<Vec<PathBuf>> {
    let mut picker = std::process::Command::new("zenity");
    picker.arg("--file-selection");
    if folder {
        picker.arg("--directory");
    } else {
        // A file name can contain newlines but not a slash.
        picker.args(["--multiple", "--separator=//"]);
    }
    let output = picker.output()?;
    if output.status.code() == Some(1) {
        return Ok(Vec::new());
    }
    ensure!(output.status.success(), "{}", String::from_utf8_lossy(&output.stderr));
    let text = std::str::from_utf8(&output.stdout)?;
    let paths = text.strip_suffix('\n').unwrap_or(text);
    Ok(paths.split("//").filter(|s| !s.is_empty()).map(PathBuf::from).collect())
}

#[cfg(windows)]
fn pick_save(default_name: &str, owner: isize) -> Result<Option<PathBuf>> {
    use std::{ffi::OsString, os::windows::ffi::OsStringExt};
    use windows::{
        core::{HSTRING, w},
        Win32::{
            Foundation::{ERROR_CANCELLED, HWND},
            System::Com::{CLSCTX_INPROC_SERVER, COINIT_APARTMENTTHREADED, CoCreateInstance, CoInitializeEx, CoTaskMemFree, CoUninitialize},
            UI::Shell::{
                Common::COMDLG_FILTERSPEC, FOS_FORCEFILESYSTEM, FOS_NOCHANGEDIR, FOS_OVERWRITEPROMPT,
                FileSaveDialog, IFileSaveDialog, SIGDN_FILESYSPATH,
            },
        },
    };

    unsafe {
        CoInitializeEx(None, COINIT_APARTMENTTHREADED).ok()?;
        let result = (|| -> Result<_> {
            let dlg: IFileSaveDialog = CoCreateInstance(&FileSaveDialog, None, CLSCTX_INPROC_SERVER)?;
            dlg.SetOptions(dlg.GetOptions()? | FOS_FORCEFILESYSTEM | FOS_NOCHANGEDIR | FOS_OVERWRITEPROMPT)?;
            let filters = [
                COMDLG_FILTERSPEC { pszName: w!("Markdown (*.md)"), pszSpec: w!("*.md") },
                COMDLG_FILTERSPEC { pszName: w!("All files (*.*)"), pszSpec: w!("*.*") },
            ];
            let _ = dlg.SetFileTypes(&filters);
            let _ = dlg.SetDefaultExtension(w!("md"));
            dlg.SetFileName(&HSTRING::from(default_name))?;
            if let Err(e) = dlg.Show((owner != 0).then_some(HWND(owner as *mut _))) {
                if e.code() == ERROR_CANCELLED.to_hresult() {
                    return Ok(None);
                }
                return Err(e.into());
            }
            let p = dlg.GetResult()?.GetDisplayName(SIGDN_FILESYSPATH)?;
            let path = PathBuf::from(OsString::from_wide(p.as_wide()));
            CoTaskMemFree(Some(p.0.cast()));
            Ok(Some(path))
        })();
        CoUninitialize();
        result
    }
}

#[cfg(target_os = "macos")]
fn pick_save(default_name: &str) -> Result<Option<PathBuf>> {
    let script = r#"
        function run(args) {
            const app = Application.currentApplication();
            app.includeStandardAdditions = true;
            try {
                return JSON.stringify(app.chooseFileName({defaultName: args[0]}).toString());
            } catch(e) { if (e.errorNumber === -128) return "null"; throw e; }
        }
    "#;
    let output = std::process::Command::new("/usr/bin/osascript")
        .args(["-l", "JavaScript", "-e", script, default_name]).output()?;
    ensure!(output.status.success(), "{}", String::from_utf8_lossy(&output.stderr));
    Ok(serde_json::from_slice(&output.stdout)?)
}

#[cfg(target_os = "linux")]
fn pick_save(default_name: &str) -> Result<Option<PathBuf>> {
    let output = std::process::Command::new("zenity")
        .args(["--file-selection", "--save", "--confirm-overwrite", "--filename", default_name])
        .output()?;
    if output.status.code() == Some(1) {
        return Ok(None);
    }
    ensure!(output.status.success(), "{}", String::from_utf8_lossy(&output.stderr));
    let text = std::str::from_utf8(&output.stdout)?;
    let path = text.trim_end_matches('\n');
    Ok((!path.is_empty()).then(|| PathBuf::from(path)))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn open_link_requires_a_single_http_url() {
        for link in ["https://example.org/a:1?q=中文#top", "HTTP://[::1]:8080/"] {
            assert!(text_link(link).is_some(), "{link}");
        }
        for text in [
            "https://", "https:///foo", "https://a:65536", "see https://example.org",
            "https://a\n", "https://a https://b", "https://a\tb", "https://a\\b",
            "https://good.example@evil.example", "file:///C:/a", "javascript:alert(1)",
        ] {
            assert!(text_link(text).is_none(), "{text:?}");
        }
    }

    #[test]
    fn drop_requires_online_and_computer_for_folders() {
        let mixed = [PathBuf::from("Cargo.toml"), PathBuf::from(".")];
        assert!(drop_error(&mixed, false, false).is_some());
        assert_eq!(drop_error(&mixed, true, true), Some(folder_message()));
        assert_eq!(drop_error(&mixed, true, false), None);
        assert_eq!(drop_error(&mixed[..1], true, true), None);
    }

    #[test]
    fn reconnecting_badge_uses_progress_line() {
        use crate::files::api::Direction;
        let job = TransferJobSnapshot {
            job_id: "j1".into(),
            peer_id: "peer".into(),
            direction: Direction::Send,
            phase: Phase::Reconnecting,
            title: "demo.bin".into(),
            files_done: 0,
            files_total: 1,
            bytes_done: 512,
            bytes_total: 1024,
            speed_bps: 0.0,
            eta_secs: None,
            primary_saved_path: None,
            saved_dir: None,
            error_message: None,
            can_retry: false,
            can_cancel: true,
            updated_at_ms: 0,
        };
        let label = badge(&[&job]).unwrap();
        assert!(label.contains("50%"));
    }
}
