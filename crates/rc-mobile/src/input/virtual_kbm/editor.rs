use super::{Control, Kind, Point, Trigger, bounded, clamp_position};

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Snap {
    pub position: Point,
    pub guide_x: Option<f32>,
    pub guide_y: Option<f32>,
}

#[derive(Clone, Default, serde::Serialize, serde::Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Layout {
    controls: Vec<Control>,
    selection: Option<String>,
}

pub const MAX_CONTROLS: usize = 24;
const MAX_HISTORY: usize = 11;

/// History belongs to one profile orientation; selection alone never creates an undo step.
#[derive(serde::Serialize)]
pub struct Editor {
    history: Vec<Layout>,
    index: usize,
}
impl Editor {
    pub fn new(mut controls: Vec<Control>) -> Self {
        for c in &mut controls {
            c.normalize();
        }
        Self {
            history: vec![Layout {
                controls,
                selection: None,
            }],
            index: 0,
        }
    }
    pub fn restore(mut history: Vec<Layout>, index: usize) -> Option<Self> {
        if index >= history.len() || history.len() > MAX_HISTORY {
            return None;
        }
        for step in &mut history {
            if step.controls.len() > MAX_CONTROLS
                || step.selection.as_ref().is_some_and(|id| !step.controls.iter().any(|c| c.id == *id))
            {
                return None;
            }
            for c in &mut step.controls {
                c.normalize();
            }
        }
        Some(Self { history, index })
    }
    pub fn controls(&self) -> &[Control] {
        &self.history[self.index].controls
    }
    pub fn selection(&self) -> Option<&str> {
        self.history[self.index].selection.as_deref()
    }
    pub fn select(&mut self, id: Option<&str>) {
        self.history[self.index].selection = id
            .filter(|s| self.controls().iter().any(|c| c.id == *s))
            .map(str::to_owned);
    }
    fn commit(&mut self, next: Layout) -> bool {
        if self.controls() == next.controls {
            return false;
        }
        self.history.truncate(self.index + 1);
        self.history.push(next);
        if self.history.len() > MAX_HISTORY {
            self.history.remove(0);
        }
        self.index = self.history.len() - 1;
        true
    }
    pub fn can_undo(&self) -> bool {
        self.index > 0
    }
    pub fn can_redo(&self) -> bool {
        self.index + 1 < self.history.len()
    }
    pub fn undo(&mut self) -> bool {
        if !self.can_undo() {
            return false;
        }
        self.index -= 1;
        true
    }
    pub fn redo(&mut self) -> bool {
        if !self.can_redo() {
            return false;
        }
        self.index += 1;
        true
    }
    fn unique_id(&self, kind: Kind) -> String {
        (1..)
            .map(|n| format!("{}{n}", kind.prefix()))
            .find(|id| !self.controls().iter().any(|c| c.id == *id))
            .unwrap()
    }
    fn empty_slot(&self) -> Point {
        let clear = |p: Point| {
            bounded(p) == p
                && self
                    .controls()
                    .iter()
                    .all(|c| c.position.distance(p) >= 11.)
        };
        let center = Point(50., 50.);
        if clear(center) {
            return center;
        }
        for ring in 1..=6 {
            for k in 0..ring * 8 {
                let a = std::f32::consts::TAU * k as f32 / (ring * 8) as f32;
                let p = Point(
                    50. + 12. * ring as f32 * a.cos(),
                    50. + 12. * ring as f32 * a.sin(),
                );
                if clear(p) {
                    return p;
                }
            }
        }
        center
    }
    fn insert(&mut self, c: Control) -> bool {
        let mut next = self.history[self.index].clone();
        next.selection = Some(c.id.clone());
        next.controls.push(c);
        self.commit(next)
    }
    pub fn add(&mut self, kind: Kind) -> bool {
        if self.controls().len() >= MAX_CONTROLS {
            return false;
        }
        self.insert(Control::new(self.unique_id(kind), kind, self.empty_slot()))
    }
    pub fn clone_selected(&mut self) -> bool {
        if self.controls().len() >= MAX_CONTROLS {
            return false;
        }
        let Some(mut c) = self
            .controls()
            .iter()
            .find(|c| Some(c.id.as_str()) == self.selection())
            .cloned()
        else {
            return false;
        };
        c.id = self.unique_id(c.kind);
        c.position.0 += if c.position.0 > 85. { -8. } else { 8. };
        c.normalize();
        self.insert(c)
    }
    pub fn delete_selected(&mut self) -> bool {
        let mut next = self.history[self.index].clone();
        let Some(id) = next.selection.take() else {
            return false;
        };
        next.controls.retain(|c| c.id != id);
        self.commit(next)
    }
    /// One edit = one undo step, including all six wheel sectors or a resize + center clamp.
    pub fn edit(&mut self, id: &str, f: impl FnOnce(&mut Control)) -> bool {
        let mut next = self.history[self.index].clone();
        let Some(c) = next.controls.iter_mut().find(|c| c.id == id) else {
            return false;
        };
        f(c);
        // The layout key is stable across edits.
        if c.id != id {
            return false;
        }
        c.normalize();
        self.commit(next)
    }
    pub fn cycle_mode(&mut self, id: &str) -> bool {
        self.edit(id, |c| match c.kind {
            Kind::Stick => c.free_stick = !c.free_stick,
            Kind::FireAim | Kind::Key => {
                c.trigger = match c.trigger {
                    Trigger::Tap => Trigger::Hold,
                    Trigger::Hold if c.binding.as_ref().and_then(|b| b.wheel()).is_some() => {
                        Trigger::Turbo
                    }
                    Trigger::Hold => Trigger::Toggle,
                    Trigger::Toggle => Trigger::Turbo,
                    Trigger::Turbo => Trigger::Tap,
                };
            }
            _ => {}
        })
    }
    pub fn resize(&mut self, id: &str, scale: f32, size_dp: Point) -> bool {
        self.edit(id, |c| {
            c.scale = super::finite(scale, 1.).clamp(0.65, 1.5);
            if size_dp.0 > 0. && size_dp.1 > 0. {
                c.position = clamp_position(c.position, c.radius(), size_dp);
            }
        })
    }
    pub fn snap(&self, id: &str, position: Point, size_dp: Point) -> Option<Snap> {
        let c = self.controls().iter().find(|c| c.id == id)?;
        let target = bounded(position);
        let others = || self.controls().iter().filter(|c| c.id != id);
        fn nearest(x: f32, size: f32, anchors: impl Iterator<Item = f32>) -> Option<f32> {
            let range = if size > 0. { 600. / size } else { 0. };
            let mut best = None;
            for a in std::iter::once(50.).chain(anchors) {
                let dist = (x - a).abs();
                if dist <= range && best.is_none_or(|b: f32| dist < (x - b).abs()) {
                    best = Some(a);
                }
            }
            best
        }
        let gx = nearest(target.0, size_dp.0, others().map(|c| c.position.0));
        let gy = nearest(target.1, size_dp.1, others().map(|c| c.position.1));
        let p = Point(gx.unwrap_or(target.0), gy.unwrap_or(target.1));
        let q = if size_dp.0 > 0. && size_dp.1 > 0. {
            clamp_position(p, c.radius(), size_dp)
        } else {
            p
        };
        Some(Snap {
            position: q,
            guide_x: gx.filter(|x| (q.0 - x).abs() < 1e-4),
            guide_y: gy.filter(|y| (q.1 - y).abs() < 1e-4),
        })
    }
}
