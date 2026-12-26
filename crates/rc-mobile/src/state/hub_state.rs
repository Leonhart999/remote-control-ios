use std::num::NonZeroU64;

/// Host monitor index (including zero); labels are display-only and need not be unique.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Display {
    pub index: u8,
    pub id: String,
    pub name: String,
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub enum Focus {
    #[default]
    Desktop,
    Window(NonZeroU64),
}

impl Focus {
    /// Only window-focus messages use zero as the desktop sentinel.
    pub fn from_hwnd(hwnd: u64) -> Self {
        NonZeroU64::new(hwnd).map_or(Self::Desktop, Self::Window)
    }
}

#[derive(Debug, Default, PartialEq, Eq)]
pub struct HubState {
    displays: Vec<Display>,
    current: Option<u8>,
    windows: Vec<NonZeroU64>,
    focus: Focus,
}

impl HubState {
    /// Capture changes only on the host's report, never on a tap.
    pub fn report_displays(&mut self, displays: Vec<Display>, current: Option<u8>) {
        self.current = current.filter(|i| displays.iter().any(|d| d.index == *i));
        self.displays = displays;
    }

    pub fn current_display(&self) -> Option<&Display> {
        let current = self.current?;
        self.displays.iter().find(|d| d.index == current)
    }

    /// Resolve the stable target at selection time, even after monitor indices are reordered.
    /// An index-only display may be shown, but cannot be a stable reconnect target.
    pub fn resolve_display(&self, id: &str) -> Option<&Display> {
        if id.is_empty() {
            return None;
        }
        let mut matches = self.displays.iter().filter(|d| d.id == id);
        let found = matches.next()?;
        matches.next().is_none().then_some(found)
    }

    pub fn report_windows(&mut self, windows: Vec<NonZeroU64>) {
        if let Focus::Window(id) = self.focus
            && !windows.contains(&id)
        {
            self.focus = Focus::Desktop;
        }
        self.windows = windows;
    }

    pub fn focus(&self) -> Focus {
        self.focus
    }

    pub fn select_focus(&mut self, target: Focus) -> bool {
        if let Focus::Window(id) = target
            && !self.windows.contains(&id)
        {
            return false;
        }
        self.focus = target;
        true
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn display(index: u8, id: &str) -> Display {
        Display {
            index,
            id: id.into(),
            name: "Same monitor".into(),
        }
    }

    #[test]
    fn same_names_reorder_removed_id_and_unknown_current() {
        let mut hub = HubState::default();
        hub.report_displays(vec![display(0, "a"), display(1, "b")], Some(1));
        assert_eq!(hub.current_display().unwrap().id, "b");
        hub.report_displays(vec![display(0, "b"), display(1, "a")], Some(0));
        assert_eq!(hub.resolve_display("a").unwrap().index, 1);
        assert_eq!(hub.current_display().unwrap().id, "b");
        hub.report_displays(vec![display(0, "b"), display(1, "b")], Some(0));
        assert_eq!(hub.resolve_display("b"), None);
        hub.report_displays(vec![display(0, "")], Some(1));
        assert_eq!(hub.resolve_display("b"), None);
        assert_eq!(hub.resolve_display(""), None);
        assert_eq!(hub.current_display(), None);
        hub.report_displays(vec![], None);
        assert_eq!(hub.current_display(), None);
    }

    #[test]
    fn zero_monitor_is_not_desktop_and_wide_hwnd_is_not_a_monitor() {
        let mut hub = HubState::default();
        hub.report_displays(vec![display(0, "a")], Some(0));
        let id = NonZeroU64::new(u64::MAX).unwrap();
        hub.report_windows(vec![id]);
        assert!(hub.select_focus(Focus::from_hwnd(id.get())));
        assert!(!hub.select_focus(Focus::from_hwnd(1)));
        assert_eq!(hub.focus(), Focus::Window(id));
        hub.report_windows(vec![]);
        assert_eq!(hub.focus(), Focus::from_hwnd(0));
        assert_eq!(hub.current_display().unwrap().index, 0);
    }
}
