use std::path::Path;
use std::time::Duration;

use anyhow::{Result, ensure};
use tokio::sync::Mutex;

pub(crate) const PRIVACY_CUSTOM_ONLY: u8 = 3;

const BACKLIGHT_DIR: &str = "/sys/class/backlight";
const GNOME_POWER_SCHEMA: &str = "org.gnome.settings-daemon.plugins.power";
const GNOME_AMBIENT_KEY: &str = "ambient-enabled";

struct SavedBacklight {
    devices: Vec<(String, u32)>,
    restore_ambient: bool,
}

#[derive(Default)]
pub(crate) struct BacklightPrivacy {
    state: Mutex<Option<SavedBacklight>>,
}

fn read_u32(path: &Path) -> Option<u32> {
    std::fs::read_to_string(path).ok()?.trim().parse().ok()
}

fn discover_backlights_in(dir: &Path) -> Vec<(String, u32)> {
    let Ok(entries) = std::fs::read_dir(dir) else { return Vec::new() };
    let mut found = Vec::new();
    for entry in entries.flatten() {
        let Ok(name) = entry.file_name().into_string() else { continue };
        let path = entry.path();
        let Some(max) = read_u32(&path.join("max_brightness")) else { continue };
        if max == 0 { continue; }
        let Some(current) = read_u32(&path.join("brightness")) else { continue };
        found.push((name, current));
    }
    found.sort_by(|a, b| a.0.cmp(&b.0));
    found
}

pub(crate) fn available() -> bool {
    !discover_backlights_in(Path::new(BACKLIGHT_DIR)).is_empty()
}

async fn gsettings_ambient_enabled() -> Option<bool> {
    let out = tokio::time::timeout(
        Duration::from_secs(2),
        tokio::process::Command::new("gsettings")
            .args(["get", GNOME_POWER_SCHEMA, GNOME_AMBIENT_KEY])
            .output(),
    )
    .await
    .ok()?
    .ok()?;
    if !out.status.success() { return None; }
    match std::str::from_utf8(&out.stdout).ok()?.trim() {
        "true" => Some(true),
        "false" => Some(false),
        _ => None,
    }
}

async fn set_gsettings_ambient(enabled: bool) {
    let val = if enabled { "true" } else { "false" };
    match tokio::time::timeout(
        Duration::from_secs(2),
        tokio::process::Command::new("gsettings")
            .args(["set", GNOME_POWER_SCHEMA, GNOME_AMBIENT_KEY, val])
            .status(),
    )
    .await
    {
        Ok(Ok(s)) if s.success() => {}
        Ok(Ok(s)) => crate::log!("privacy: gsettings ambient-enabled={val} exited {s}"),
        Ok(Err(e)) => crate::log!("privacy: gsettings ambient-enabled={val} failed: {e}"),
        Err(_) => crate::log!("privacy: gsettings ambient-enabled={val} timed out"),
    }
}

impl BacklightPrivacy {
    pub(crate) async fn is_active(&self) -> bool {
        self.state.lock().await.is_some()
    }

    pub(crate) async fn enable(&self) -> Result<()> {
        let mut guard = self.state.lock().await;
        if guard.is_some() {
            return Ok(());
        }
        let devices = tokio::task::spawn_blocking(|| discover_backlights_in(Path::new(BACKLIGHT_DIR))).await?;
        ensure!(!devices.is_empty(), "no controllable backlight device found");

        let restore_ambient = crate::wayland::desktop_is("GNOME")
            && gsettings_ambient_enabled().await == Some(true);
        if restore_ambient {
            set_gsettings_ambient(false).await;
        }

        let mut applied = Vec::new();
        let mut first_err = None;
        for (name, orig) in devices {
            match crate::wayland::set_backlight(&name, 0).await {
                Ok(()) => applied.push((name, orig)),
                Err(e) => {
                    crate::log!("privacy: set_backlight({name}, 0) failed: {e:#}");
                    if first_err.is_none() {
                        first_err = Some(e);
                    }
                }
            }
        }
        if applied.is_empty() {
            if restore_ambient {
                set_gsettings_ambient(true).await;
            }
            return Err(first_err.unwrap_or_else(|| anyhow::anyhow!("failed to turn off backlight")));
        }

        crate::log!(
            "privacy: backlight off ({} device(s), ambient_paused={restore_ambient})",
            applied.len()
        );
        *guard = Some(SavedBacklight {
            devices: applied,
            restore_ambient,
        });
        Ok(())
    }

    pub(crate) async fn disable(&self) {
        let Some(saved) = self.state.lock().await.take() else { return };
        for (name, orig) in saved.devices {
            if let Err(e) = crate::wayland::set_backlight(&name, orig).await {
                crate::log!("privacy: restore backlight({name}, {orig}) failed: {e:#}");
            }
        }
        if saved.restore_ambient {
            set_gsettings_ambient(true).await;
        }
        crate::log!("privacy: backlight restored");
    }

    pub(crate) async fn reapply_if_active(&self) {
        let guard = self.state.lock().await;
        let Some(saved) = guard.as_ref() else { return };
        if saved.restore_ambient {
            set_gsettings_ambient(false).await;
        }
        for (name, _) in &saved.devices {
            if let Err(e) = crate::wayland::set_backlight(name, 0).await {
                crate::log!("privacy: reapply backlight({name}, 0) failed: {e:#}");
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn discover_backlights_filters_invalid_and_sorts() {
        let dir = std::env::temp_dir().join(format!("rc-backlight-test-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(dir.join("panel_b")).unwrap();
        std::fs::write(dir.join("panel_b/max_brightness"), "4095\n").unwrap();
        std::fs::write(dir.join("panel_b/brightness"), "1200\n").unwrap();

        std::fs::create_dir_all(dir.join("panel_a")).unwrap();
        std::fs::write(dir.join("panel_a/max_brightness"), "100\n").unwrap();
        std::fs::write(dir.join("panel_a/brightness"), "50\n").unwrap();

        std::fs::create_dir_all(dir.join("zero_max")).unwrap();
        std::fs::write(dir.join("zero_max/max_brightness"), "0\n").unwrap();
        std::fs::write(dir.join("zero_max/brightness"), "0\n").unwrap();

        std::fs::create_dir_all(dir.join("missing_cur")).unwrap();
        std::fs::write(dir.join("missing_cur/max_brightness"), "100\n").unwrap();

        let found = discover_backlights_in(&dir);
        assert_eq!(found, vec![("panel_a".into(), 50), ("panel_b".into(), 1200)]);

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn discover_backlights_missing_dir_is_empty() {
        let dir = std::env::temp_dir().join("rc-backlight-nonexistent-dir-999999");
        assert!(discover_backlights_in(&dir).is_empty());
    }
}
