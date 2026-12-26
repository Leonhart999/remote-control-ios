use super::*;
use Modifier::{Alt, Ctrl, Meta, Shift};
use std::num::NonZeroU32;

#[test]
fn preedit_never_becomes_text_a_chord_or_enter() {
    let mut ime = MorphIme::default();
    let editor = ime.transition(ImeIntent::OpenDirect);
    for modified in [false, true] {
        for preview in ["n", "ni", "nih", "nihao"] {
            assert_eq!(
                ime.edit(editor, ImeEdit::Preedit(preview), modified),
                ImeEffect::None
            );
        }
        assert_eq!(ime.edit(editor, ImeEdit::Enter, modified), ImeEffect::None);
        assert_eq!(
            ime.edit(editor, ImeEdit::Backspace, modified),
            ImeEffect::None
        );
        assert_eq!(
            ime.edit(editor, ImeEdit::CancelComposition, modified),
            ImeEffect::None
        );
        assert_eq!(
            ime.edit(editor, ImeEdit::Commit(""), modified),
            ImeEffect::None
        );
    }
    ime.edit(editor, ImeEdit::Preedit("nihao"), false);
    assert_eq!(
        ime.edit(editor, ImeEdit::Commit("你好"), false),
        ImeEffect::Text {
            text: "你好",
            enter: false
        }
    );
    assert_eq!(
        ime.edit(editor, ImeEdit::Commit("c"), true),
        ImeEffect::ChordText("c")
    );
    assert_eq!(
        ime.edit(editor, ImeEdit::Backspace, false),
        ImeEffect::Backspace
    );
    assert_eq!(ime.edit(editor, ImeEdit::Enter, false), ImeEffect::Enter);
}

#[test]
fn committed_runs_send_tab_and_soft_newline_without_submitting_draft() {
    use std::cell::RefCell;
    let render = |s, enter, shift| {
        let trace = RefCell::new(Vec::new());
        assert!(send_committed(s,enter,shift,
            |t| { trace.borrow_mut().push(t.to_owned()); true },
            |scan,down| { trace.borrow_mut().push(format!("{scan:x}{}",if down {'+'} else {'-'})); true }));
        trace.into_inner()
    };
    let mut ime = MorphIme::default();
    let direct = ime.transition(ImeIntent::OpenDirect);
    let draft = "中文\r\nβ\tZ\n\r\n";
    let ImeEffect::Text {text,enter} = ime.edit(direct,ImeEdit::Commit(draft),false) else { panic!() };
    let expected = ["中文","2a+","1c+","1c-","2a-","β","f+","f-","Z"];
    assert_eq!(render(text,enter,false),expected);
    let editor = ime.transition(ImeIntent::FocusDraft);
    let ImeEffect::Text {text,enter} = ime.edit(editor,ImeEdit::SendDraft{committed:draft,enter:false},false) else { panic!() };
    assert_eq!(render(text,enter,false),expected);
    assert_eq!(render("a\nb",false,true),["a","1c+","1c-","b"]);
    assert_eq!(render("a\nb",true,false),["a","1c+","1c-","b","1c+","1c-"]);
    assert!(render("\r\n",false,false).is_empty());
}

#[test]
fn modes_isolate_edits_and_reject_stale_callbacks() {
    let mut ime = MorphIme::default();
    let direct = ime.transition(ImeIntent::ToggleDirect);
    ime.edit(direct, ImeEdit::Preedit("ma"), true);
    let draft = ime.transition(ImeIntent::FocusDraft);
    assert_eq!(
        ime.edit(direct, ImeEdit::Commit("吗"), false),
        ImeEffect::None
    );
    assert_eq!(
        ime.edit(draft, ImeEdit::Commit("吗"), true),
        ImeEffect::None
    );
    let send = || ImeEdit::SendDraft {
        committed: "草稿",
        enter: true,
    };
    ime.edit(draft, ImeEdit::Preedit("g"), false);
    assert_eq!(ime.edit(draft, send(), false), ImeEffect::None);
    ime.edit(draft, ImeEdit::Commit("稿"), false);
    assert_eq!(
        ime.edit(draft, send(), false),
        ImeEffect::Text {
            text: "草稿",
            enter: true
        }
    );
    let new = ime.transition(ImeIntent::ToggleDirect);
    assert_eq!(ime.mode(), MorphImeMode::Direct);
    assert_eq!(ime.edit(new, send(), false), ImeEffect::None);
    assert_eq!(
        ime.edit(direct, ImeEdit::Commit("old"), true),
        ImeEffect::None
    );
    let hidden = ime.transition(ImeIntent::ToggleDirect);
    assert_eq!(ime.mode(), MorphImeMode::None);
    assert_eq!(ime.edit(hidden, ImeEdit::Enter, false), ImeEffect::None);
}

fn tap(m: &mut ModifierLatch, k: Modifier, t: u64) -> Vec<ModifierEdge> {
    let id = m.press(k, t);
    m.release(k, id, t, false)
}

#[test]
fn one_shots_wrap_once_in_reverse_and_locked_survives_repeats() {
    let mut m = ModifierLatch::new(380, false);
    assert!(tap(&mut m, Ctrl, 0).is_empty());
    assert_eq!(tap(&mut m, Ctrl, 380), [ModifierEdge(Ctrl, true)]);
    for k in [Alt, Shift] {
        assert!(tap(&mut m, k, 400).is_empty());
    }
    assert!(m.begin_chord(false).is_empty()); // pointer: don't consume a one-shot
    assert_eq!(
        m.begin_chord(true),
        [ModifierEdge(Alt, true), ModifierEdge(Shift, true)]
    );
    assert!(m.begin_chord(true).is_empty());
    assert_eq!(
        m.end_chord(),
        [ModifierEdge(Shift, false), ModifierEdge(Alt, false)]
    );
    assert!(m.end_chord().is_empty());
    assert_eq!(m.state(Ctrl), ModifierState::Locked);
    assert_eq!(tap(&mut m, Ctrl, 450), [ModifierEdge(Ctrl, false)]);
    assert!(!m.any_active());
}

#[test]
fn accessibility_lock_does_not_duplicate_down_or_drop_on_chord_end() {
    let mut m = ModifierLatch::new(380, false);
    assert_eq!(m.lock(Shift), [ModifierEdge(Shift, true)]);
    assert!(m.lock(Shift).is_empty());
    assert!(m.wire_down(Shift));
    assert!(m.begin_chord(true).is_empty());
    assert!(m.end_chord().is_empty());
    assert_eq!(m.release_all(), [ModifierEdge(Shift, false)]);
    assert!(!m.wire_down(Shift));
}

#[test]
fn meta_hold_promotes_once_and_lone_tap_depends_on_layout() {
    let mut pc = ModifierLatch::new(380, true);
    let id = pc.press(Meta, 10);
    assert_eq!(pc.begin_chord(false), [ModifierEdge(Meta, true)]);
    assert!(pc.begin_chord(true).is_empty());
    assert!(pc.end_chord().is_empty());
    assert_eq!(pc.release(Meta, id, 700, true), [ModifierEdge(Meta, false)]);
    assert_eq!(
        tap(&mut pc, Meta, 900),
        [ModifierEdge(Meta, true), ModifierEdge(Meta, false)]
    );
    let mut mac = ModifierLatch::new(380, false);
    assert!(tap(&mut mac, Meta, 0).is_empty());
    assert_eq!(mac.state(Meta), ModifierState::Armed);
    assert!(tap(&mut mac, Meta, 381).is_empty());
    assert_eq!(mac.state(Meta), ModifierState::Off);
}

#[test]
fn long_hold_cancel_and_stale_lift_do_not_arm() {
    let mut m = ModifierLatch::new(380, true);
    for key in [Ctrl, Meta] {
        let id = m.press(key, 0);
        assert!(m.release(key, id, 380, false).is_empty());
        assert_eq!(m.state(key), ModifierState::Off);
    }
    let old = m.press(Alt, 0);
    assert_eq!(m.begin_chord(true), [ModifierEdge(Alt, true)]);
    assert_eq!(m.release_all(), [ModifierEdge(Alt, false)]);
    let new = m.press(Alt, 100);
    assert!(m.release(Alt, old, 102, false).is_empty());
    assert!(m.any_active());
    assert!(m.release(Alt, new, 110, true).is_empty());
    assert!(!m.any_active());
}

const P: ImePoint = ImePoint { x: 0.4, y: 0.9 };
fn confirm(p: &mut AutoImePolicy, seq: u32) {
    assert!(p.confirm(p.interaction(), 500, P, || NonZeroU32::new(seq)));
}

#[test]
fn probe_is_current_timed_enabled_and_single_use() {
    let mut p = AutoImePolicy::default();
    confirm(&mut p, 1);
    confirm(&mut p, 2);
    assert_eq!(p.target(1, 8, 500, true, false), AutoImeAction::None);
    let owner = AutoImeOwner {
        field: 4,
        anchor: P,
        opened_bar: true,
    };
    assert_eq!(
        p.target(2, 4, 1500, true, false),
        AutoImeAction::Open(owner)
    );
    for (seq, t, enabled) in [(3, 499, true), (4, 1501, true), (5, 500, false)] {
        confirm(&mut p, seq);
        assert_eq!(p.target(seq, 0, t, enabled, true), AutoImeAction::None);
        assert_eq!(p.target(seq, 0, 500, true, true), AutoImeAction::None);
        assert_eq!(p.owner(), Some(owner));
    }
    confirm(&mut p, 6);
    assert_eq!(
        p.target(6, 9, 500, true, true),
        AutoImeAction::Open(AutoImeOwner { field: 9, ..owner })
    );
    confirm(&mut p, 7);
    assert_eq!(
        p.target(7, 0, 500, true, true),
        AutoImeAction::Close { close_bar: true }
    );
}

#[test]
fn manual_takeover_blocks_inflight_probe_without_closing_manual_bar() {
    let mut p = AutoImePolicy::default();
    let gesture = p.interaction();
    confirm(&mut p, 1);
    assert!(matches!(
        p.target(1, 7, 510, true, true),
        AutoImeAction::Open(_)
    ));
    confirm(&mut p, 2);
    p.manual_dismiss();
    assert!(!p.confirm(gesture, 520, P, || panic!("stale tap sent")));
    assert_eq!(p.target(2, 0, 520, true, true), AutoImeAction::None);
    p.reset(false);
    confirm(&mut p, 3);
    assert_eq!(p.target(3, 7, 510, true, true), AutoImeAction::None);
    confirm(&mut p, 4);
    p.target(0, 0, 505, false, true);
    assert_eq!(p.target(4, 7, 520, true, true), AutoImeAction::None);
    confirm(&mut p, 5);
    assert!(matches!(
        p.target(5, 7, 510, true, true),
        AutoImeAction::Open(_)
    ));
    confirm(&mut p, 6);
    assert_eq!(
        p.target(6, 0, 510, true, true),
        AutoImeAction::Close { close_bar: false }
    );
}

#[test]
fn lift_ignores_floating_keyboard_and_misses_outside_the_bar() {
    let bounds = ImeRect {
        left: 0.,
        top: 0.,
        right: 500.,
        bottom: 800.,
    };
    let docked = ImeRect {
        top: 570.,
        ..bounds
    };
    assert_eq!(bottom_occlusion(docked, bounds), 230.);
    assert_eq!(
        bottom_occlusion(
            ImeRect {
                right: 300.,
                ..docked
            },
            bounds
        ),
        0.
    );
    assert_eq!(
        bottom_occlusion(
            ImeRect {
                bottom: 790.,
                ..docked
            },
            bounds
        ),
        0.
    );
    let bar = ImeRect {
        left: 10.,
        top: 80.,
        right: 100.,
        bottom: 150.,
    };
    assert_eq!(ime_lift(ImePoint { x: 50., y: 990. }, 1000., 0., 500., 20., Some(bar)), -510.);
    assert_eq!(ime_lift(ImePoint { x: 50., y: 990. }, 1000., 0., 990., 20., None), -990.);
    let lift = |x, y| ime_lift(ImePoint { x, y }, 800., 50., 230., 20., Some(bar));
    assert_eq!(lift(250., 720.), -170.);
    assert_eq!(lift(250., 40.), 30.);
    assert_eq!(lift(250., 140.), 0.);
    assert_eq!(lift(60., 140.), 30.);
    assert_eq!(lift(60., 90.), -30.);
}
