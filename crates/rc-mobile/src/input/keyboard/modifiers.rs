#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Deserialize, serde::Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Modifier {
    Ctrl,
    Alt,
    Shift,
    Meta,
    RightCtrl,
    RightAlt,
    RightShift,
    RightMeta,
}
const MODS: [Modifier; 8] = [
    Modifier::Ctrl,
    Modifier::Alt,
    Modifier::Shift,
    Modifier::Meta,
    Modifier::RightCtrl,
    Modifier::RightAlt,
    Modifier::RightShift,
    Modifier::RightMeta,
];

#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize)]
#[serde(rename_all = "snake_case")]
pub enum ModifierState {
    Off,
    Armed,
    Locked,
}

#[derive(Clone, Copy, Default, Debug)]
enum Phase {
    #[default]
    Off,
    Armed(u64),
    Locked,
    /// One-shot spans an ordinary key down, repeats, and final key up.
    OneShotDown,
    /// Finger held through a companion key or pointer action.
    ChordDown,
}

impl Phase {
    fn down(self) -> bool {
        matches!(self, Self::Locked | Self::OneShotDown | Self::ChordDown)
    }
}

#[derive(Clone, Copy, Default, Debug)]
struct Slot {
    phase: Phase,
    finger: Option<(u64, u64)>, // gesture id, monotonic down time
    used: bool,
}

/// An edge on a logical modifier, to dispatch in order around the companion action.
#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize)]
pub struct ModifierEdge(pub Modifier, pub bool);

impl Slot {
    fn set(&mut self, key: Modifier, phase: Phase, edges: &mut Vec<ModifierEdge>) {
        if self.phase.down() != phase.down() {
            edges.push(ModifierEdge(key, phase.down()));
        }
        self.phase = phase;
    }
}

#[derive(Debug)]
pub struct ModifierLatch {
    slots: [Slot; MODS.len()],
    serial: u64,
    lock_window_ms: u64,
    meta_taps_start: bool,
}

impl ModifierLatch {
    /// Use the shared gesture.modifierLockWindowMs token; lone Meta taps Start
    /// on the PC layout, while the Mac layout treats it as a latchable modifier.
    pub fn new(lock_window_ms: u64, meta_taps_start: bool) -> Self {
        Self {
            slots: [Slot::default(); MODS.len()],
            serial: 0,
            lock_window_ms,
            meta_taps_start,
        }
    }

    pub fn state(&self, key: Modifier) -> ModifierState {
        match self.slots[key as usize].phase {
            Phase::Off => ModifierState::Off,
            Phase::Locked => ModifierState::Locked,
            _ => ModifierState::Armed,
        }
    }

    /// A shortcut must not press/release an extra modifier already held on the wire.
    pub fn wire_down(&self, key: Modifier) -> bool {
        self.slots[key as usize].phase.down()
    }

    pub fn wire_down_keys(&self) -> impl Iterator<Item = Modifier> + '_ {
        MODS.into_iter().filter(|&key| self.wire_down(key))
    }

    /// Accessibility lock action: no timed double tap required.
    pub fn lock(&mut self, key: Modifier) -> Vec<ModifierEdge> {
        let mut edges = Vec::new();
        self.slots[key as usize].set(key, Phase::Locked, &mut edges);
        edges
    }

    pub fn any_active(&self) -> bool {
        self.slots
            .iter()
            .any(|s| s.finger.is_some() || !matches!(s.phase, Phase::Off))
    }

    /// Times for press and release come from the same monotonic clock.
    pub fn press(&mut self, key: Modifier, now_ms: u64) -> u64 {
        self.serial += 1;
        self.slots[key as usize].finger = Some((self.serial, now_ms));
        self.serial
    }

    pub fn release(
        &mut self,
        key: Modifier,
        gesture: u64,
        now_ms: u64,
        cancelled: bool,
    ) -> Vec<ModifierEdge> {
        let mut edges = Vec::new();
        let slot = &mut self.slots[key as usize];
        let Some((id, down)) = slot.finger else {
            return edges;
        };
        if id != gesture {
            return edges;
        }
        slot.finger = None;
        let short = now_ms - down < self.lock_window_ms;
        let phase = if std::mem::take(&mut slot.used) {
            Phase::Off
        } else if cancelled {
            return edges;
        } else {
            match slot.phase {
                Phase::Off if short && key == Modifier::Meta && self.meta_taps_start => {
                    return vec![ModifierEdge(key, true), ModifierEdge(key, false)];
                }
                Phase::Off if short => Phase::Armed(now_ms),
                Phase::Armed(at) if short && now_ms - at <= self.lock_window_ms => Phase::Locked,
                Phase::OneShotDown => return edges, // still owned by a companion key
                _ => Phase::Off,
            }
        };
        slot.set(key, phase, &mut edges);
        edges
    }

    /// For a pointer, promote only held fingers. For a companion key also
    /// consume armed one-shots; release those after the last companion key lifts.
    pub fn begin_chord(&mut self, consume_one_shots: bool) -> Vec<ModifierEdge> {
        let mut edges = Vec::new();
        for key in MODS {
            let slot = &mut self.slots[key as usize];
            if slot.finger.is_some() {
                slot.used = true;
                if !matches!(slot.phase, Phase::Locked) {
                    slot.set(key, Phase::ChordDown, &mut edges);
                }
            } else if consume_one_shots && matches!(slot.phase, Phase::Armed(_)) {
                slot.set(key, Phase::OneShotDown, &mut edges);
            }
        }
        edges
    }

    pub fn end_chord(&mut self) -> Vec<ModifierEdge> {
        let mut edges = Vec::new();
        for key in MODS.into_iter().rev() {
            let slot = &mut self.slots[key as usize];
            if matches!(slot.phase, Phase::OneShotDown) {
                slot.set(key, Phase::Off, &mut edges);
            }
        }
        edges
    }

    /// Disarm unused one-shots without disturbing a finger or a wire-down modifier.
    pub fn release_armed(&mut self) {
        for slot in &mut self.slots {
            if slot.finger.is_none() && matches!(slot.phase, Phase::Armed(_)) {
                slot.phase = Phase::Off;
            }
        }
    }

    pub fn release_all(&mut self) -> Vec<ModifierEdge> {
        let mut edges = Vec::new();
        for key in MODS.into_iter().rev() {
            if std::mem::take(&mut self.slots[key as usize]).phase.down() {
                edges.push(ModifierEdge(key, false));
            }
        }
        edges
    }
}
