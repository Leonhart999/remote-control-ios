#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Page {
    #[default]
    Root,
    Display,
    Quality,
    Audio,
    Files,
    Gamepad,
    KeyboardMouse,
    KeyboardMouseProfiles,
    Security,
    KeyboardShortcuts,
    TouchFeedback,
    Input,
    Guide,
}

/// None means close the sheet. Platform menu order and rendering stay native.
impl Page {
    pub fn back(self) -> Option<Self> {
        match self {
            Self::Root => None,
            Self::KeyboardMouseProfiles => Some(Self::KeyboardMouse),
            _ => Some(Self::Root),
        }
    }
}

/// A single control's edit, owned by the current page/session. For both continuous sliders
/// and discrete options. Previews never issue commands; finish/close yields at most one value.
#[derive(Debug)]
pub struct Edit<T> {
    draft: Option<T>,
    closed: bool,
}

impl<T> Default for Edit<T> {
    fn default() -> Self {
        Self {
            draft: None,
            closed: false,
        }
    }
}

impl<T> Edit<T> {
    pub fn preview(&mut self, value: T) {
        if !self.closed {
            self.draft = Some(value);
        }
    }

    pub fn displayed<'a>(&'a self, reported: &'a T) -> &'a T {
        self.draft.as_ref().unwrap_or(reported)
    }

    pub fn finish(&mut self) -> Option<T> {
        self.draft.take()
    }

    /// Native disposal flushes a pending edit exactly once, even if a late finger-up follows.
    pub fn close(&mut self) -> Option<T> {
        self.closed = true;
        self.finish()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn navigate_back_from_profiles_before_dismissing() {
        assert_eq!(
            Page::KeyboardMouseProfiles.back(),
            Some(Page::KeyboardMouse)
        );
        assert_eq!(Page::KeyboardMouse.back(), Some(Page::Root));
        assert_eq!(Page::Input.back(), Some(Page::Root));
        assert_eq!(Page::Root.back(), None);
    }

    #[test]
    fn many_previews_one_commit_report_does_not_overwrite_drag_and_disposal_flushes_once() {
        let mut edit = Edit::default();
        for n in 40..=60 {
            edit.preview(n);
        }
        assert_eq!(edit.displayed(&25), &60);
        assert_eq!(edit.finish(), Some(60));
        assert_eq!(edit.displayed(&25), &25);
        assert_eq!(edit.finish(), None);
        edit.preview(70);
        assert_eq!(edit.close(), Some(70));
        edit.preview(80);
        assert_eq!(edit.finish(), None);
        let mut option = Edit::default();
        option.preview("auto");
        assert_eq!(option.finish(), Some("auto"));
    }
}
