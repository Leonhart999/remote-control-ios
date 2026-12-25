//! Minimal native receive-completion notification: shows filename, save folder,
//! and an "打开所在文件夹" action. Never executes received files.

use std::path::PathBuf;

use crate::files::api::TransferJobSnapshot;

pub(crate) fn notify_received(from: &str, snap: &TransferJobSnapshot) {
    let Some(target) = snap.primary_saved_path.clone().or_else(|| snap.saved_dir.clone()) else {
        return;
    };
    let save_dir = snap
        .saved_dir
        .as_deref()
        .or_else(|| target.parent())
        .map(|p| p.display().to_string())
        .unwrap_or_default();
    notify_received_parts(from, &snap.title, &save_dir, snap.files_total, target);
}

pub(crate) fn notify_received_parts(from: &str, label: &str, save_dir: &str, count: u32, target: PathBuf) {
    let title = format_title(from);
    let body = format_body(label, count, save_dir);
    let action_label = crate::i18n::tr("打开所在文件夹", "Open folder");
    show_platform(&title, &body, action_label, target);
}

fn format_title(from: &str) -> String {
    let base = crate::i18n::tr("已接收文件", "Files received");
    let from = from.trim();
    if from.is_empty() {
        base.to_string()
    } else {
        format!("{base} · {from}")
    }
}

fn format_body(label: &str, file_count: u32, save_dir: &str) -> String {
    let name = if file_count > 1 && !label.contains(&file_count.to_string()) {
        format!("{label} ({file_count})")
    } else {
        label.to_string()
    };
    if save_dir.is_empty() {
        name
    } else {
        format!("{name}\n{save_dir}")
    }
}

#[cfg(any(target_os = "linux", test))]
fn escape_xml(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for ch in input.chars() {
        match ch {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&apos;"),
            _ => out.push(ch),
        }
    }
    out
}

#[cfg(windows)]
fn show_platform(title: &str, body: &str, action_label: &str, target: PathBuf) {
    let full_body = format!("{body}\n{action_label}");
    super::tray::notify_files(title.to_string(), full_body, target);
}

#[cfg(target_os = "linux")]
fn show_platform(title: &str, body: &str, action_label: &str, target: PathBuf) {
    let title = title.to_string();
    let escaped_body = escape_xml(body);
    let action = format!("open={action_label}");
    std::thread::Builder::new()
        .name("file-notify".into())
        .spawn(move || {
            let with_action = std::process::Command::new("notify-send")
                .args([
                    "--app-name=Remote Control",
                    "--action",
                    &action,
                    &title,
                    &escaped_body,
                ])
                .output();
            match with_action {
                Ok(out) if out.status.success() => {
                    if String::from_utf8_lossy(&out.stdout).trim() == "open" {
                        let _ = crate::files::open_containing_folder(&target);
                    }
                }
                _ => {
                    let _ = std::process::Command::new("notify-send")
                        .args(["--app-name=Remote Control", &title, &escaped_body])
                        .status();
                }
            }
        })
        .ok();
}

#[cfg(target_os = "macos")]
fn show_platform(title: &str, body: &str, _action_label: &str, target: PathBuf) {
    let title = title.to_string();
    let body = body.to_string();
    let _ = target;
    std::thread::Builder::new()
        .name("file-notify".into())
        .spawn(move || {
            let _ = std::process::Command::new("/usr/bin/osascript")
                .args([
                    "-e",
                    "on run argv",
                    "-e",
                    "display notification (item 2 of argv) with title (item 1 of argv)",
                    "-e",
                    "end run",
                    "--",
                    &title,
                    &body,
                ])
                .status();
        })
        .ok();
}

#[cfg(not(any(windows, target_os = "linux", target_os = "macos")))]
fn show_platform(_title: &str, _body: &str, _action_label: &str, _target: PathBuf) {}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn xml_escaping_handles_markup_characters() {
        assert_eq!(
            escape_xml("a & <b> \"c\" 'd'"),
            "a &amp; &lt;b&gt; &quot;c&quot; &apos;d&apos;"
        );
    }

    #[test]
    fn format_body_includes_save_dir() {
        let body = format_body("report.pdf", 1, "/tmp/Downloads/RemoteControl");
        assert!(body.contains("report.pdf"));
        assert!(body.contains("/tmp/Downloads/RemoteControl"));
    }
}
