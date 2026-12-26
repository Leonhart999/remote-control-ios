use rc_mobile::input::virtual_kbm as vk;
use serde::Deserialize;
use serde_json::{Value, json};

#[derive(Deserialize)]
#[serde(tag = "op", rename_all = "snake_case", deny_unknown_fields)]
pub(super) enum Command {
    VkbmEdit {
        #[serde(default)]
        token: u64,
        // The current HarmonyOS caller edits a single layout and omits orientation.
        #[serde(default)]
        portrait: bool,
        action: EditorAction,
    },
    VkbmPreview {
        #[serde(default)]
        token: u64,
        action: PreviewAction,
    },
}

#[derive(Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case", deny_unknown_fields)]
pub(super) enum EditorAction {
    Open {
        controls: Vec<vk::Control>,
    },
    Close,
    Snapshot,
    Export,
    Restore { history: Vec<vk::EditorStep>, index: usize },
    SnapPreview {
        id: String,
        position: vk::Point,
        size_dp: vk::Point,
    },
    Select {
        id: Option<String>,
    },
    Add {
        control: vk::Kind,
    },
    Clone,
    Delete,
    Undo,
    Redo,
    Update { control: vk::Control },
    Cycle {
        id: String,
    },
    Resize {
        id: String,
        scale: f32,
        size_dp: vk::Point,
    },
    Move {
        id: String,
        position: vk::Point,
        size_dp: vk::Point,
    },
}

/// Token zero is an offline workspace. A positive token owns a UI draft even
/// before a wire session exists or after it drops; it cannot edit another peer.
#[derive(Default)]
pub(super) struct Drafts {
    offline: Editors,
    session: (u64, Editors),
}

impl Drafts {
    pub fn command(&mut self, owner: Option<u64>, cmd: Command) -> Value {
        let token = match cmd {
            Command::VkbmEdit { token, .. } | Command::VkbmPreview { token, .. } => token,
        };
        if token == 0 { return self.offline.command(cmd); }
        if owner != Some(token) { return json!({"ok":false,"error":"stale token"}); }
        if self.session.0 != token { self.session = (token, Editors::default()); }
        self.session.1.command(cmd)
    }
}

/// Local UI state only; neither command path gets a wire sink or a dispatch callback.
#[derive(Default)]
pub(super) struct Editors {
    layouts: [Option<vk::Editor>; 2],
    preview: Option<Preview>,
}

impl Editors {
    pub fn command(&mut self, cmd: Command) -> Value {
        let (portrait, action) = match cmd {
            Command::VkbmEdit { portrait, action, .. } => (portrait, action),
            Command::VkbmPreview { action, .. } => return Preview::command(&mut self.preview, action),
        };
        use EditorAction::*;
        let editor = &mut self.layouts[usize::from(portrait)];
        let mut guides = Value::Null;
        match action {
            Open { controls } if controls.len() <= vk::MAX_CONTROLS => {
                *editor = Some(vk::Editor::new(controls))
            }
            Open { .. } => return json!({"ok":false,"error":"too many controls",
                "can_undo":editor.as_ref().is_some_and(vk::Editor::can_undo),
                "can_redo":editor.as_ref().is_some_and(vk::Editor::can_redo)}),
            Restore { history, index } => {
                let Some(restored) = vk::Editor::restore(history, index) else {
                    return json!({"ok":false,"error":"invalid editor history"});
                };
                *editor = Some(restored);
            }
            Close => {
                *editor = None;
                return json!({"ok":true,"can_undo":false,"can_redo":false,"guides":guides});
            }
            action => {
                let Some(e) = editor.as_mut() else {
                    return json!({"ok":false,"error":"editor not open","can_undo":false,"can_redo":false});
                };
                let preview = matches!(action, SnapPreview { .. });
                match action {
                    Snapshot => {}
                    Export => return json!({"ok":true,"timeline":e}),
                    Select { id } => e.select(id.as_deref()),
                    Add { control } => {
                        e.add(control);
                    }
                    Clone => {
                        e.clone_selected();
                    }
                    Delete => {
                        e.delete_selected();
                    }
                    Undo => {
                        e.undo();
                    }
                    Redo => {
                        e.redo();
                    }
                    Update { control } => {
                        let id = control.id.clone();
                        if !e.controls().iter().any(|c| c.id == id && c.kind == control.kind) {
                            return json!({"ok":false,"error":"unknown control or changed kind","can_undo":e.can_undo(),"can_redo":e.can_redo()});
                        }
                        e.edit(&id, |c| *c = control);
                    }
                    Cycle { id } => {
                        e.cycle_mode(&id);
                    }
                    Resize { id, scale, size_dp } => {
                        e.resize(&id, scale, size_dp);
                    }
                    Move { id, position, size_dp } | SnapPreview { id, position, size_dp } => {
                        if let Some(snap) = e.snap(&id, position, size_dp) {
                            guides = json!({"x":snap.guide_x,"y":snap.guide_y});
                            if preview {
                                return json!({"ok":true,"position":snap.position,"guides":guides,
                                    "can_undo":e.can_undo(),"can_redo":e.can_redo()});
                            }
                            e.edit(&id, |c| c.position = snap.position);
                        } else if preview {
                            return json!({"ok":false,"error":"unknown control","can_undo":e.can_undo(),"can_redo":e.can_redo()});
                        }
                    }
                    Open { .. } | Restore { .. } | Close => unreachable!(),
                }
            }
        }
        let e = editor.as_ref().unwrap();
        json!({"ok":true,"controls":e.controls(),"selection":e.selection(),
                      "can_undo":e.can_undo(),"can_redo":e.can_redo(),"guides":guides})
    }
}

#[derive(Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case", deny_unknown_fields)]
pub(super) enum PreviewAction {
    Open { profile: vk::Profile, viewport: PreviewViewport, jitter_seed: Option<u64> },
    Close,
    Snapshot,
    Touch { contacts: Vec<PreviewContact>, now_ms: i64 },
    Tick { now_ms: i64 },
    CursorToggle { now_ms: i64 },
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct PreviewViewport {
    width_px: f32,
    height_px: f32,
    density: f32,
    portrait: bool,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(super) struct PreviewContact {
    id: i64,
    phase: Phase,
    x_px: f32,
    y_px: f32,
}

#[derive(Deserialize, PartialEq)]
#[serde(rename_all = "snake_case")]
enum Phase { Down, Move, Up, Cancel }

struct Preview {
    keys: vk::Engine,
    clock: i64,
    cue: u8,
}

impl Preview {
    fn command(slot: &mut Option<Self>, action: PreviewAction) -> Value {
        use PreviewAction::*;
        let now = match action {
            Open { profile, viewport, jitter_seed } => {
                let PreviewViewport { width_px, height_px, density, portrait } = viewport;
                if ![width_px, height_px, density].into_iter().all(|x| x.is_finite() && x > 0.)
                    || profile.landscape.len() > vk::MAX_CONTROLS || profile.portrait.len() > vk::MAX_CONTROLS {
                    return json!({"ok":false,"error":"invalid preview configuration"});
                }
                let view = vk::Viewport { size: vk::Point(width_px, height_px), density, portrait };
                let keys = vk::Engine::new(profile, view, true, super::vkbm::turbo_jitter(jitter_seed));
                *slot = Some(Self { keys, clock: 0, cue: 0 });
                return json!({"ok":true});
            }
            Close => { *slot = None; return json!({"ok":true}); }
            Tick { now_ms } | Touch { now_ms, .. } | CursorToggle { now_ms } => Some(now_ms),
            Snapshot => None,
        };
        let Some(p) = slot else { return json!({"ok":false,"error":"preview not open"}); };
        let Some(now) = now else {
            return json!({"ok":true,"snapshot":super::vkbm::snapshot(Some(p.keys.snapshot()))});
        };
        if now < p.clock { return json!({"ok":false,"error":"invalid preview time"}); }
        let t = now as u64;
        let tick = matches!(action, Tick { .. });
        match action {
            Touch { contacts, .. } => {
                if contacts.len() > rc_proto::proto::MAX_TOUCH_CONTACTS
                    || contacts.iter().any(|c| !c.x_px.is_finite() || !c.y_px.is_finite()) {
                    return json!({"ok":false,"error":"invalid preview contacts"});
                }
                if contacts.iter().any(|c| c.phase == Phase::Cancel) {
                    p.keys.release_owned(t);
                } else {
                    let mut live = Vec::with_capacity(contacts.len());
                    for c in contacts {
                        let pos = vk::Point(c.x_px, c.y_px);
                        if c.phase != Phase::Up { live.push(c.id); }
                        match c.phase {
                            Phase::Down => p.keys.down(c.id, pos, t),
                            Phase::Move => p.keys.moved(c.id, pos, t),
                            Phase::Up => p.keys.up(c.id, pos, t),
                            Phase::Cancel => unreachable!(),
                        };
                    }
                    p.keys.sync_active(&live);
                }
            }
            Tick { .. } => p.keys.tick(t),
            CursorToggle { .. } => p.keys.toggle_cursor(t),
            Open { .. } | Close | Snapshot => unreachable!(),
        }
        p.clock = now;
        for effect in p.keys.take_effects() {
            if let vk::Effect::Haptic(_, level) = effect { p.cue = super::vkbm::haptic_cue(level); }
        }
        if tick {
            json!({"ok":true,"snapshot":super::vkbm::snapshot(Some(p.keys.snapshot())),
                "haptics_cue":std::mem::take(&mut p.cue),"next_deadline_ms":p.keys.next_deadline().unwrap_or(0)})
        } else {
            json!({"ok":true})
        }
    }
}
