//! Display preferences and pending host confirmations belong to the viewer session.
//! The native windows own their rosters, selection guards and presentation.

use std::collections::{HashMap, VecDeque};

use super::{QualitySession, VdisplayPref, current};
use crate::{
    proto::{MAX_REMEMBERED_VDISPLAYS, MonitorDesc, Msg, VdisplayMemoryEntry, VdisplayMemoryEvent, VdisplaySpec},
    toolbar, viewer_menu::resolve_monitor_row, window,
};

#[derive(Default)]
pub(super) struct MonitorMemory {
    requested_displays: VecDeque<(usize, String)>,
    session_dpi: HashMap<String, u16>,
    requested_dpi: HashMap<String, u16>,
}

#[derive(Default)]
pub(super) struct VdisplayMemory {
    supported: bool,
    owned: Vec<VdisplayMemoryEntry>,
}

/// For suppressing duplicate requests only. The UI highlights the host-confirmed row.
pub(crate) fn effective_monitor(confirmed: usize, list: &[MonitorDesc]) -> usize {
    if window::privacy_physical() || window::pending_privacy().is_some() {
        return confirmed;
    }
    current().monitors.lock().unwrap().effective_monitor(confirmed, list)
}

pub(crate) fn has_pending_monitor_switch() -> bool {
    !current().monitors.lock().unwrap().requested_displays.is_empty()
}

pub(crate) fn request_monitor(index: u8, id: &str) -> bool {
    let session = current();
    let mut memory = session.monitors.lock().unwrap();
    if !window::try_send_ctrl(Msg::SelectMonitor { index }) {
        return false;
    }
    // An explicit selection may override the physical fallback guard only once confirmed.
    if window::privacy_physical() {
        memory.requested_displays.clear();
    } else {
        memory.request_display(usize::from(index), id);
    }
    true
}

impl MonitorMemory {
    fn effective_monitor(&self, confirmed: usize, list: &[MonitorDesc]) -> usize {
        self.requested_displays.back()
            .and_then(|(row, id)| resolve_monitor_row(list, *row, id))
            .unwrap_or(confirmed)
    }

    fn request_display(&mut self, index: usize, id: &str) {
        // Bound outstanding choices to one per display, in the latest request order.
        self.requested_displays.retain(|(row, pending)| *row != index || pending != id);
        self.requested_displays.push_back((index, id.to_owned()));
    }

    fn confirm_display(&mut self, index: usize, list: &[MonitorDesc], roster_changed: bool) -> bool {
        let pending = &mut self.requested_displays;
        if roster_changed {
            pending.retain_mut(|(row, id)| {
                let Some(live) = resolve_monitor_row(list, *row, id) else { return false };
                *row = live;
                true
            });
        }
        if let Some(m) = list.get(index)
            && let Some(pos) = pending.iter().position(|(row, id)| *row == index && *id == m.id)
        {
            // Capture can skip intermediate choices when several requests arrive together.
            pending.drain(..=pos);
            return true;
        }
        // A rejected switch echoes the old roster. A DPI or topology refresh
        // can arrive first and does not answer an outstanding switch.
        if !roster_changed {
            pending.pop_front();
        }
        false
    }
}

impl QualitySession {
    pub(crate) fn observe_monitors(&self, index: usize, list: &[MonitorDesc], detached: bool, roster_changed: bool) {
        let mut memory = self.monitors.lock().unwrap();
        let selected = memory.confirm_display(index, list, roster_changed);
        for m in list {
            if memory.requested_dpi.get(&m.id) == Some(&m.dpi_percent) {
                memory.requested_dpi.remove(&m.id);
                self.update_display_pref(|p| apply_set_monitor_dpi(&mut memory.session_dpi, p, &m.id, m.dpi_percent));
            }
        }
        if !detached && let Some(m) = list.get(index) {
            self.update_display_pref(|p| remember_reported_monitor(p, m, self.host_mac(), selected));
        }
    }
}

fn remember_reported_monitor(pref: &mut VdisplayPref, m: &MonitorDesc, host_mac: bool, selected: bool) {
    if m.id.is_empty() || m.is_privacy_auto {
        return;
    }
    // Privacy can briefly report a physical desktop before the remembered virtual one.
    if selected || !pref.auto_privacy || m.is_virtual || host_mac || pref.last_display_id.is_empty() {
        m.id.clone_into(&mut pref.last_display_id);
    }
}

pub fn reset_session_monitor_dpi() {
    *current().monitors.lock().unwrap() = MonitorMemory::default();
}

pub(crate) fn supports_dpi(m: &MonitorDesc, dpi: u16) -> bool {
    crate::proto::dpi_steps_for(m).contains(&dpi)
}

pub(crate) fn active_monitor_dpi(monitor_id: &str, pref: &VdisplayPref) -> u16 {
    if let Some(&dpi) = current().monitors.lock().unwrap().session_dpi.get(monitor_id) {
        return dpi;
    }
    if pref.remember_monitor_dpi {
        pref.monitor_dpi.get(monitor_id).copied().unwrap_or(0)
    } else {
        0
    }
}

pub fn toggle_remember_monitor_dpi() -> bool {
    let session = current();
    let mut memory = session.monitors.lock().unwrap();
    let mut next_on = false;
    session.update_display_pref(|p| {
        next_on = !p.remember_monitor_dpi;
        apply_toggle_remember_monitor_dpi(&mut memory.session_dpi, p, next_on);
    });
    drop(memory);
    toolbar::refresh();
    next_on
}

pub fn set_monitor_dpi(monitor_id: String, dpi_percent: u16) {
    if !window::input() {
        return;
    }
    let (index, list) = window::monitors_list();
    let Some(m) = list.get(index).filter(|m| m.id == monitor_id) else {
        return;
    };
    if dpi_percent != 0 && !supports_dpi(m, dpi_percent) {
        return;
    }

    let session = current();
    let mut memory = session.monitors.lock().unwrap();
    #[cfg(target_os = "macos")]
    {
        // The Mac viewer also uses its chosen scale before the host reports a change.
        if session.device_id().is_none() {
            return;
        }
        session.update_display_pref(|p| apply_set_monitor_dpi(&mut memory.session_dpi, p, &monitor_id, dpi_percent));
        drop(memory);
        if dpi_percent != 0 || m.dpi_min_percent != 0 {
            window::send_ctrl(Msg::SetMonitorDpi { monitor_id, dpi_percent });
        }
    }
    #[cfg(not(target_os = "macos"))]
    {
        memory.requested_dpi.remove(&monitor_id);
        if dpi_percent == 0 || dpi_percent == m.dpi_percent {
            session.update_display_pref(|p| apply_set_monitor_dpi(&mut memory.session_dpi, p, &monitor_id, dpi_percent));
        } else {
            memory.requested_dpi.insert(monitor_id.clone(), dpi_percent);
        }
        if m.dpi_min_percent != 0 && !window::try_send_ctrl(Msg::SetMonitorDpi { monitor_id: monitor_id.clone(), dpi_percent }) {
            memory.requested_dpi.remove(&monitor_id);
        }
    }
}

fn apply_set_monitor_dpi(
    sess: &mut HashMap<String, u16>,
    pref: &mut VdisplayPref,
    monitor_id: &str,
    dpi_percent: u16,
) {
    if dpi_percent == 0 {
        sess.remove(monitor_id);
        pref.monitor_dpi.remove(monitor_id);
    } else {
        sess.insert(monitor_id.to_string(), dpi_percent);
        if pref.remember_monitor_dpi {
            pref.monitor_dpi.insert(monitor_id.to_string(), dpi_percent);
        }
    }
}

fn apply_toggle_remember_monitor_dpi(
    sess: &mut HashMap<String, u16>,
    pref: &mut VdisplayPref,
    next_on: bool,
) {
    pref.remember_monitor_dpi = next_on;
    if next_on {
        for (id, &dpi) in sess.iter() {
            if dpi != 0 {
                pref.monitor_dpi.insert(id.clone(), dpi);
            }
        }
    } else {
        for (id, &dpi) in &pref.monitor_dpi {
            if dpi != 0 {
                sess.entry(id.clone()).or_insert(dpi);
            }
        }
        pref.monitor_dpi.clear();
    }
}

pub fn reset_vdisplay_memory() {
    *current().vdisplay_memory.lock().unwrap() = VdisplayMemory::default();
    #[cfg(target_os = "macos")]
    toolbar::refresh();
}

pub fn vdisplay_memory_supported() -> bool {
    current().vdisplay_memory.lock().unwrap().supported
}

pub fn on_vdisplay_memory(event: VdisplayMemoryEvent) {
    let session = current();
    let mut memory = session.vdisplay_memory.lock().unwrap();
    if matches!(event, VdisplayMemoryEvent::Snapshot(_)) {
        memory.supported = true;
    }
    let mut owned = memory.owned.clone();
    #[cfg(feature = "preview")]
    {
        let pref = session.display_pref();
        let mut remembered = pref.remembered_vdisplays;
        apply_vdisplay_memory_event(&mut owned, &mut remembered, pref.remember_vdisplays, event);
    }
    #[cfg(not(feature = "preview"))]
    session.update_display_pref(|pref| {
        let mut remembered = pref.remembered_vdisplays.clone();
        let remembered_changed = apply_vdisplay_memory_event(
            &mut owned,
            &mut remembered,
            pref.remember_vdisplays,
            event,
        );
        if remembered_changed {
            pref.remembered_vdisplays = remembered;
        }
    });
    memory.owned = owned;
    drop(memory);
    toolbar::refresh();
}

pub fn toggle_remember_vdisplays() -> bool {
    let session = current();
    let mut memory = session.vdisplay_memory.lock().unwrap();
    let pref = session.display_pref();
    let next_on = !pref.remember_vdisplays;
    if next_on && !memory.supported {
        return false;
    }
    let mut owned = memory.owned.clone();
    let mut remembered = pref.remembered_vdisplays;
    apply_toggle_remember_vdisplays(&mut owned, &mut remembered, next_on);
    session.update_display_pref(|pref| {
        pref.remember_vdisplays = next_on;
        if next_on {
            pref.remembered_vdisplays = remembered;
        }
    });
    memory.owned = owned;
    drop(memory);
    toolbar::refresh();
    next_on
}

fn apply_vdisplay_memory_event(
    owned: &mut Vec<VdisplayMemoryEntry>,
    remembered: &mut Vec<VdisplaySpec>,
    remember_on: bool,
    event: VdisplayMemoryEvent,
) -> bool {
    match event {
        VdisplayMemoryEvent::Snapshot(entries) => {
            for entry in entries {
                if let Some(existing) = owned.iter_mut().find(|e| e.id.eq_ignore_ascii_case(&entry.id)) {
                    *existing = entry;
                } else {
                    owned.push(entry);
                }
            }
            false
        }
        VdisplayMemoryEvent::Created { id, spec } => {
            if let Some(existing) = owned.iter_mut().find(|e| e.id.eq_ignore_ascii_case(&id)) {
                existing.spec = spec;
                return false;
            }
            // A manual retry may fill a missing remembered slot, even at the four-slot limit.
            let before = remembered.len();
            let mut saved_index = None;
            if remember_on {
                saved_index = remembered
                    .iter()
                    .enumerate()
                    .filter(|(i, s)| {
                        (s.width, s.height, s.hz) == (spec.width, spec.height, spec.hz)
                            && !owned.iter().any(|e| e.saved_index == Some(*i as u8))
                    })
                    .min_by_key(|(_, s)| s.dpi_percent != spec.dpi_percent)
                    .map(|(i, _)| i as u8);
                if saved_index.is_none() && before < MAX_REMEMBERED_VDISPLAYS {
                    saved_index = Some(before as u8);
                    remembered.push(spec);
                }
            }
            owned.push(VdisplayMemoryEntry { id, spec, saved_index });
            remembered.len() != before
        }
        VdisplayMemoryEvent::Closed { id } => {
            let Some(pos) = owned.iter().position(|e| e.id.eq_ignore_ascii_case(&id)) else {
                return false;
            };
            let removed = owned.remove(pos);
            if !remember_on {
                return false;
            }
            let Some(rm_idx) = removed.saved_index.map(usize::from).filter(|&i| i < remembered.len()) else {
                return false;
            };
            remembered.remove(rm_idx);
            for e in owned.iter_mut() {
                if let Some(si) = &mut e.saved_index
                    && usize::from(*si) > rm_idx
                {
                    *si -= 1;
                }
            }
            true
        }
    }
}

fn apply_toggle_remember_vdisplays(
    owned: &mut [VdisplayMemoryEntry],
    remembered: &mut Vec<VdisplaySpec>,
    next_on: bool,
) {
    if next_on {
        *remembered = owned.iter().take(MAX_REMEMBERED_VDISPLAYS).map(|e| e.spec).collect();
        for (i, e) in owned.iter_mut().enumerate() {
            e.saved_index = if i < MAX_REMEMBERED_VDISPLAYS {
                Some(i as u8)
            } else {
                None
            };
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn remember_host_reported_physical_and_virtual_displays() {
        // auto privacy, Mac host, virtual display, previous ID, reported ID, expected ID
        for (auto_privacy, host_mac, is_virtual, previous, id, expected) in [
            (true, true, false, "old", "physical", "physical"),
            (true, false, false, "old", "physical", "old"),
            (true, false, false, "", "first", "first"),
            (true, false, true, "old", "virtual", "virtual"),
            (false, false, false, "old", "physical", "physical"),
            (false, false, false, "old", "", "old"),
            (true, true, false, "old", "", "old"),
        ] {
            let mut pref = VdisplayPref {
                auto_privacy, last_display_id: previous.into(), ..Default::default()
            };
            let monitor = MonitorDesc { id: id.into(), is_virtual, ..Default::default() };
            remember_reported_monitor(&mut pref, &monitor, host_mac, false);
            assert_eq!(pref.last_display_id, expected, "reported {id:?}, host_mac={host_mac}");
        }
    }

    #[test]
    #[cfg(not(feature = "preview"))]
    fn only_confirmed_main_window_choices_override_privacy_fallback() {
        let dir = std::env::temp_dir().join(format!("rc-monitor-test-{}-{}", std::process::id(),
            std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_nanos()));
        std::fs::create_dir(&dir).unwrap();
        let session = QualitySession::at(dir.join("quality.txt"), "host", None, None);
        let list = [
            MonitorDesc { id: "virtual".into(), is_virtual: true, ..Default::default() },
            MonitorDesc { id: "physical".into(), ..Default::default() },
            MonitorDesc { id: "privacy".into(), is_virtual: true, is_privacy_auto: true, ..Default::default() },
        ];
        session.update_display_pref(|p| p.auto_privacy = true);
        session.observe_monitors(0, &list, false, true);
        session.observe_monitors(1, &list, false, false);
        assert_eq!(session.display_pref().last_display_id, "virtual");

        session.monitors.lock().unwrap().request_display(1, "physical");
        session.observe_monitors(0, &list, false, false); // rejected
        session.observe_monitors(1, &list, false, false);
        assert_eq!(session.display_pref().last_display_id, "virtual");

        session.monitors.lock().unwrap().request_display(1, "physical");
        session.observe_monitors(1, &list, false, false);
        assert_eq!(session.display_pref().last_display_id, "physical");
        session.observe_monitors(0, &list, true, false);
        session.observe_monitors(2, &list, false, false);
        session.observe_monitors(0, &[MonitorDesc::default()], false, true);
        assert_eq!(session.display_pref().last_display_id, "physical");
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn rapid_monitor_clicks_compare_against_the_last_request_until_confirmation() {
        for ids in [["A", "B"], ["", ""], ["dup", "dup"]] {
            let list = ids.map(|id| MonitorDesc { id: id.into(), ..Default::default() });
            let mut memory = MonitorMemory::default();
            let mut sent = Vec::new();
            for row in [0, 1, 1, 0] {
                if row != memory.effective_monitor(0, &list) {
                    sent.push(row);
                    memory.request_display(row, &list[row].id);
                }
            }
            assert_eq!(sent, [1, 0]);
            assert_eq!(memory.effective_monitor(0, &list), 0);
            assert!(!memory.requested_displays.is_empty()); // Same row, but B and A are still in flight.
            assert!(memory.confirm_display(1, &list, false));
            assert_eq!(memory.effective_monitor(1, &list), 0);
            assert!(memory.confirm_display(0, &list, false));
            assert!(memory.requested_displays.is_empty());
        }
    }

    #[test]
    fn consecutive_selections_can_be_confirmed_separately_or_together() {
        let list = ["A", "B", "C"].map(|id| MonitorDesc { id: id.into(), ..Default::default() });
        let mut memory = MonitorMemory::default();
        memory.request_display(1, "B");
        memory.request_display(2, "C");
        assert!(memory.confirm_display(1, &list, false));
        assert!(memory.confirm_display(2, &list, false));
        assert!(memory.requested_displays.is_empty());

        memory.request_display(1, "B");
        memory.request_display(2, "C");
        memory.request_display(2, "C");
        assert_eq!(memory.requested_displays.len(), 2);
        assert!(!memory.confirm_display(0, &list, true)); // DPI update
        assert!(memory.confirm_display(2, &list, false));
        assert!(!memory.confirm_display(1, &list, false));

        memory.request_display(2, "C");
        assert!(!memory.confirm_display(0, &list[..2], true)); // C removed
        assert!(!memory.confirm_display(2, &list, true));

        memory.request_display(2, "C");
        let mut reordered = list;
        reordered.swap(1, 2);
        assert_eq!(memory.effective_monitor(0, &reordered), 1);
        assert!(memory.confirm_display(1, &reordered, true));
    }

    #[test]
    fn dpi_obeys_host_two_step_and_unavailable_modes() {
        let mut m = MonitorDesc {
            dpi_min_percent: 100, dpi_max_percent: 200, dpi_percent: 100, dpi_two_step: true,
            ..Default::default()
        };
        assert!(supports_dpi(&m, 200));
        assert!(!supports_dpi(&m, 125));
        m.dpi_percent = 0;
        assert!(!supports_dpi(&m, 100));
    }

    #[test]
    fn remember_monitor_dpi_session_and_persistence_rules() {
        let mut sess = HashMap::new();
        let mut pref = VdisplayPref::default();
        assert!(!pref.remember_monitor_dpi);

        // OFF: updates session only, does not persist.
        apply_set_monitor_dpi(&mut sess, &mut pref, "m1", 150);
        assert_eq!(sess.get("m1"), Some(&150));
        assert!(pref.monitor_dpi.is_empty());

        // Turn ON: immediately saves non-zero session DPIs.
        apply_toggle_remember_monitor_dpi(&mut sess, &mut pref, true);
        assert!(pref.remember_monitor_dpi);
        assert_eq!(pref.monitor_dpi.get("m1"), Some(&150));

        // Future DPI selection while ON persists too.
        apply_set_monitor_dpi(&mut sess, &mut pref, "m2", 125);
        assert_eq!(pref.monitor_dpi.get("m2"), Some(&125));

        // Turning off also retains preferences loaded before this session.
        pref.monitor_dpi.insert("m3".into(), 175);
        apply_toggle_remember_monitor_dpi(&mut sess, &mut pref, false);
        assert!(!pref.remember_monitor_dpi);
        assert!(pref.monitor_dpi.is_empty());
        assert_eq!(sess.get("m1"), Some(&150));
        assert_eq!(sess.get("m2"), Some(&125));
        assert_eq!(sess.get("m3"), Some(&175));

        // Restore (0) clears both session and persisted DPI.
        apply_toggle_remember_monitor_dpi(&mut sess, &mut pref, true);
        apply_set_monitor_dpi(&mut sess, &mut pref, "m1", 0);
        assert_eq!(sess.get("m1"), None);
        assert_eq!(pref.monitor_dpi.get("m1"), None);
    }

    #[test]
    fn vdisplay_memory_tracks_ownership_and_preserves_unrestored_slots() {
        let s1 = VdisplaySpec { width: 2560, height: 1440, hz: 120, dpi_percent: 125 };
        let s2 = VdisplaySpec { width: 1920, height: 1080, hz: 60, dpi_percent: 100 };
        let s3 = VdisplaySpec { width: 1280, height: 720, hz: 60, dpi_percent: 100 };

        // Partial restore (slots 0 and 2 alive, slot 1 missing) must not shrink remembered list.
        let mut owned = Vec::new();
        let mut remembered = vec![s1, s2, s3];
        let changed = apply_vdisplay_memory_event(
            &mut owned,
            &mut remembered,
            true,
            VdisplayMemoryEvent::Snapshot(vec![
                VdisplayMemoryEntry { id: "id-1".into(), spec: s1, saved_index: Some(0) },
                VdisplayMemoryEntry { id: "id-3".into(), spec: s3, saved_index: Some(2) },
            ]),
        );
        assert!(!changed);
        assert_eq!(remembered, vec![s1, s2, s3]);

        // Three desired, two restored; an extra live output is not a third restored slot.
        owned.push(VdisplayMemoryEntry { id: "extra".into(), spec: s2, saved_index: None });
        assert_eq!(
            (remembered.len(), owned.iter().filter(|e| e.saved_index.is_some()).count(), owned.len()),
            (3, 2, 3)
        );
        assert!(!apply_vdisplay_memory_event(
            &mut owned,
            &mut remembered,
            true,
            VdisplayMemoryEvent::Closed { id: "extra".into() },
        ));
        assert_eq!(remembered, vec![s1, s2, s3]);

        // Manual close of slot 0 removes only slot 0 and shifts slot 2 -> 1, keeping unrestored s2.
        let changed = apply_vdisplay_memory_event(
            &mut owned,
            &mut remembered,
            true,
            VdisplayMemoryEvent::Closed { id: "id-1".into() },
        );
        assert!(changed);
        assert_eq!(remembered, vec![s2, s3]);
        assert_eq!(owned.len(), 1);
        assert_eq!(owned[0].saved_index, Some(1));

        // Created appends when remember is ON.
        let changed = apply_vdisplay_memory_event(
            &mut owned,
            &mut remembered,
            true,
            VdisplayMemoryEvent::Created { id: "id-4".into(), spec: s1 },
        );
        assert!(changed);
        assert_eq!(remembered, vec![s2, s3, s1]);
        assert_eq!(owned[1].saved_index, Some(2));

        // Manually recreating missing slot 0 binds the new ID without counting another display.
        assert!(!apply_vdisplay_memory_event(
            &mut owned,
            &mut remembered,
            true,
            VdisplayMemoryEvent::Created { id: "recreated".into(), spec: VdisplaySpec { dpi_percent: 125, ..s2 } },
        ));
        assert_eq!(owned.last().unwrap().saved_index, Some(0));
        assert_eq!(remembered, vec![s2, s3, s1]);
        assert!(apply_vdisplay_memory_event(
            &mut owned,
            &mut remembered,
            true,
            VdisplayMemoryEvent::Closed { id: "recreated".into() },
        ));
        assert_eq!(remembered, vec![s3, s1]);

        // Turning remember ON mid-session snapshots currently owned displays.
        let mut remembered2 = Vec::new();
        apply_toggle_remember_vdisplays(&mut owned, &mut remembered2, true);
        assert_eq!(remembered2, vec![s3, s1]);
        assert_eq!(owned[0].saved_index, Some(0));
        assert_eq!(owned[1].saved_index, Some(1));
    }
}
