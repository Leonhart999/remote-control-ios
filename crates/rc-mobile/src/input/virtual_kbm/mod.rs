//! Pure virtual keyboard/mouse reducer. Coordinates passed to the runtime are pixels;
//! the editor stores percentages and uses logical dp for snapping and layout.
mod editor;
mod runtime;

pub use editor::{Editor, Layout as EditorStep, MAX_CONTROLS, Snap};
pub use runtime::{Disposition, Effect, Engine, Feedback, Snapshot};

#[derive(Clone, Copy, Debug, Default, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct Point(pub f32, pub f32);
impl Point {
    fn distance(self, other: Self) -> f32 {
        (self.0 - other.0).hypot(self.1 - other.1)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Camera {
    Fps,
    Mmo,
    Passthrough,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Kind {
    Key,
    FireAim,
    LookOrb,
    Stick,
    Wheel,
}
impl Kind {
    fn prefix(self) -> &'static str {
        match self {
            Self::Key => "key",
            Self::FireAim => "fire",
            Self::LookOrb => "look",
            Self::Stick => "stick",
            Self::Wheel => "wheel",
        }
    }
    fn looks(self) -> bool {
        matches!(self, Self::FireAim | Self::LookOrb)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Button {
    Left,
    Right,
    Middle,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Mouse {
    Button(Button),
    WheelUp,
    WheelDown,
}
impl Mouse {
    fn wheel(self) -> Option<i16> {
        match self {
            Self::WheelUp => Some(120),
            Self::WheelDown => Some(-120),
            _ => None,
        }
    }
}
#[derive(Clone, Debug, Default, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(from = "BindingSpec")]
pub struct Binding {
    keys: Vec<u16>,
    pub mouse: Option<Mouse>,
    pub label: String,
}
#[derive(serde::Deserialize)]
#[serde(deny_unknown_fields)]
struct BindingSpec {
    keys: Vec<u16>,
    mouse: Option<Mouse>,
    #[serde(default)]
    label: String,
}
impl From<BindingSpec> for Binding {
    fn from(s: BindingSpec) -> Self {
        Self { label: s.label, ..Self::new(&s.keys, s.mouse) }
    }
}
impl Binding {
    /// Resolve platform key names to scans before building a binding.
    pub fn new(scans: &[u16], mouse: Option<Mouse>) -> Self {
        const MODS: [u16; 4] = [0x1d, 0x2a, 0x38, 0xe05b];
        let mut keys: Vec<_> = MODS.into_iter().filter(|k| scans.contains(k)).collect();
        if mouse.is_some() {
            keys.truncate(3);
        } else {
            for &scan in scans {
                if keys.len() == 4 {
                    break;
                }
                if !keys.contains(&scan) {
                    keys.push(scan);
                }
            }
        }
        Self { keys, mouse, label: String::new() }
    }
    pub fn keys(&self) -> &[u16] {
        &self.keys
    }
    fn button(button: Button) -> Self {
        Self::new(&[], Some(Mouse::Button(button)))
    }
    fn wheel(&self) -> Option<i16> {
        self.mouse.and_then(Mouse::wheel)
    }
    fn aims(&self) -> bool {
        matches!(
            self.mouse,
            Some(Mouse::Button(Button::Left | Button::Right))
        )
    }
}
#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Trigger {
    Tap,
    Hold,
    Toggle,
    Turbo,
}
#[derive(Clone, Copy, Debug, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Haptic {
    Off,
    Light,
    Medium,
    Strong,
}
#[derive(Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct Control {
    pub id: String,
    pub kind: Kind,
    pub position: Point,
    pub scale: f32,
    pub binding: Option<Binding>,
    pub trigger: Trigger,
    pub free_stick: bool,
    pub rate_hz: u8,
    pub sectors: [Option<Binding>; 6],
    pub haptic: Haptic,
}
impl Control {
    pub fn new(id: impl Into<String>, kind: Kind, position: Point) -> Self {
        Self {
            id: id.into(),
            kind,
            position,
            scale: 1.,
            binding: match kind {
                Kind::Key => Some(Binding::new(&[0x39], None)),
                Kind::FireAim => Some(Binding::button(Button::Left)),
                _ => None,
            },
            trigger: Trigger::Hold,
            free_stick: false,
            rate_hz: 8,
            sectors: Default::default(),
            haptic: match kind {
                Kind::Stick | Kind::LookOrb => Haptic::Light,
                Kind::FireAim => Haptic::Strong,
                _ => Haptic::Medium,
            },
        }
    }
    fn normalize(&mut self) {
        self.position = bounded(self.position);
        self.scale = finite(self.scale, 1.).clamp(0.65, 1.5);
        self.rate_hz = self.rate_hz.clamp(4, 12);
        if self.trigger == Trigger::Toggle
            && self.binding.as_ref().and_then(Binding::wheel).is_some()
        {
            self.trigger = Trigger::Tap;
        }
    }
    fn radius(&self) -> f32 {
        self.scale
            * match self.kind {
                Kind::Stick => 59.,
                Kind::FireAim | Kind::LookOrb => 32.,
                _ => 24.,
            }
    }
    pub fn center(&self, view: Viewport) -> Point {
        let Point(x, y) = clamp_position(self.position, self.radius() * view.density, view.size);
        Point(x * view.size.0 / 100., y * view.size.1 / 100.)
    }
}

fn finite(n: f32, fallback: f32) -> f32 {
    if n.is_finite() { n } else { fallback }
}
fn bounded(p: Point) -> Point {
    Point(
        finite(p.0, 50.).clamp(4., 96.),
        finite(p.1, 50.).clamp(6., 94.),
    )
}
fn clamp_position(p: Point, radius: f32, size: Point) -> Point {
    fn axis(v: f32, r: f32, size: f32) -> f32 {
        if size <= 2. * r {
            50.
        } else {
            let margin = r / size * 100.;
            v.clamp(margin, 100. - margin)
        }
    }
    Point(axis(p.0, radius, size.0), axis(p.1, radius, size.1))
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Viewport {
    pub size: Point,
    pub density: f32,
    pub portrait: bool,
}
#[derive(Clone, Debug, PartialEq, serde::Serialize, serde::Deserialize)]
pub struct Profile {
    pub id: String,
    pub camera: Camera,
    pub sensitivity: f32,
    pub blank_left: bool,
    pub landscape: Vec<Control>,
    pub portrait: Vec<Control>,
}
impl Profile {
    pub fn can_adjust_sensitivity(&self) -> bool {
        self.camera != Camera::Passthrough
            || self
                .landscape
                .iter()
                .chain(&self.portrait)
                .any(|c| c.kind.looks())
    }
    fn layout(&self, portrait: bool) -> &[Control] {
        if portrait {
            &self.portrait
        } else {
            &self.landscape
        }
    }
    fn normalize(&mut self) {
        self.sensitivity = finite(self.sensitivity, 1.).clamp(0.3, 3.);
        for c in self.landscape.iter_mut().chain(&mut self.portrait) {
            c.normalize();
        }
    }
}

#[cfg(test)]
mod tests;
