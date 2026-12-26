//! Low-frequency commands from the local mobile UI. Session changes still go
//! through the token-scoped Engine methods; results arrive on the usual callbacks.

use crate::engine::Engine;
use serde::Deserialize;

#[derive(Deserialize)]
#[cfg_attr(test, derive(serde::Serialize))]
#[serde(tag = "op", rename_all = "snake_case", deny_unknown_fields)]
enum Command {
    // A struct variant, even with no fields, rejects extra keys.
    ListDevices {},
    ForgetDevice {
        id: String,
    },
    RenameDevice {
        id: String,
        alias: String,
    },
    RespondRemember {
        id: String,
        accept: bool,
    },
    FocusWindowForPreview {
        token: u64,
        hwnd: u64,
    },
    FinishLivePreviewFocus {
        token: u64,
    },
    SetRememberMonitorDpi {
        id: String,
        token: u64,
        enabled: bool,
    },
    SetAutoPrivacy {
        id: String,
        token: u64,
        on: bool,
    },
    RememberDevice {
        id: String,
    },
    CancelRemember {
        id: String,
    },
    RetryDevice {
        id: String,
    },
    SetDeviceName {
        name: String,
    },
    SetLanguage {
        lang: String,
    },
    SetPrimaryRelay {
        url: String,
    },
    RemoveOwnRelay {
        url: String,
    },
    SetLockOnDisconnect {
        id: String,
        token: u64,
        on: bool,
    },
}

/// `ok` acknowledges dispatch only, not a remote result. In particular,
/// `list_devices` publishes the list through the existing devices callback.
pub fn dispatch_json(engine: &Engine, req_json: &str) -> String {
    let command: Command = match serde_json::from_str(req_json) {
        Ok(command) => command,
        Err(e) => return serde_json::json!({"ok": false, "error": e.to_string()}).to_string(),
    };
    match command {
        Command::ListDevices {} => engine.refresh_devices(),
        Command::ForgetDevice { id } => engine.forget_device(&id),
        Command::RenameDevice { id, alias } => engine.rename_device(&id, &alias),
        Command::RespondRemember { id, accept } => {
            if accept {
                engine.agree_remember(&id);
            } else {
                engine.refuse_remember(&id);
            }
        }
        Command::FocusWindowForPreview { token, hwnd } => {
            engine.focus_window_for_preview(token, hwnd)
        }
        Command::FinishLivePreviewFocus { token } => engine.finish_live_preview_focus(token),
        Command::SetRememberMonitorDpi { id, token, enabled } => {
            engine.set_remember_monitor_dpi(&id, token, enabled)
        }
        Command::SetAutoPrivacy { id, token, on } => {
            engine.set_session_auto_privacy(&id, token, on)
        }
        Command::RememberDevice { id } => engine.remember_device(&id),
        Command::CancelRemember { id } => engine.cancel_remember(&id),
        Command::RetryDevice { id } => engine.retry_device(&id),
        Command::SetDeviceName { name } => engine.set_device_name(&name),
        Command::SetLanguage { lang } => engine.set_language(&lang),
        Command::SetPrimaryRelay { url } => engine.set_primary_relay(url.trim()),
        Command::RemoveOwnRelay { url } => engine.remove_own_relay(url.trim()),
        Command::SetLockOnDisconnect { id, token, on } => {
            engine.set_lock_on_disconnect(&id, token, on)
        }
    }
    r#"{"ok":true}"#.into()
}

#[cfg(test)]
mod tests {
    use super::Command;
    use serde_json::{Value, json};

    #[test]
    fn every_command_round_trips_and_rejects_extra_fields() {
        for mut request in [
            json!({"op":"list_devices"}),
            json!({"op":"forget_device","id":"a"}),
            json!({"op":"rename_device","id":"a","alias":"工作室 \"A\""}),
            json!({"op":"respond_remember","id":"a","accept":true}),
            json!({"op":"respond_remember","id":"a","accept":false}),
            json!({"op":"focus_window_for_preview","token":u64::MAX,"hwnd":u64::MAX}),
            json!({"op":"finish_live_preview_focus","token":7}),
            json!({"op":"set_remember_monitor_dpi","id":"a","token":7,"enabled":true}),
            json!({"op":"set_auto_privacy","id":"a","token":7,"on":false}),
            json!({"op":"remember_device","id":"a"}),
            json!({"op":"cancel_remember","id":"a"}),
            json!({"op":"retry_device","id":"a"}),
            json!({"op":"set_device_name","name":"客厅手机"}),
            json!({"op":"set_language","lang":"zh"}),
            json!({"op":"set_primary_relay","url":""}),
            json!({"op":"remove_own_relay","url":"https://relay.example:8443"}),
            json!({"op":"set_lock_on_disconnect","id":"a","token":u64::MAX,"on":false}),
        ] {
            let command: Command = serde_json::from_str(&request.to_string()).unwrap();
            assert_eq!(serde_json::to_value(command).unwrap(), request);
            for field in request.as_object().unwrap().keys() {
                let mut missing = request.clone();
                missing.as_object_mut().unwrap().remove(field);
                assert!(
                    serde_json::from_value::<Command>(missing).is_err(),
                    "{request} without {field}"
                );
            }
            request["extra"] = Value::Null;
            assert!(
                serde_json::from_str::<Command>(&request.to_string()).is_err(),
                "{request}"
            );
        }
    }

    #[test]
    fn rejects_unknown_commands_and_missing_or_mistyped_arguments() {
        for request in [
            r#"{"op":"close_window","hwnd":1}"#,
            r#"{"op":"respond_remember","id":"a"}"#,
            r#"{"op":"set_auto_privacy","id":"a","on":true}"#,
            r#"{"op":"focus_window_for_preview","token":-1,"hwnd":1}"#,
            r#"{"op":"respond_remember","id":"a","accept":"false"}"#,
            r#"{"op":"set_lock_on_disconnect","id":"a","token":"7","on":true}"#,
            r#"{"op":"set_primary_relay","url":null}"#,
            r#"{"op":"remove_own_relay","url":null}"#,
            r#"{"op":"list_devices","op":"forget_device","id":"a"}"#,
        ] {
            assert!(
                serde_json::from_str::<Command>(request).is_err(),
                "{request}"
            );
        }
    }
}
