//! Low-frequency presentation only. No route here reads a vault, authorizes a session or sends input.
use super::*;
use rc_mobile::state::{
    app_state::{AppState, Phase, SessionEvent},
    control_center::{Edit, Page},
    file_view::{Entry, FileView, TextRow},
    hub_state::{Display, Focus},
    security_policy::{LockState, PrivacyMode, PrivacyReport},
    shell_state::{Layer, Visibility},
    unlock_policy::{self, CredentialKind, SavedCredentialInfo, UnlockView},
};
use serde::Serialize;
use serde_json::Value;
use std::{collections::BTreeMap, num::NonZeroU64};

#[derive(Serialize, Deserialize)]
#[serde(remote = "Page", rename_all = "snake_case")]
enum PageWire { Root, Display, Quality, Audio, Files, Gamepad, KeyboardMouse, KeyboardMouseProfiles, Security, KeyboardShortcuts, TouchFeedback, Input, Guide }
#[derive(Serialize, Deserialize)]
#[serde(transparent)]
struct PageName(#[serde(with = "PageWire")] Page);

#[derive(Clone, Copy, Ord, PartialOrd, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
enum Control { Volume, HostVolume }
#[derive(Deserialize)]
#[serde(rename_all = "snake_case")]
enum EditAction { Begin, Preview, Finish, Dispose }

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct TextKey { id: String, updated_at_ms: u64 }
#[derive(Deserialize)]
#[serde(rename_all = "snake_case")]
enum Kind { Pin, Password }
#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct VaultRow { kind: Kind, automatic: bool }
#[derive(Deserialize)]
#[serde(tag = "action", rename_all = "snake_case", deny_unknown_fields)]
enum Action {
    Hub {}, Fullscreen { hwnd: String }, Focus { hwnd: String }, ResolveDisplay { id: String },
    OpenPage { page: PageName }, Back {}, Edit { control: Control, stage: EditAction, value: Option<i32> },
    UnlockView { saved: Option<VaultRow> },
}
#[derive(Deserialize)]
#[serde(tag = "op", rename_all = "snake_case", deny_unknown_fields)]
enum Command {
    UiSnapshot {}, UiSession { token: u64, event: Action },
    UiFileTexts { texts: Vec<TextKey> }, UiHideJob { id: String },
}

#[derive(Default)]
pub(super) struct Ui {
    files: FileView,
    texts: Vec<TextRow>,
    scope: Option<(u64, Page)>,
    edits: BTreeMap<Control, Edit<Option<i32>>>,
}

impl Ui {
    fn rows(&self) -> Value {
        Value::Array(self.files.rows(&self.texts).into_iter().map(|r| match r {
            Entry::Job(j) => json!(["job",j.id]), Entry::Text(t) => json!(["text",t.id]),
        }).collect())
    }
    pub(super) fn transfers(&mut self, data: &str) -> Value {
        self.files.replace_jobs(rpc::file_view_rows(data));
        json!({"op":"transfers","data":data,"rows":self.rows()})
    }
    fn session_command(&mut self, app: &mut AppState, token: u64, cmd: Action) -> Result<Value, &'static str> {
        let s = app.session().filter(|s| s.token.get() == token).ok_or("stale token")?;
        let scope = s.page.map(|p| (token,p));
        if scope != self.scope { self.edits.clear(); self.scope = scope; }
        let e = match cmd {
            Action::ResolveDisplay { id } => return Ok(json!({"ok":true,"index":s.hub.resolve_display(&id).map(|d| d.index)})),
            Action::UnlockView { saved } => {
                let saved = saved.map(|v| SavedCredentialInfo { kind: match v.kind { Kind::Pin => CredentialKind::Pin, Kind::Password => CredentialKind::Password }, automatic:v.automatic });
                let view = unlock_policy::project(s.security.lock, saved);
                return Ok(json!({"ok":true,"unlock":unlock(view),"saved":match view {
                    UnlockView::Locked { saved: Some(v) } => Some(json!({"kind":match v.kind { CredentialKind::Pin=>"pin", CredentialKind::Password=>"password" },"automatic":v.automatic})), _=>None
                }}));
            }
            Action::Edit { control, stage, value } => {
                if scope.is_none() { return Err("no active control page"); }
                if matches!(stage, EditAction::Begin | EditAction::Preview) &&
                    (s.phase != Phase::Connected || app.visibility() != Visibility::Foreground) { return Err("inactive session"); }
                let edit = self.edits.entry(control).or_default();
                return Ok(match stage {
                    EditAction::Begin => {
                        if edit.displayed(&None).is_some() { return Err("edit in progress"); }
                        *edit = Edit::default();
                        json!({"ok":true})
                    }
                    EditAction::Preview => {
                        let v = value.filter(|n| (0..=100).contains(n)).ok_or("volume must be 0..100")?;
                        edit.preview(Some(v));
                        json!({"ok":true,"preview":edit.displayed(&None)})
                    }
                    EditAction::Finish => json!({"ok":true,"commit":edit.finish()}),
                    EditAction::Dispose => json!({"ok":true,"commit":edit.close()}),
                });
            }
            Action::Hub {} => SessionEvent::Hub,
            Action::Fullscreen { hwnd } => SessionEvent::Fullscreen(Focus::from_hwnd(hwnd.parse().map_err(|_| "invalid hwnd")?)),
            Action::Focus { hwnd } => SessionEvent::Focus(Focus::from_hwnd(hwnd.parse().map_err(|_| "invalid hwnd")?)),
            Action::OpenPage { page } => SessionEvent::ControlCenter(Some(page.0)),
            Action::Back {} => SessionEvent::ControlCenter(s.page.ok_or("no control page")?.back()),
        };
        if !app.apply(token,e) { return Err("transition rejected"); }
        let now = app.session().and_then(|s| s.page).map(|p|(token,p));
        let mut commits = BTreeMap::new();
        if now != scope {
            for (k,mut e) in std::mem::take(&mut self.edits) { if let Some(v)=e.close().flatten() { commits.insert(k,v); } }
            self.scope = now;
        }
        Ok(json!({"ok":true,"commits":commits,"view":view(app)}))
    }
}

fn unlock(v: UnlockView) -> &'static str {
    match v { UnlockView::Unknown=>"unknown", UnlockView::Unlocked=>"unlocked", UnlockView::LockedUnavailable=>"locked_unavailable", UnlockView::Locked { .. }=>"locked" }
}
pub(super) fn view(app: &AppState) -> Value {
    let session = app.session().map(|s| json!({
        "token":s.token, "peer_id":s.peer_id, "phase":match s.phase {
            Phase::Connecting=>"connecting", Phase::Connected=>"connected", Phase::WaitingConsent=>"waiting_consent",
            Phase::Paused=>"paused", Phase::Disconnected=>"disconnected", Phase::Error=>"error"
        },
        "display":s.hub.current_display().map(|d|json!({"index":d.index,"id":d.id,"name":d.name})),
        "hwnd":match s.hub.focus() { Focus::Desktop=>"0".into(), Focus::Window(id)=>id.to_string() },
        "page":s.page.map(PageName), "unlock":unlock(unlock_policy::project(s.security.lock,None)),
        "privacy":s.security.privacy.map(|p|json!({"mode":match p.mode { PrivacyMode::Off=>"off", PrivacyMode::Overlay=>"overlay", PrivacyMode::Physical=>"physical" }, "allowed":p.allowed})),
    }));
    json!({"layer":match app.layer(){ Layer::Devices=>"devices", Layer::Hub=>"hub", Layer::Fullscreen=>"fullscreen" },
        "visibility":if app.visibility()==Visibility::Foreground {"foreground"}else{"background"}, "session":session})
}
pub(super) fn dispatch(raw: &str) -> Option<Value> {
    let cmd = serde_json::from_str(raw).ok()?;
    Some(with_runtime(|rt| run(&rt,cmd)).unwrap_or_else(|| json!({"ok":false,"error":"not initialized"})))
}

fn run(rt: &RuntimeState, cmd: Command) -> Value {
    let (reply,patch,domain) = {
        let mut app = rt.engine.app_state();
        let mut ui = rt.callback.ui.lock().unwrap();
        match cmd {
            Command::UiSnapshot {} => return json!({"ok":true,"view":view(&app),"rows":ui.rows()}),
            Command::UiSession { token,event } => match ui.session_command(&mut app,token,event) {
                Ok(reply) => { let patch=reply.get("view").map(|v|json!({"op":"ui","view":v})); (reply,patch,RC_DOMAIN_UI) }
                Err(msg) => return json!({"ok":false,"error":msg}),
            },
            cmd => {
                match cmd {
                    Command::UiHideJob { id } => if !ui.files.hide_finished(&id) {return json!({"ok":false,"error":"not dismissible"});},
                    Command::UiFileTexts { texts } => ui.texts=texts.into_iter().map(|t|TextRow{id:t.id,updated_at_ms:t.updated_at_ms}).collect(),
                    _=>unreachable!(),
                }
                let rows=ui.rows();
                (json!({"ok":true,"rows":rows}),Some(json!({"op":"file_view","rows":rows})),RC_DOMAIN_FILES)
            }
        }
    };
    if let Some(p)=patch {rt.callback.emit_patch(domain,&p.to_string());}
    reply
}

impl FfiCallback {
    pub(super) fn emit_view(&self, eng:&Engine) {
        let patch=json!({"op":"ui","view":view(&eng.app_state())});
        self.emit_patch(RC_DOMAIN_UI,&patch.to_string());
    }
    pub(super) fn initial(&self, eng:&Engine) {
        self.emit_view(eng);
        let (mut p,_) = rpc::PrefsCommand::GetMobilePrefs{}.run(eng).expect("prefs read");
        p.as_object_mut().unwrap().remove("ok");
        p["op"]=json!("mobile_prefs");
        self.emit_patch(RC_DOMAIN_UI,&p.to_string());
    }
    fn apply_report(&self, token:u64, e:SessionEvent) -> Option<Value> {
        with_runtime(|rt| {
            if !std::ptr::eq(self,rt.callback.as_ref()) {return None;}
            let mut app=rt.engine.app_state();
            let reset_edits = matches!(e, SessionEvent::Phase(Phase::Connecting | Phase::Disconnected | Phase::Error));
            if !app.apply(token,e) { return None; }
            if reset_edits { self.ui.lock().unwrap().edits.clear(); }
            Some(view(&app))
        }).flatten()
    }
    pub(super) fn phase(&self, token:u64, phase:&str) -> Option<Value> {
        let p=match phase {
            "connecting"=>Phase::Connecting,"connected"=>Phase::Connected,"paused"=>Phase::Paused,
            "waiting_consent"=>Phase::WaitingConsent,"disconnected"=>Phase::Disconnected,"error"=>Phase::Error,
            _=>return None,
        };
        self.apply_report(token,SessionEvent::Phase(p))
    }
    pub(super) fn monitors(&self, token:u64, raw:&str, current:i32) -> Option<Value> {
        #[derive(Deserialize)] struct Row { index:usize,id:String,name:String }
        let list=serde_json::from_str::<Vec<Row>>(raw).ok()?.into_iter()
            .filter_map(|r|Some(Display{index:r.index.try_into().ok()?,id:r.id,name:r.name})).collect();
        self.apply_report(token,SessionEvent::Displays(list,current.try_into().ok()))
    }
    pub(super) fn windows(&self,token:u64,raw:&str)->Option<Value>{
        #[derive(Deserialize)] struct Row { hwnd:u64 }
        let ids=serde_json::from_str::<Vec<Row>>(raw).ok()?.into_iter().filter_map(|r|NonZeroU64::new(r.hwnd)).collect();
        self.apply_report(token,SessionEvent::Windows(ids))
    }
    pub(super) fn lock_report(&self,t:u64,locked:bool,can_unlock:bool)->Option<Value>{
        self.apply_report(t,SessionEvent::Lock(LockState::reported(locked,can_unlock)))
    }
    pub(super) fn privacy_report(&self,t:u64,on:bool,allowed:bool,physical:bool)->Option<Value>{
        self.apply_report(t,SessionEvent::Privacy(PrivacyReport::reported(on,allowed,physical)))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn malformed_remote_monitor_and_window_reports_are_ignored() {
        let callback = FfiCallback::new(RcCallbacksV2::default());
        assert!(callback.monitors(1, "{", 0).is_none());
        assert!(callback.windows(1, "[",).is_none());
    }
}

