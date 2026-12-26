/// Devices has no session. A dropped connection stays in Hub until explicitly dismissed.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Layer {
    Devices,
    Hub,
    Fullscreen,
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub enum Visibility {
    #[default]
    Foreground,
    Background,
}

/// The two layers an existing session can occupy, including a reconnect in fullscreen.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub enum SessionLayer {
    #[default]
    Hub,
    Fullscreen,
}

impl From<SessionLayer> for Layer {
    fn from(layer: SessionLayer) -> Self {
        match layer {
            SessionLayer::Hub => Self::Hub,
            SessionLayer::Fullscreen => Self::Fullscreen,
        }
    }
}
