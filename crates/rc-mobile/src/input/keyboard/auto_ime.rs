use std::num::NonZeroU32;

/// A normalized stream point for probe anchors, or a projected view point for lift.
#[derive(Clone, Copy, Debug, PartialEq, serde::Deserialize)]
#[cfg_attr(test, derive(serde::Serialize))]
#[serde(deny_unknown_fields)]
pub struct ImePoint {
    pub x: f32,
    pub y: f32,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct AutoImeOwner {
    pub field: u32,
    pub anchor: ImePoint,
    pub opened_bar: bool,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum AutoImeAction {
    None,
    Open(AutoImeOwner),
    Close { close_bar: bool },
}

#[derive(Default, Debug)]
pub struct AutoImePolicy {
    interaction: u64,
    pending: Option<(NonZeroU32, u64, ImePoint)>,
    owner: Option<AutoImeOwner>,
    dismissed: u32,
}

impl AutoImePolicy {
    pub fn owner(&self) -> Option<AutoImeOwner> {
        self.owner
    }

    pub fn interaction(&self) -> u64 {
        self.interaction
    }

    /// Call for an eligible confirmed tap. A gesture invalidated by a focus,
    /// session or view change cannot send a probe. The transport supplies its seq.
    pub fn confirm(
        &mut self,
        interaction: u64,
        now_ms: u64,
        anchor: ImePoint,
        send: impl FnOnce() -> Option<NonZeroU32>,
    ) -> bool {
        if self.interaction != interaction {
            return false;
        }
        let Some(seq) = send() else {
            return false;
        };
        self.pending = Some((seq, now_ms, anchor));
        true
    }

    pub fn manual_dismiss(&mut self) {
        if let Some(owner) = self.owner {
            self.dismissed = owner.field;
        }
        self.reset(false);
    }

    /// Retire the pending probe and its gesture, not the keyboard it may already own.
    pub fn invalidate(&mut self) {
        self.interaction += 1;
        self.pending = None;
    }

    /// Transient overlays preserve a manual dismissal. Session changes clear it.
    pub fn reset(&mut self, clear_dismissed: bool) {
        self.invalidate();
        self.owner = None;
        if clear_dismissed {
            self.dismissed = 0;
        }
    }

    pub fn target(
        &mut self,
        seq: u32,
        field: u32,
        now_ms: u64,
        enabled: bool,
        bar_open: bool,
    ) -> AutoImeAction {
        if (seq, field) == (0, 0) {
            self.reset(true);
            return AutoImeAction::None;
        }
        let Some((expected, sent, anchor)) = self.pending else {
            return AutoImeAction::None;
        };
        if expected.get() != seq {
            return AutoImeAction::None;
        }
        self.pending = None;
        if !enabled || !matches!(now_ms.checked_sub(sent), Some(0..=1000)) {
            return AutoImeAction::None;
        }
        if field == 0 {
            self.dismissed = 0;
            return self
                .owner
                .take()
                .map_or(AutoImeAction::None, |o| AutoImeAction::Close {
                    close_bar: o.opened_bar,
                });
        }
        if field == self.dismissed {
            return AutoImeAction::None;
        }
        self.dismissed = 0;
        let owner = AutoImeOwner {
            field,
            anchor,
            opened_bar: self.owner.map_or(!bar_open, |o| o.opened_bar),
        };
        self.owner = Some(owner);
        AutoImeAction::Open(owner)
    }
}

#[derive(Clone, Copy, Debug, serde::Deserialize)]
#[cfg_attr(test, derive(serde::Serialize))]
#[serde(deny_unknown_fields)]
pub struct ImeRect {
    pub left: f32,
    pub top: f32,
    pub right: f32,
    pub bottom: f32,
}

/// A floating keyboard does not occupy the whole bottom edge. All geometry in view units.
pub fn bottom_occlusion(keyboard: ImeRect, bounds: ImeRect) -> f32 {
    let width = keyboard.right.min(bounds.right) - keyboard.left.max(bounds.left);
    let bottom = keyboard.bottom.min(bounds.bottom);
    if width <= 0.0 || width < 0.7 * (bounds.right - bounds.left) || bottom < bounds.bottom - 1.0 {
        return 0.0;
    }
    (bottom - keyboard.top.max(bounds.top)).max(0.0)
}

/// Offset after projecting the stream anchor into the container (pan and scale included).
pub fn ime_lift(
    focus: ImePoint,
    height: f32,
    top: f32,
    bottom: f32,
    margin: f32,
    bar: Option<ImeRect>,
) -> f32 {
    if height <= 0.0 {
        return 0.0;
    }
    let above = top + margin;
    let below = (height - bottom - margin).max(if top > 0. { above } else { 0. });
    let mut y = focus.y;
    if bottom > 0.0 && y > below {
        y = below;
    } else if top > 0.0 && y < above {
        y += (above - y).min(top);
    }
    if let Some(b) = bar {
        let upper = b.top - margin;
        let lower = b.bottom + margin;
        if (b.left..=b.right).contains(&focus.x) && (upper..=lower).contains(&y) {
            let fits_below = lower <= (height - bottom - margin).max(0.0);
            if fits_below && (upper < margin || lower - y <= y - upper) {
                y = lower;
            } else if upper >= margin {
                y = upper;
            }
        }
    }
    y - focus.y
}
