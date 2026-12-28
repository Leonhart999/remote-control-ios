//! UI-thread ownership of remote-PC sessions. A display pop-out is not a session tab.
use std::collections::HashMap;

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub(crate) struct SessionId(pub u64);
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub(crate) struct HostWindowId(pub u64);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[cfg_attr(unix, derive(serde::Serialize, serde::Deserialize))]
pub(crate) enum OpenTarget {
    ActiveTabWindow,
    NewWindow,
}

#[derive(Default)]
pub(crate) struct WindowGroup {
    tabs: Vec<SessionId>,
    active: Option<SessionId>,
}

impl WindowGroup {
    pub fn tabs(&self) -> &[SessionId] { &self.tabs }
    pub fn active(&self) -> Option<SessionId> { self.active }

    fn remove(&mut self, id: SessionId) {
        let index = self.tabs.iter().position(|tab| *tab == id).unwrap();
        self.tabs.remove(index);
        if self.active == Some(id) {
            self.active = self.tabs.get(index).or_else(|| self.tabs.last()).copied();
        }
    }
}

pub(crate) struct TabWorkspace<S> {
    next_session: u64,
    next_window: u64,
    windows: HashMap<HostWindowId, WindowGroup>,
    sessions: HashMap<SessionId, S>,
}

impl<S> Default for TabWorkspace<S> {
    fn default() -> Self {
        Self { next_session: 0, next_window: 0, windows: HashMap::new(), sessions: HashMap::new() }
    }
}

impl<S> TabWorkspace<S> {
    pub fn new_window(&mut self) -> HostWindowId {
        self.next_window += 1;
        let id = HostWindowId(self.next_window);
        self.windows.insert(id, WindowGroup::default());
        id
    }

    pub fn group(&self, window: HostWindowId) -> Option<&WindowGroup> { self.windows.get(&window) }
    pub fn session(&self, id: SessionId) -> Option<&S> { self.sessions.get(&id) }
    #[cfg(target_os = "linux")]
    pub fn active_sessions(&self) -> impl Iterator<Item = (HostWindowId, &S)> {
        self.windows.iter().filter_map(|(&host, group)| Some((host, self.session(group.active()?)?)))
    }

    #[cfg(target_os = "linux")]
    pub fn session_count(&self) -> usize { self.sessions.len() }

    #[allow(dead_code)]
    pub fn session_mut(&mut self, id: SessionId) -> Option<&mut S> { self.sessions.get_mut(&id) }

    pub fn window_for(&self, id: SessionId) -> Option<HostWindowId> {
        self.windows.iter().find_map(|(w, group)| group.tabs.contains(&id).then_some(*w))
    }

    pub fn open(&mut self, session: S, target: OpenTarget, active_window: Option<HostWindowId>)
        -> (SessionId, HostWindowId)
    {
        let window = match (target, active_window) {
            (OpenTarget::ActiveTabWindow, Some(w)) if self.windows.contains_key(&w) => w,
            _ => self.new_window(),
        };
        self.next_session += 1;
        let id = SessionId(self.next_session);
        self.sessions.insert(id, session);
        self.place(id, window, self.windows[&window].tabs.len());
        (id, window)
    }

    /// Index in the destination after removal. Moving between windows selects the
    /// moved session; reordering within one window preserves its selection.
    pub fn place(&mut self, id: SessionId, window: HostWindowId, insert_at: usize) -> bool {
        if !self.sessions.contains_key(&id) || !self.windows.contains_key(&window) { return false; }
        let source = self.window_for(id);
        let active = self.windows[&window].active;
        if let Some(source) = source {
            let group = self.windows.get_mut(&source).unwrap();
            group.remove(id);
            if source != window && group.tabs.is_empty() { self.windows.remove(&source); }
        }
        let group = self.windows.get_mut(&window).unwrap();
        group.tabs.insert(insert_at.min(group.tabs.len()), id);
        group.active = if source == Some(window) { active } else { Some(id) };
        true
    }

    pub fn select(&mut self, id: SessionId) -> bool {
        let Some(window) = self.window_for(id) else { return false };
        self.windows.get_mut(&window).unwrap().active = Some(id);
        true
    }

    /// Return only the closed session to its owner for teardown.
    pub fn close_session(&mut self, id: SessionId) -> Option<S> {
        let window = self.window_for(id)?;
        let group = self.windows.get_mut(&window).unwrap();
        group.remove(id);
        if group.tabs.is_empty() { self.windows.remove(&window); }
        self.sessions.remove(&id)
    }

    pub fn close_window(&mut self, window: HostWindowId) -> Vec<S> {
        self.windows.remove(&window).into_iter().flat_map(|g| g.tabs)
            .map(|id| self.sessions.remove(&id).unwrap()).collect()
    }
}

#[cfg(test)]
mod tests {
    use super::{HostWindowId, OpenTarget::*, SessionId, TabWorkspace};

    #[test]
    fn open_select_and_reorder_without_retargeting_state() {
        let mut ws = TabWorkspace::default();
        let (a, w) = ws.open("A", ActiveTabWindow, None);
        let (b, wb) = ws.open("B", ActiveTabWindow, Some(w));
        let (c, wc) = ws.open("C", ActiveTabWindow, Some(w));
        assert_eq!((wb, wc), (w, w));
        assert!(0 < a.0 && a.0 < b.0 && b.0 < c.0);
        assert_eq!(ws.group(w).unwrap().active(), Some(c));
        assert!(ws.select(a));
        assert!(ws.place(c, w, 0));
        assert_eq!(ws.group(w).unwrap().tabs(), &[c, a, b]);
        assert!(ws.place(a, w, 2));
        assert_eq!(ws.group(w).unwrap().tabs(), &[c, b, a]);
        assert_eq!(ws.group(w).unwrap().active(), Some(a));
        *ws.session_mut(b).unwrap() = "late reply to B";
        assert_eq!(ws.session(a), Some(&"A"));
        assert_eq!(ws.session(b), Some(&"late reply to B"));
    }

    #[test]
    fn detach_and_merge_retire_only_the_empty_window() {
        let mut ws = TabWorkspace::default();
        let (a, w) = ws.open(Box::new(7), NewWindow, None);
        let address = &**ws.session(a).unwrap() as *const i32;
        let (b, _) = ws.open(Box::new(8), ActiveTabWindow, Some(w));
        let detached = ws.new_window();
        assert!(ws.place(a, detached, 0));
        assert_eq!(ws.group(w).unwrap().active(), Some(b));
        assert_eq!(ws.group(detached).unwrap().active(), Some(a));
        assert!(ws.place(a, w, 0));
        assert!(ws.group(detached).is_none());
        assert_eq!(ws.group(w).unwrap().tabs(), &[a, b]);
        assert_eq!(ws.group(w).unwrap().active(), Some(a));
        assert!(std::ptr::eq(address, &**ws.session(a).unwrap()));
        assert!(!ws.place(a, detached, 0));
        assert_eq!(ws.window_for(a), Some(w));
    }

    #[test]
    fn close_prefers_right_then_left_and_retires_last_window() {
        let mut ws = TabWorkspace::default();
        let (a, w) = ws.open('a', NewWindow, None);
        let (b, _) = ws.open('b', ActiveTabWindow, Some(w));
        let (c, _) = ws.open('c', ActiveTabWindow, Some(w));
        assert!(ws.select(b));
        assert_eq!(ws.close_session(b), Some('b'));
        assert_eq!(ws.group(w).unwrap().active(), Some(c));
        assert_eq!(ws.close_session(c), Some('c'));
        assert_eq!(ws.group(w).unwrap().active(), Some(a));
        assert_eq!(ws.close_session(a), Some('a'));
        assert!(ws.group(w).is_none());
        assert!(!ws.select(a));
        assert!(ws.session(a).is_none());
        let (d, next) = ws.open('d', ActiveTabWindow, Some(w));
        assert!(c.0 < d.0 && w.0 < next.0);
    }

    #[test]
    fn close_window_returns_only_its_sessions_in_tab_order() {
        let mut ws = TabWorkspace::default();
        let (a, w) = ws.open(1, NewWindow, None);
        let (b, _) = ws.open(2, ActiveTabWindow, Some(w));
        let (c, other) = ws.open(3, NewWindow, Some(w));
        let (d, _) = ws.open(4, ActiveTabWindow, Some(other));
        assert_eq!(ws.close_session(c), Some(3));
        assert_eq!(ws.group(other).unwrap().active(), Some(d));
        assert_eq!(ws.close_window(w), [1, 2]);
        assert!(ws.session(a).is_none() && ws.session(b).is_none());
        assert_eq!(ws.group(other).unwrap().tabs(), &[d]);
        assert_eq!(ws.session(d), Some(&4));
        assert!(!ws.place(SessionId(99), other, 0));
        assert!(ws.close_window(HostWindowId(99)).is_empty());
    }
}
