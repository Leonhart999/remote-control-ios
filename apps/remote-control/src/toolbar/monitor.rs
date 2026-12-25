//! Display, virtual-display, More (`···`), and No-Display popup layouts and painting.

use windows::Win32::{
    Foundation::{POINT, RECT},
    Graphics::Gdi::HFONT,
};

use super::{mac_host, *};
use crate::{
    gdi::{Canvas, rect, rgb},
    i18n::{is_en, tr},
    proto::{
        MonitorDesc, VDISP_KIND_AUTO, VDISP_KIND_PERSISTENT, VDRIVER_FAILED, VDRIVER_INSTALLED,
        VDRIVER_INSTALLING, VDRIVER_NOT_INSTALLED, WindowDesc,
    },
    quality, theme,
    vdisplay::{
        MAX_HZ, MAX_LONG_SIDE, MAX_SHORT_SIDE, MAX_VIRTUAL_DISPLAYS, MIN_HZ, MIN_LONG_SIDE,
        MIN_SHORT_SIDE,
    },
    window,
};

#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum MonFont {
    Regular,
    Bold,
    Small,
    Tiny,
}

#[derive(Clone, Copy)]
pub(super) struct PopupFonts {
    pub(super) regular: HFONT,
    pub(super) bold: HFONT,
    pub(super) small: HFONT,
    pub(super) tiny: HFONT,
}

impl PopupFonts {
    pub(super) fn from_canvas(c: &mut Canvas, px: &dyn Fn(i32) -> i32) -> Self {
        Self {
            regular: c.font(px(13), false),
            bold: c.font_weight(px(14), 600),
            small: c.font(px(12), false),
            tiny: c.font(px(11), false),
        }
    }

    fn pick(self, mf: MonFont) -> HFONT {
        match mf {
            MonFont::Regular => self.regular,
            MonFont::Bold => self.bold,
            MonFont::Small => self.small,
            MonFont::Tiny => self.tiny,
        }
    }
}

/// A red error banner with a dismiss `×` button at the top of a popup menu.
pub(super) fn error_banner(
    elems: &mut Vec<MonElem>,
    px: &dyn Fn(i32) -> i32,
    pal: &Pal,
    pad: i32,
    w: i32,
    y: &mut i32,
    err: &str,
) {
    let bh = px(26);
    let dismiss_w = px(22);
    elems.push(MonElem::Fill {
        r: rect(pad + px(4), *y, w - pad - px(4), *y + bh),
        radius: px(8),
        fill: Some(pal.red_tint),
        outline: Some((pal.red, 1)),
    });
    elems.push(MonElem::Text {
        r: rect(pad + px(12), *y, w - pad - dismiss_w - px(6), *y + bh),
        text: err.into(),
        color: pal.red_fg,
        center: false,
        font: MonFont::Small,
    });
    elems.push(MonElem::Button {
        r: rect(w - pad - dismiss_w - px(4), *y + px(2), w - pad - px(6), *y + bh - px(2)),
        radius: px(6),
        text: "×".into(),
        action: MonAction::DismissErr,
        style: BtnStyle::Danger,
        active: false,
        disabled: false,
        font: MonFont::Small,
    });
    *y += bh + px(6);
}

/// `‹  title` back header at the top of a popup sub-view, followed by a separator line.
#[allow(clippy::too_many_arguments)]
pub(super) fn sub_header(
    elems: &mut Vec<MonElem>,
    px: &dyn Fn(i32) -> i32,
    pal: &Pal,
    pad: i32,
    w: i32,
    y: &mut i32,
    title: &str,
    back: MonAction,
) {
    let mh_h = px(26);
    let back_w = px(24);
    elems.push(MonElem::Button {
        r: rect(pad + px(4), *y + px(2), pad + px(4) + back_w, *y + mh_h - px(2)),
        radius: px(6),
        text: String::new(),
        action: back,
        style: BtnStyle::Row,
        active: false,
        disabled: false,
        font: MonFont::Bold,
    });
    elems.push(MonElem::Text {
        r: rect(pad + px(4), *y + px(1), pad + px(4) + back_w, *y + mh_h - px(3)),
        text: "‹".into(),
        color: pal.text,
        center: true,
        font: MonFont::Bold,
    });
    elems.push(MonElem::Text {
        r: rect(pad + px(4) + back_w + px(4), *y, w - pad - px(8), *y + mh_h),
        text: title.into(),
        color: pal.text,
        center: false,
        font: MonFont::Bold,
    });
    *y += mh_h + px(4);
    elems.push(MonElem::Line { l: pad + px(6), r: w - pad - px(6), y: *y });
    *y += px(8);
}

/// A small grey section heading inside a sub-view.
pub(super) fn section_heading(
    elems: &mut Vec<MonElem>,
    px: &dyn Fn(i32) -> i32,
    pal: &Pal,
    pad: i32,
    w: i32,
    y: &mut i32,
    title: &str,
) {
    elems.push(MonElem::Text {
        r: rect(pad + px(10), *y, w - pad - px(10), *y + px(16)),
        text: title.into(),
        color: pal.text3,
        center: false,
        font: MonFont::Tiny,
    });
    *y += px(20);
}

/// `label ……… [keys]`, with the keycap pill aligned to the right.
#[allow(clippy::too_many_arguments)]
pub(super) fn key_row(
    c: &Canvas,
    f_xs: HFONT,
    elems: &mut Vec<MonElem>,
    px: &dyn Fn(i32) -> i32,
    pal: &Pal,
    pad: i32,
    w: i32,
    y: i32,
    rh: i32,
    label: &str,
    keys: &str,
) {
    let pill_h = px(20);
    let kw = c.text_width(keys, f_xs) + px(12);
    let kl = w - pad - px(8) - kw;
    let kt = y + (rh - pill_h) / 2;
    elems.push(MonElem::Text {
        r: rect(pad + px(10), y, kl - px(8), y + rh),
        text: label.into(),
        color: pal.text,
        center: false,
        font: MonFont::Small,
    });
    elems.push(MonElem::Fill {
        r: rect(kl, kt, kl + kw, kt + pill_h),
        radius: px(6),
        fill: Some(pal.hover),
        outline: None,
    });
    elems.push(MonElem::Text {
        r: rect(kl, kt, kl + kw, kt + pill_h),
        text: keys.into(),
        color: pal.text2,
        center: true,
        font: MonFont::Tiny,
    });
}

/// An on/off toggle switch aligned to `right` within a row of height `rh`.
pub(super) fn switch(
    elems: &mut Vec<MonElem>,
    px: &dyn Fn(i32) -> i32,
    _pal: &Pal,
    right: i32,
    y: i32,
    rh: i32,
    on: bool,
    disabled: bool,
) {
    let sw_w = px(28);
    let sw_h = px(16);
    let sw_l = right - sw_w;
    let sw_t = y + (rh - sw_h) / 2;
    elems.push(MonElem::Switch { r: rect(sw_l, sw_t, right, sw_t + sw_h), on, disabled });
}

/// Shared "Other displays' open windows (click to pull here)" section.
#[allow(clippy::too_many_arguments)]
pub(super) fn append_other_windows(
    c: &Canvas,
    fonts: PopupFonts,
    elems: &mut Vec<MonElem>,
    px: &dyn Fn(i32) -> i32,
    pal: &Pal,
    pad: i32,
    w: i32,
    y: &mut i32,
    look: &Look,
    names: &[String],
    is_detached: bool,
) {
    let other_wins: Vec<&WindowDesc> = if !is_detached && look.input && look.monitor_list.len() > 1 {
        look.windows
            .iter()
            .filter(|win| {
                let m = win.monitor as usize;
                m != look.monitor_idx && m < look.monitor_list.len() && !win.title.is_empty()
            })
            .take(6)
            .collect()
    } else {
        Vec::new()
    };
    if other_wins.is_empty() {
        return;
    }
    *y += px(4);
    elems.push(MonElem::Line { l: pad + px(6), r: w - pad - px(6), y: *y });
    *y += px(5);
    let wh_h = px(24);
    elems.push(MonElem::Text {
        r: rect(pad + px(8), *y, w - pad - px(8), *y + wh_h),
        text: tr("其他屏的窗口（点选拉到此屏）", "Other displays (click to pull here)").into(),
        color: pal.text3,
        center: false,
        font: MonFont::Small,
    });
    *y += wh_h;

    let icon_cx = pad + px(16);
    let text_l = pad + px(33);
    for win in other_wins {
        let rh = px(32);
        elems.push(MonElem::Button {
            r: rect(pad, *y, w - pad, *y + rh),
            radius: px(8),
            text: String::new(),
            action: MonAction::PullWindow(win.hwnd),
            style: BtnStyle::Row,
            active: false,
            disabled: false,
            font: MonFont::Regular,
        });
        elems.push(MonElem::ActionIcon {
            cx: icon_cx,
            cy: *y + rh / 2,
            kind: ActionIconKind::PullWindow,
            color: pal.link,
        });
        let src_name = names.get(win.monitor as usize).map(String::as_str).unwrap_or("");
        let pill_w = if src_name.is_empty() { 0 } else { c.text_width(src_name, fonts.tiny) + px(14) };
        let text_r = if pill_w > 0 {
            let th = px(18);
            let pl = w - pad - px(8) - pill_w;
            let pt = *y + (rh - th) / 2;
            elems.push(MonElem::Fill {
                r: rect(pl, pt, pl + pill_w, pt + th),
                radius: th / 2,
                fill: Some(pal.tag_host_bg),
                outline: None,
            });
            elems.push(MonElem::Text {
                r: rect(pl, pt, pl + pill_w, pt + th),
                text: src_name.into(),
                color: pal.text2,
                center: true,
                font: MonFont::Tiny,
            });
            pl - px(10)
        } else {
            w - pad - px(8)
        };
        let app = if win.app_name.is_empty() { win.title.as_str() } else { win.app_name.as_str() };
        let app_w = c.text_width(app, fonts.regular);
        let show_sub = !win.title.is_empty() && win.title != app;
        let app_r = if show_sub { (text_l + app_w + 2).min(text_r) } else { text_r };
        elems.push(MonElem::Text {
            r: rect(text_l, *y, app_r, *y + rh),
            text: app.into(),
            color: pal.text,
            center: false,
            font: MonFont::Regular,
        });
        if show_sub && app_r + px(24) < text_r {
            elems.push(MonElem::Text {
                r: rect(app_r + px(6), *y, text_r, *y + rh),
                text: win.title.clone(),
                color: pal.text2,
                center: false,
                font: MonFont::Small,
            });
        }
        *y += rh;
    }
}

/// Shared privacy screen & auto-lock card at the top of the `···` menu.
#[allow(clippy::too_many_arguments)]
pub(super) fn append_privacy_card(
    c: &Canvas,
    fonts: PopupFonts,
    elems: &mut Vec<MonElem>,
    px: &dyn Fn(i32) -> i32,
    pal: &Pal,
    pad: i32,
    w: i32,
    y: &mut i32,
    look: &Look,
    sub_on: &str,
    sub_off: &str,
    auto_label: &str,
    lock_off_label: &str,
) {
    let pv_top_h = px(48);
    let sw_row_h = px(32);
    let pv_h = pv_top_h + if look.privacy_allowed { sw_row_h * 2 } else { 0 };
    let btn_txt = match look.privacy_pending {
        Some(true) => tr("开启中…", "Turning on…"),
        Some(false) => tr("关闭中…", "Turning off…"),
        None if look.privacy_screen => tr("关闭", "Turn off"),
        None => tr("开启", "Turn on"),
    };
    let btn_w = c.text_width(btn_txt, fonts.tiny) + px(22);
    let btn_h = px(24);
    let btn_l = w - pad - px(12) - btn_w;
    let btn_t = *y + (pv_top_h - btn_h) / 2;
    elems.push(MonElem::Fill {
        r: rect(pad + px(4), *y, w - pad - px(4), *y + pv_h),
        radius: px(10),
        fill: Some(pal.hover),
        outline: Some((pal.sep, 1)),
    });
    let title_l = if look.privacy_screen {
        elems.push(MonElem::StatusDot {
            cx: pad + px(16),
            cy: *y + px(15),
            r: px(3).max(3),
            color: pal.green,
        });
        pad + px(25)
    } else {
        pad + px(12)
    };
    elems.push(MonElem::Text {
        r: rect(title_l, *y + px(6), btn_l - px(8), *y + px(24)),
        text: if look.privacy_screen { tr("隐私屏已开启", "Privacy screen on") } else { tr("隐私屏", "Privacy screen") }.into(),
        color: if look.privacy_screen || look.privacy_allowed { pal.text } else { pal.text2 },
        center: false,
        font: MonFont::Bold,
    });
    let pv_sub = if !look.privacy_allowed {
        tr("仅「我的设备」免确认连接可用", "Available for My Devices only")
    } else if look.privacy_screen {
        sub_on
    } else {
        sub_off
    };
    elems.push(MonElem::Text {
        r: rect(pad + px(12), *y + px(25), btn_l - px(8), *y + px(42)),
        text: pv_sub.into(),
        color: pal.text2,
        center: false,
        font: MonFont::Tiny,
    });
    elems.push(MonElem::Button {
        r: rect(btn_l, btn_t, btn_l + btn_w, btn_t + btn_h),
        radius: btn_h / 2,
        text: btn_txt.into(),
        action: MonAction::TogglePrivacy,
        style: BtnStyle::Chip,
        active: !look.privacy_screen && look.privacy_allowed && look.privacy_pending.is_none(),
        disabled: !look.privacy_allowed || look.privacy_pending.is_some(),
        font: MonFont::Tiny,
    });
    if look.privacy_allowed {
        let sw_r = w - pad - px(12);
        let sw_l = sw_r - px(28);
        let rows = [
            (MonAction::ToggleAutoPrivacy, auto_label, look.privacy_auto, false),
            (
                MonAction::ToggleLockOnDisconnect,
                if look.privacy_screen {
                    tr("断开后自动锁屏 · 已强制", "Auto-lock on disconnect · Required")
                } else {
                    lock_off_label
                },
                look.privacy_screen || look.lock_on_disconnect,
                look.privacy_screen,
            ),
        ];
        let mut ry = *y + pv_top_h;
        for (action, label, on, disabled) in rows {
            elems.push(MonElem::Line { l: pad + px(12), r: w - pad - px(12), y: ry });
            elems.push(MonElem::Button {
                r: rect(pad + px(4), ry, w - pad - px(4), ry + sw_row_h),
                radius: px(6),
                text: String::new(),
                action,
                style: BtnStyle::Row,
                active: false,
                disabled,
                font: MonFont::Tiny,
            });
            elems.push(MonElem::Text {
                r: rect(pad + px(12), ry + px(4), sw_l - px(8), ry + sw_row_h - px(4)),
                text: label.into(),
                color: if disabled { pal.text3 } else { pal.text },
                center: false,
                font: MonFont::Small,
            });
            switch(elems, px, pal, sw_r, ry, sw_row_h, on, disabled);
            ry += sw_row_h;
        }
    }
    *y += pv_h + px(6);
    elems.push(MonElem::Line { l: pad + px(6), r: w - pad - px(6), y: *y });
    *y += px(4);
}

pub(super) struct MoreRow<'a> {
    pub(super) icon: ActionIconKind,
    pub(super) icon_color: Option<u32>,
    pub(super) title: &'a str,
    pub(super) subtitle: Option<(&'a str, Option<u32>)>,
    pub(super) hint: Option<&'a str>,
    pub(super) chevron: bool,
    pub(super) checked: bool,
    pub(super) action: MonAction,
}

impl<'a> MoreRow<'a> {
    pub(super) fn simple(
        icon: ActionIconKind,
        title: &'a str,
        hint: Option<&'a str>,
        action: MonAction,
    ) -> Self {
        Self { icon, icon_color: None, title, subtitle: None, hint, chevron: false, checked: false, action }
    }
}

pub(super) fn input_preference_rows<'a>(items: &mut Vec<MoreRow<'a>>, look: &Look) {
    if look.host_mac {
        items.push(MoreRow {
            icon: ActionIconKind::SendSas,
            icon_color: None,
            title: tr("交换 Ctrl 与 Win", "Swap Ctrl & Win"),
            subtitle: Some((tr("控制 Mac 设备时", "When controlling a Mac"), None)),
            hint: None,
            chevron: false,
            checked: look.swap_ctrl_cmd,
            action: MonAction::ToggleSwapCtrlCmd,
        });
    }
    items.push(MoreRow {
        icon: ActionIconKind::ScrollArrows,
        icon_color: None,
        title: tr("反转滚轮方向", "Invert scroll direction"),
        subtitle: Some((tr("上下和左右", "Vertical and horizontal"), None)),
        hint: None,
        chevron: false,
        checked: look.invert_scroll,
        action: MonAction::ToggleInvertScroll,
    });
}

pub(super) fn more_row_width(c: &Canvas, fonts: PopupFonts, px: &dyn Fn(i32) -> i32, pad: i32, row: &MoreRow<'_>) -> i32 {
    let title_w = c.text_width(row.title, fonts.regular);
    let sub_w = row.subtitle.map_or(0, |(s, _)| c.text_width(s, fonts.tiny));
    let label_w = title_w.max(sub_w);
    let mut right_w = 0;
    if let Some(h) = row.hint {
        right_w += px(14) + c.text_width(h, fonts.tiny);
    }
    if row.chevron {
        right_w += px(14);
    } else if row.checked {
        right_w += px(18);
    }
    pad * 2 + px(36) + label_w + right_w + px(14)
}

/// Shared action rows in the `···` menu (single-line or two-line Mac-style rows).
#[allow(clippy::too_many_arguments)]
pub(super) fn append_more_rows(
    c: &Canvas,
    fonts: PopupFonts,
    elems: &mut Vec<MonElem>,
    px: &dyn Fn(i32) -> i32,
    pal: &Pal,
    pad: i32,
    w: i32,
    y: &mut i32,
    items: Vec<MoreRow<'_>>,
) {
    for row in items {
        let two_line = row.subtitle.is_some();
        let rh = if two_line { px(44) } else { px(30) };
        elems.push(MonElem::Button {
            r: rect(pad, *y, w - pad, *y + rh),
            radius: px(8),
            text: String::new(),
            action: row.action,
            style: BtnStyle::Row,
            active: false,
            disabled: false,
            font: MonFont::Regular,
        });
        elems.push(MonElem::ActionIcon {
            cx: pad + px(16),
            cy: *y + rh / 2,
            kind: row.icon,
            color: row.icon_color.unwrap_or(pal.text2),
        });

        let mut right_r = w - pad - px(10);
        if row.chevron {
            elems.push(MonElem::ActionIcon {
                cx: right_r - px(4),
                cy: *y + rh / 2,
                kind: ActionIconKind::Chevron,
                color: pal.text3,
            });
            right_r -= px(14);
        } else if row.checked {
            elems.push(MonElem::ActionIcon {
                cx: right_r - px(5),
                cy: *y + rh / 2,
                kind: ActionIconKind::Checkmark,
                color: pal.text,
            });
            right_r -= px(18);
        }
        if let Some(h) = row.hint {
            let hw = c.text_width(h, fonts.tiny);
            elems.push(MonElem::Text {
                r: rect(right_r - hw - 2, *y, right_r, *y + rh),
                text: h.into(),
                color: pal.text3,
                center: false,
                font: MonFont::Tiny,
            });
            right_r -= hw + px(10);
        }

        if let Some((sub, sub_col)) = row.subtitle {
            elems.push(MonElem::Text {
                r: rect(pad + px(34), *y + px(5), right_r, *y + px(23)),
                text: row.title.into(),
                color: pal.text,
                center: false,
                font: MonFont::Regular,
            });
            elems.push(MonElem::Text {
                r: rect(pad + px(34), *y + px(23), right_r, *y + px(39)),
                text: sub.into(),
                color: sub_col.unwrap_or(pal.text3),
                center: false,
                font: MonFont::Tiny,
            });
        } else {
            elems.push(MonElem::Text {
                r: rect(pad + px(34), *y, right_r, *y + rh),
                text: row.title.into(),
                color: pal.text,
                center: false,
                font: MonFont::Regular,
            });
        }
        *y += rh;
    }
}

pub(super) fn append_more_divider(elems: &mut Vec<MonElem>, px: &dyn Fn(i32) -> i32, pad: i32, w: i32, y: &mut i32) {
    *y += px(4);
    elems.push(MonElem::Line { l: pad + px(10), r: w - pad - px(10), y: *y });
    *y += px(5);
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum BtnStyle {
    Row,
    Chip,
    Ghost,
    SubtleIcon,
    Primary,
    Danger,
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum ActionIconKind {
    Popout,
    PullWindow,
    Privacy,
    GameMouse,
    ScrollArrows,
    Chevron,
    Checkmark,
    SendSas,
    Terminal,
    Guide,
    /// Mac host: Force Quit.
    ForceQuit,
    // Mac-parity menu icons
    Key,
    Command,
    ShieldPlus,
    Lock,
    ShieldHalf,
    HelpCircle,
    Display,
    VirtualDisplay,
    Viewfinder,
    Pin,
    TextFormat,
    Route,
    Moon,
    Overlay,
    Unlock,
    Keyboard,
    Laptop,
    DownloadCircle,
    SpeakerSlash,
    Gauge,
    Sparkles,
    Speaker,
    Waveform,
    PlusCircle,
    Trash,
}

pub(super) enum MonElem {
    Fill { r: RECT, radius: i32, fill: Option<u32>, outline: Option<(u32, i32)> },
    Switch { r: RECT, on: bool, disabled: bool },
    StatusDot { cx: i32, cy: i32, r: i32, color: u32 },
    Radio { cx: i32, cy: i32, r: i32, active: bool, disabled: bool },
    PlusIcon { cx: i32, cy: i32, half: i32, color: u32 },
    ActionIcon { cx: i32, cy: i32, kind: ActionIconKind, color: u32 },
    Line { l: i32, r: i32, y: i32 },
    Text { r: RECT, text: String, color: u32, center: bool, font: MonFont },
    Button {
        r: RECT,
        radius: i32,
        text: String,
        action: MonAction,
        style: BtnStyle,
        active: bool,
        disabled: bool,
        font: MonFont,
    },
    Input { r: RECT, text: String, field: CreateField },
}

pub(super) struct MonLayout {
    pub(super) size: (i32, i32),
    pub(super) radius: i32,
    pub(super) elems: Vec<MonElem>,
}

pub(super) fn sync_mon_pref(st: &mut State) {
    let Some(dev) = quality::current_device_id() else { return };
    if st.mon_synced_dev == dev {
        return;
    }
    st.mon_synced_dev = dev.clone();
    let pref = quality::vdisp_pref(&dev);
    st.mon_preset = if pref.auto_mode { MonPreset::Follow } else { MonPreset::Custom };
    st.mon_w_buf = pref.custom_w.to_string();
    st.mon_h_buf = pref.custom_h.to_string();
    st.mon_hz_buf = pref.custom_hz.to_string();
}

pub(super) fn validate_mon_draft(st: &State) -> Option<String> {
    if st.mon_preset == MonPreset::Follow {
        return None;
    }
    let w = st.mon_w_buf.trim().parse::<u16>().ok();
    let h = st.mon_h_buf.trim().parse::<u16>().ok();
    let hz = st.mon_hz_buf.trim().parse::<u16>().ok();
    let res_ok = matches!((w, h), (Some(w), Some(h)) if {
        let (long, short) = if w >= h { (w, h) } else { (h, w) };
        (MIN_LONG_SIDE..=MAX_LONG_SIDE).contains(&long) && (MIN_SHORT_SIDE..=MAX_SHORT_SIDE).contains(&short)
    });
    if !res_ok {
        return Some(
            tr(
                "分辨率范围：1280×720 到 3840×2160（横竖都可以）",
                "Resolution: 1280×720 to 3840×2160 (landscape or portrait)",
            )
            .into(),
        );
    }
    if !matches!(hz, Some(v) if (MIN_HZ..=MAX_HZ).contains(&v)) {
        return Some(tr("刷新率范围：60 到 240 Hz", "Refresh rate: 60 to 240 Hz").into());
    }
    None
}

#[allow(clippy::too_many_arguments)]
fn append_vd_create_panel(
    c: &Canvas,
    f_sm: HFONT,
    f_xs: HFONT,
    px: &dyn Fn(i32) -> i32,
    st: &State,
    pal: &Pal,
    w: i32,
    pad_x: i32,
    y: &mut i32,
    cancel_action: MonAction,
    elems: &mut Vec<MonElem>,
) {
    let row_l = pad_x + px(6);
    let lb_w = px(50);
    let lb_r = row_l + lb_w;
    let val_l = lb_r + px(6);
    let val_r = w - pad_x - px(6);
    let ch = px(26);
    let chip_r = ch / 2;

    // Row 1: 规格 (自动 + 分辨率·刷新率 | 自定义)
    *y += px(4);
    elems.push(MonElem::Text {
        r: rect(row_l, *y, lb_r, *y + ch),
        text: tr("规格", "Spec").into(),
        color: pal.text2,
        center: false,
        font: MonFont::Small,
    });
    let follow = quality::follow_vdisplay_spec();
    let auto_lbl = tr("自动", "Auto");
    let auto_spec = format!("{}×{} · {}Hz", follow.width, follow.height, follow.hz);
    let auto_lbl_w = c.text_width(auto_lbl, f_sm);
    let auto_spec_w = c.text_width(&auto_spec, f_xs);
    let auto_w = px(11) + auto_lbl_w + px(5) + auto_spec_w + px(11);
    let follow_on = st.mon_preset == MonPreset::Follow;
    elems.push(MonElem::Button {
        r: rect(val_l, *y, val_l + auto_w, *y + ch),
        radius: chip_r,
        text: String::new(),
        action: MonAction::SetPreset(MonPreset::Follow),
        style: BtnStyle::Chip,
        active: follow_on,
        disabled: false,
        font: MonFont::Small,
    });
    elems.push(MonElem::Text {
        r: rect(val_l + px(11), *y, val_l + px(11) + auto_lbl_w + 2, *y + ch),
        text: auto_lbl.into(),
        color: if follow_on { pal.chip_on_fg } else { pal.text },
        center: false,
        font: MonFont::Small,
    });
    elems.push(MonElem::Text {
        r: rect(val_l + px(11) + auto_lbl_w + px(5), *y, val_l + auto_w - px(8), *y + ch),
        text: auto_spec,
        color: if follow_on { pal.chip_on_sub } else { pal.text2 },
        center: false,
        font: MonFont::Tiny,
    });

    let cust_lbl = tr("自定义", "Custom");
    let cust_w = c.text_width(cust_lbl, f_sm) + px(20);
    let cx = val_l + auto_w + px(6);
    elems.push(MonElem::Button {
        r: rect(cx, *y, cx + cust_w, *y + ch),
        radius: chip_r,
        text: cust_lbl.into(),
        action: MonAction::SetPreset(MonPreset::Custom),
        style: BtnStyle::Chip,
        active: !follow_on,
        disabled: false,
        font: MonFont::Small,
    });
    *y += ch + px(4);

    if !follow_on {
        let cur_w = st.mon_w_buf.trim().parse::<u16>().ok();
        let cur_h = st.mon_h_buf.trim().parse::<u16>().ok();
        let cur_hz = st.mon_hz_buf.trim().parse::<u16>().ok();

        // Row 2: 分辨率 presets
        *y += px(4);
        elems.push(MonElem::Text {
            r: rect(row_l, *y, lb_r, *y + ch),
            text: tr("分辨率", "Size").into(),
            color: pal.text2,
            center: false,
            font: MonFont::Small,
        });
        let res_presets: [(u16, u16); 5] = [
            (1280, 720),
            (1920, 1080),
            (2560, 1440),
            (2560, 1600),
            (3840, 2160),
        ];
        let mut rx = val_l;
        for (pw, ph) in res_presets {
            let lbl = format!("{pw}×{ph}");
            let cw = c.text_width(&lbl, f_sm) + px(20);
            if rx > val_l && rx + cw > val_r {
                rx = val_l;
                *y += ch + px(5);
            }
            elems.push(MonElem::Button {
                r: rect(rx, *y, rx + cw, *y + ch),
                radius: chip_r,
                text: lbl,
                action: MonAction::PickRes(pw, ph),
                style: BtnStyle::Chip,
                active: cur_w == Some(pw) && cur_h == Some(ph),
                disabled: false,
                font: MonFont::Small,
            });
            rx += cw + px(5);
        }
        *y += ch + px(5);

        // Row 3: [W] × [H]
        *y += px(4);
        let nw = px(64);
        let xw = px(18);
        elems.push(MonElem::Input {
            r: rect(val_l, *y, val_l + nw, *y + ch),
            text: st.mon_w_buf.clone(),
            field: CreateField::Width,
        });
        elems.push(MonElem::Text {
            r: rect(val_l + nw, *y, val_l + nw + xw, *y + ch),
            text: "×".into(),
            color: pal.text2,
            center: true,
            font: MonFont::Small,
        });
        elems.push(MonElem::Input {
            r: rect(val_l + nw + xw, *y, val_l + nw * 2 + xw, *y + ch),
            text: st.mon_h_buf.clone(),
            field: CreateField::Height,
        });
        *y += ch + px(4);

        // Row 4: 刷新率 presets
        *y += px(4);
        elems.push(MonElem::Text {
            r: rect(row_l, *y, lb_r, *y + ch),
            text: tr("刷新率", "Refresh").into(),
            color: pal.text2,
            center: false,
            font: MonFont::Small,
        });
        let hz_presets: [u16; 5] = [60, 120, 144, 165, 240];
        let mut hx = val_l;
        for hz in hz_presets {
            let lbl = hz.to_string();
            let cw = c.text_width(&lbl, f_sm) + px(20);
            if hx > val_l && hx + cw > val_r {
                hx = val_l;
                *y += ch + px(5);
            }
            elems.push(MonElem::Button {
                r: rect(hx, *y, hx + cw, *y + ch),
                radius: chip_r,
                text: lbl,
                action: MonAction::PickHz(hz),
                style: BtnStyle::Chip,
                active: cur_hz == Some(hz),
                disabled: false,
                font: MonFont::Small,
            });
            hx += cw + px(5);
        }
        *y += ch + px(5);

        // Row 5: [Hz] Hz
        *y += px(4);
        elems.push(MonElem::Input {
            r: rect(val_l, *y, val_l + nw, *y + ch),
            text: st.mon_hz_buf.clone(),
            field: CreateField::Hz,
        });
        elems.push(MonElem::Text {
            r: rect(val_l + nw + px(6), *y, val_l + nw + px(28), *y + ch),
            text: "Hz".into(),
            color: pal.text2,
            center: false,
            font: MonFont::Small,
        });
        *y += ch + px(4);

        // Row 6: live validation error
        if let Some(err) = validate_mon_draft(st) {
            elems.push(MonElem::Text {
                r: rect(val_l, *y, val_r, *y + px(16)),
                text: err,
                color: pal.red_fg,
                center: false,
                font: MonFont::Tiny,
            });
        }
        *y += px(16);
    }

    // Bottom button row
    let form_err = validate_mon_draft(st);
    *y += px(8);
    let bh = px(28);
    let cancel_txt = tr("取消", "Cancel");
    let create_txt = tr("创建", "Create");
    let cancel_w = c.text_width(cancel_txt, f_sm) + px(24);
    let create_w = c.text_width(create_txt, f_sm) + px(28);
    let foot_r = val_r - cancel_w - px(8) - create_w - px(8);
    elems.push(MonElem::Text {
        r: rect(row_l, *y, foot_r, *y + bh),
        text: tr("断开 2 分钟后删除", "Removed 2 min after disconnect").into(),
        color: pal.text3,
        center: false,
        font: MonFont::Tiny,
    });
    elems.push(MonElem::Button {
        r: rect(val_r - create_w - px(8) - cancel_w, *y, val_r - create_w - px(8), *y + bh),
        radius: bh / 2,
        text: cancel_txt.into(),
        action: cancel_action,
        style: BtnStyle::Ghost,
        active: false,
        disabled: false,
        font: MonFont::Small,
    });
    elems.push(MonElem::Button {
        r: rect(val_r - create_w, *y, val_r, *y + bh),
        radius: bh / 2,
        text: create_txt.into(),
        action: MonAction::CreateSubmit,
        style: BtnStyle::Primary,
        active: false,
        disabled: form_err.is_some(),
        font: MonFont::Small,
    });
    *y += bh + px(2);
}

// Preserve ordinary selection on peers with no stable IDs. If a display was
// unplugged or reordered since painting the menu, never use another one's index.
pub(super) fn resolve_monitor_row(list: &[MonitorDesc], old_index: usize, id: &str) -> Option<usize> {
    if list.get(old_index).is_some_and(|m| m.id == id) {
        return Some(old_index);
    }
    if id.is_empty() {
        return None;
    }
    list.iter().position(|m| m.id == id)
}

#[allow(dead_code)]
pub(super) fn monitor_menu_layout(px: &dyn Fn(i32) -> i32, st: &State, look: &Look, pal: &Pal) -> MonLayout {
    let mut c = Canvas::offscreen(1, 1, rgb(pal.pop_bg));
    let fonts = PopupFonts::from_canvas(&mut c, px);
    monitor_menu_layout_with_dc(&c, fonts, px, st, look, pal)
}

pub(super) fn monitor_menu_layout_with_dc(
    c: &Canvas,
    fonts: PopupFonts,
    px: &dyn Fn(i32) -> i32,
    st: &State,
    look: &Look,
    pal: &Pal,
) -> MonLayout {
    let popouts_supported = !window::detached() && crate::view::can_detach_display();
    monitor_menu_layout_inner_with_dc(c, fonts, px, st, look, pal, popouts_supported)
}

#[allow(dead_code)]
pub(super) fn monitor_menu_layout_inner(
    px: &dyn Fn(i32) -> i32,
    st: &State,
    look: &Look,
    pal: &Pal,
    popouts_supported: bool,
) -> MonLayout {
    let mut c = Canvas::offscreen(1, 1, rgb(pal.pop_bg));
    let fonts = PopupFonts::from_canvas(&mut c, px);
    monitor_menu_layout_inner_with_dc(&c, fonts, px, st, look, pal, popouts_supported)
}

pub(super) fn monitor_menu_layout_inner_with_dc(
    c: &Canvas,
    fonts: PopupFonts,
    px: &dyn Fn(i32) -> i32,
    st: &State,
    look: &Look,
    pal: &Pal,
    popouts_supported: bool,
) -> MonLayout {
    let private = (look.privacy_screen && look.privacy_physical) || look.privacy_pending == Some(true);
    let (f, f_sm, f_xs) = (fonts.regular, fonts.small, fonts.tiny);
    let pad = px(8);
    let close_txt = tr("关闭", "Close");
    let closing_txt = tr("关闭中", "Closing");
    let protected_txt = tr("保护中", "Protected");
    let any_closing = !st.mon_closing.is_empty()
        && look.monitor_list.iter().any(|m| m.is_virtual && st.mon_closing.contains(&m.id));
    let mut close_w = c.text_width(close_txt, f_xs);
    if look.monitor_list.iter().any(|m| m.protected) {
        close_w = close_w.max(c.text_width(protected_txt, f_xs));
    }
    if any_closing {
        close_w = close_w.max(c.text_width(closing_txt, f_xs));
    }
    close_w += px(18);

    struct RowInfo {
        idx: usize,
        name: String,
        tag: Option<(&'static str, u32, u32)>,
        spec: String,
        is_virtual: bool,
        /// No window shows it yet, so it can be opened in one.
        detach: bool,
        /// A window for it was opened and is still connecting.
        opening: bool,
        /// Its window could not be opened a moment ago.
        failed: bool,
    }

    let is_detached = window::detached();
    let detach_w = px(26);
    let opening_txt = tr("正在打开…", "Opening…");
    let opening_w = c.text_width(opening_txt, f_xs) + px(18);
    let failed_txt = tr("没能打开", "Could not open");
    let failed_w = c.text_width(failed_txt, f_xs) + px(18);
    let has_close_col = !is_detached && look.input && look.monitor_list.iter().any(|m| m.is_virtual && m.kind != VDISP_KIND_PERSISTENT);
    let close_col = if has_close_col { close_w + px(8) } else { 0 };
    let (opening, failed) = if popouts_supported {
        let mut opening = window::opening_ids();
        opening.extend(crate::view::pending_popouts());
        (opening, window::failed_ids())
    } else {
        Default::default()
    };

    let mut rows: Vec<RowInfo> = Vec::new();
    let mut row_names: Vec<String> = Vec::new();
    let mut phys_n = 0usize;
    let mut virt_n = 0usize;
    let mut need_w = if is_detached { px(320) } else { px(376) };
    for (idx, mon) in look.monitor_list.iter().enumerate() {
        let (name, tag) = if mon.is_virtual {
            virt_n += 1;
            let name = if is_en() {
                format!("Virtual {virt_n}")
            } else {
                format!("虚拟屏 {virt_n}")
            };
            let tag = if mon.kind == VDISP_KIND_PERSISTENT {
                (tr("常驻", "Pinned"), pal.tag_host_bg, pal.tag_host_fg)
            } else if mon.kind == VDISP_KIND_AUTO || mon.protected {
                (tr("兜底", "Fallback"), pal.tag_auto_bg, pal.tag_auto_fg)
            } else {
                (tr("临时", "Temp"), pal.tag_temp_bg, pal.tag_temp_fg)
            };
            (name, Some(tag))
        } else {
            phys_n += 1;
            let name = if mon.primary {
                format!("{} {phys_n}", tr("主屏", "Primary"))
            } else {
                format!("{} {phys_n}", tr("屏幕", "Display"))
            };
            (name, None)
        };
        let mut spec = format!("{}×{} · {}Hz", mon.width, mon.height, mon.hz);
        if mon.dpi_percent != 0 { spec.push_str(&format!(" · {}%", mon.dpi_percent)); }
        let tag_w = tag.map_or(0, |(t, _, _)| px(6) + c.text_width(t, f_xs) + px(14));
        let is_opening = popouts_supported && opening.contains(&mon.id);
        let did_fail = popouts_supported && !is_opening && failed.contains(&mon.id);
        let detach = popouts_supported && look.privacy_pending != Some(false)
            && !mon.id.is_empty() && !is_opening && !did_fail
            && (!private || crate::view::private_target(mon, look.monitor_idx == idx));
        let detach_need = if detach {
            px(8) + detach_w
        } else if is_opening {
            px(8) + opening_w
        } else if did_fail {
            px(8) + failed_w
        } else {
            0
        };
        let row_need = pad * 2
            + px(10)
            + px(13)
            + px(10)
            + c.text_width(&name, f)
            + tag_w
            + px(16)
            + c.text_width(&spec, f_sm)
            + close_col
            + detach_need
            + px(8);
        need_w = need_w.max(row_need);
        row_names.push(name.clone());
        rows.push(RowInfo { idx, name, tag, spec, is_virtual: mon.is_virtual, detach, opening: is_opening, failed: did_fail });
    }
    let w = need_w.min(px(450));
    let mut elems = Vec::new();
    let mut y = pad;

    if let Some(err) = look.vdisplay_error.as_ref() {
        error_banner(&mut elems, px, pal, pad, w, &mut y, err);
    }

    let virt_count = look.monitor_list.iter().filter(|m| m.is_virtual && !m.is_privacy_auto).count();

    if st.mon_view == MonView::Create {
        match look.vdriver_status {
            VDRIVER_INSTALLED if look.input => {
                // Header: ‹  新建虚拟屏
                let mh_h = px(26);
                let back_w = px(24);
                elems.push(MonElem::Button {
                    r: rect(pad + px(4), y + px(2), pad + px(4) + back_w, y + mh_h - px(2)),
                    radius: px(6),
                    text: String::new(),
                    action: MonAction::BackToList,
                    style: BtnStyle::Row,
                    active: false,
                    disabled: false,
                    font: MonFont::Bold,
                });
                elems.push(MonElem::Text {
                    r: rect(pad + px(4), y + px(1), pad + px(4) + back_w, y + mh_h - px(3)),
                    text: "‹".into(),
                    color: pal.text,
                    center: true,
                    font: MonFont::Bold,
                });
                elems.push(MonElem::Text {
                    r: rect(pad + px(4) + back_w + px(4), y, w - pad - px(8), y + mh_h),
                    text: tr("新建虚拟屏", "New virtual display").into(),
                    color: pal.text2,
                    center: false,
                    font: MonFont::Small,
                });
                y += mh_h + px(2);
                append_vd_create_panel(c, f_sm, f_xs, px, st, pal, w, pad, &mut y, MonAction::BackToList, &mut elems);
            }
            VDRIVER_INSTALLING => {
                let mh_h = px(26);
                elems.push(MonElem::Text {
                    r: rect(pad + px(8), y, w - pad - px(8), y + mh_h),
                    text: tr("新建虚拟屏", "New virtual display").into(),
                    color: pal.text3,
                    center: false,
                    font: MonFont::Small,
                });
                y += mh_h + px(4);
                elems.push(MonElem::Text {
                    r: rect(pad + px(10), y, w - pad - px(10), y + px(22)),
                    text: tr("正在远程安装虚拟屏驱动…", "Installing virtual display driver…").into(),
                    color: pal.text,
                    center: false,
                    font: MonFont::Regular,
                });
                y += px(24);
                elems.push(MonElem::Text {
                    r: rect(pad + px(10), y, w - pad - px(10), y + px(18)),
                    text: tr("对方电脑上不会弹窗", "No prompt on remote PC").into(),
                    color: pal.text3,
                    center: false,
                    font: MonFont::Tiny,
                });
                y += px(24);
            }
            _ => {
                // nodriver or failed
                let mh_h = px(26);
                let back_w = px(24);
                elems.push(MonElem::Button {
                    r: rect(pad + px(4), y + px(2), pad + px(4) + back_w, y + mh_h - px(2)),
                    radius: px(6),
                    text: String::new(),
                    action: MonAction::BackToList,
                    style: BtnStyle::Row,
                    active: false,
                    disabled: false,
                    font: MonFont::Bold,
                });
                elems.push(MonElem::Text {
                    r: rect(pad + px(4), y + px(1), pad + px(4) + back_w, y + mh_h - px(3)),
                    text: "‹".into(),
                    color: pal.text,
                    center: true,
                    font: MonFont::Bold,
                });
                elems.push(MonElem::Text {
                    r: rect(pad + px(4) + back_w + px(4), y, w - pad - px(8), y + mh_h),
                    text: tr("新建虚拟屏", "New virtual display").into(),
                    color: pal.text2,
                    center: false,
                    font: MonFont::Small,
                });
                y += mh_h + px(4);
                let hint = if look.vdriver_status == VDRIVER_FAILED && !look.vdriver_error.is_empty() {
                    look.vdriver_error.clone()
                } else if look.host_mac {
                    tr("对方 Mac 暂不支持虚拟屏", "Virtual displays are unavailable on this Mac").into()
                } else if look.vdriver_status == VDRIVER_FAILED {
                    tr("虚拟屏驱动安装失败", "Virtual display driver install failed").into()
                } else {
                    tr("对方未安装虚拟屏驱动", "Virtual display driver not installed").into()
                };
                elems.push(MonElem::Text {
                    r: rect(pad + px(10), y, w - pad - px(10), y + px(22)),
                    text: hint,
                    color: if look.vdriver_status == VDRIVER_FAILED { pal.red_fg } else { pal.text },
                    center: false,
                    font: MonFont::Regular,
                });
                y += px(28);
                if look.host_mac {
                    elems.push(MonElem::Text {
                        r: rect(pad + px(10), y, w - pad - px(10), y + px(22)),
                        text: tr("请检查 Mac 端虚拟屏支持状态后重试", "Check virtual display support on the Mac and retry").into(),
                        color: pal.text2,
                        center: false,
                        font: MonFont::Tiny,
                    });
                    y += px(26);
                } else {
                    let btxt = if look.vdriver_status == VDRIVER_FAILED {
                        tr("重试安装", "Retry install")
                    } else {
                        tr("远程安装", "Install driver")
                    };
                    let bw = c.text_width(btxt, f_sm) + px(26);
                    let bh = px(28);
                    elems.push(MonElem::Text {
                        r: rect(pad + px(10), y, w - pad - bw - px(16), y + bh),
                        text: tr("安装后即可新建虚拟屏", "Install to add virtual displays").into(),
                        color: pal.text2,
                        center: false,
                        font: MonFont::Tiny,
                    });
                    if look.input {
                        elems.push(MonElem::Button {
                            r: rect(w - pad - px(6) - bw, y, w - pad - px(6), y + bh),
                            radius: bh / 2,
                            text: btxt.into(),
                            action: MonAction::InstallDriver,
                            style: BtnStyle::Primary,
                            active: false,
                            disabled: false,
                            font: MonFont::Small,
                        });
                    }
                    y += bh + px(4);
                }
            }
        }
        return MonLayout { size: (w, y + pad), radius: px(12), elems };
    }

    // List view
    let mh_h = px(26);
    elems.push(MonElem::Text {
        r: rect(pad + px(8), y, w - pad - px(8), y + mh_h),
        text: tr("显示器", "Displays").into(),
        color: pal.text3,
        center: false,
        font: MonFont::Small,
    });
    y += mh_h;

    if rows.is_empty() {
        elems.push(MonElem::Text {
            r: rect(pad + px(10), y, w - pad - px(10), y + px(28)),
            text: tr("当前没有可用屏幕", "No displays available").into(),
            color: pal.text2,
            center: false,
            font: MonFont::Regular,
        });
        y += px(30);
    } else {
        for row in rows {
            let rh = px(34);
            let active = row.idx == look.monitor_idx;
            elems.push(MonElem::Button {
                r: rect(pad, y, w - pad, y + rh),
                radius: px(8),
                text: String::new(),
                action: MonAction::SelectMonitor(row.idx, look.monitor_list[row.idx].id.clone()),
                style: BtnStyle::Row,
                active: false,
                disabled: !look.host_mac && look.privacy_screen && look.privacy_physical && !active &&
                    !(look.private_switch && look.monitor_list.iter().all(|m| m.is_virtual)),
                font: MonFont::Regular,
            });
            let radio_cx = pad + px(10) + px(6);
            let radio_cy = y + rh / 2;
            elems.push(MonElem::Radio { cx: radio_cx, cy: radio_cy, r: px(6), active, disabled: false });

            let name_l = pad + px(10) + px(13) + px(10);
            let name_w = c.text_width(&row.name, f);
            elems.push(MonElem::Text {
                r: rect(name_l, y, name_l + name_w + 2, y + rh),
                text: row.name.clone(),
                color: pal.text,
                center: false,
                font: MonFont::Regular,
            });
            // What follows the name starts where the tag ends.
            let mut left_end = name_l + name_w;
            if let Some((tag_txt, tag_bg, tag_fg)) = row.tag {
                let tw = c.text_width(tag_txt, f_xs) + px(14);
                let th = px(18);
                let tl = name_l + name_w + px(6);
                let tt = y + (rh - th) / 2;
                elems.push(MonElem::Fill {
                    r: rect(tl, tt, tl + tw, tt + th),
                    radius: th / 2,
                    fill: Some(tag_bg),
                    outline: None,
                });
                elems.push(MonElem::Text {
                    r: rect(tl, tt, tl + tw, tt + th),
                    text: tag_txt.into(),
                    color: tag_fg,
                    center: true,
                    font: MonFont::Tiny,
                });
                left_end = tl + tw;
            }

            if !is_detached && row.is_virtual && look.monitor_list[row.idx].kind != VDISP_KIND_PERSISTENT && look.input {
                let ch = px(22);
                let cl = w - pad - px(8) - close_w;
                let ct = y + (rh - ch) / 2;
                let id = look.monitor_list[row.idx].id.clone();
                let protected = look.monitor_list[row.idx].protected;
                let closing = !protected && st.mon_closing.contains(&id);
                let disabled = protected || closing;
                let text = if protected {
                    protected_txt
                } else if closing {
                    closing_txt
                } else {
                    close_txt
                };
                elems.push(MonElem::Button {
                    r: rect(cl, ct, cl + close_w, ct + ch),
                    radius: ch / 2,
                    text: text.into(),
                    action: MonAction::CloseVirtual(id),
                    style: if disabled { BtnStyle::Ghost } else { BtnStyle::Danger },
                    active: false,
                    disabled,
                    font: MonFont::Tiny,
                });
            }
            if row.detach {
                let bh = px(22);
                let bl = w - pad - px(8) - close_col - detach_w;
                let bt = y + (rh - bh) / 2;
                let id = look.monitor_list[row.idx].id.clone();
                elems.push(MonElem::Button {
                    r: rect(bl, bt, bl + detach_w, bt + bh),
                    radius: px(6),
                    text: String::new(),
                    action: MonAction::Detach(id, row.name.clone(), private),
                    style: BtnStyle::SubtleIcon,
                    active: false,
                    disabled: false,
                    font: MonFont::Tiny,
                });
            } else if row.opening {
                let bh = px(22);
                let bl = w - pad - px(8) - close_col - opening_w;
                let bt = y + (rh - bh) / 2;
                elems.push(MonElem::Button {
                    r: rect(bl, bt, bl + opening_w, bt + bh),
                    radius: bh / 2,
                    text: opening_txt.into(),
                    action: MonAction::SelectMonitor(row.idx, look.monitor_list[row.idx].id.clone()),
                    style: BtnStyle::Ghost,
                    active: false,
                    disabled: true,
                    font: MonFont::Tiny,
                });
            } else if row.failed {
                let bh = px(22);
                let bl = w - pad - px(8) - close_col - failed_w;
                let bt = y + (rh - bh) / 2;
                elems.push(MonElem::Button {
                    r: rect(bl, bt, bl + failed_w, bt + bh),
                    radius: bh / 2,
                    text: failed_txt.into(),
                    action: MonAction::SelectMonitor(row.idx, look.monitor_list[row.idx].id.clone()),
                    style: BtnStyle::Ghost,
                    active: false,
                    disabled: true,
                    font: MonFont::Tiny,
                });
            }
            let right_edge = w
                - pad
                - px(8)
                - close_col
                - if row.detach {
                    detach_w + px(8)
                } else if row.opening {
                    opening_w + px(8)
                } else if row.failed {
                    failed_w + px(8)
                } else {
                    0
                };
            let spec_l = left_end + px(8);
            elems.push(MonElem::Text {
                r: rect(spec_l, y, right_edge.max(spec_l), y + rh),
                text: row.spec,
                color: pal.text2,
                center: false,
                font: MonFont::Small,
            });
            y += rh;
        }
    }

    let dpi_steps = look.monitor_list.get(look.monitor_idx)
        .filter(|m| !m.id.is_empty())
        .map(crate::proto::dpi_steps_for)
        .unwrap_or(&[]);
    if look.input && let Some(mon) = look.monitor_list.get(look.monitor_idx)
        && !mon.id.is_empty() && (!dpi_steps.is_empty() || look.remembered_dpi != 0)
    {
        let left = pad + px(6);
        let right = w - left;
        let h = px(24);
        let sw_r = right;
        let sw_l = sw_r - px(28);
        let rem_txt = tr("记住缩放", "Remember");
        let rem_w = c.text_width(rem_txt, f_sm);
        let rem_l = sw_l - px(6) - rem_w;
        elems.push(MonElem::Text {
            r: rect(left, y, rem_l - px(10), y + h), text: tr("当前屏缩放", "Current display scale").into(),
            color: pal.text2, center: false, font: MonFont::Small,
        });
        elems.push(MonElem::Button {
            r: rect(rem_l - px(6), y, sw_r + px(2), y + h),
            radius: px(6),
            text: String::new(),
            action: MonAction::ToggleRememberMonitorDpi,
            style: BtnStyle::Row,
            active: false,
            disabled: false,
            font: MonFont::Small,
        });
        elems.push(MonElem::Text {
            r: rect(rem_l, y, sw_l - px(6), y + h),
            text: rem_txt.into(),
            color: if look.remember_monitor_dpi { pal.text } else { pal.text2 },
            center: false,
            font: MonFont::Small,
        });
        switch(&mut elems, px, pal, sw_r, y, h, look.remember_monitor_dpi, false);
        y += h;
        let mut x = left;
        for dpi in std::iter::once(0).chain(dpi_steps.iter().copied())
        {
            let text = if dpi == 0 { tr("还原", "Restore").into() } else { format!("{dpi}%") };
            let width = c.text_width(&text, f_sm) + px(16);
            if x + width > right { x = left; y += h + px(4); }
            elems.push(MonElem::Button {
                r: rect(x, y, x + width, y + h), radius: h / 2, text,
                action: MonAction::SetMonitorDpi(mon.id.clone(), dpi),
                style: BtnStyle::Chip, active: look.remembered_dpi == dpi, disabled: false, font: MonFont::Small,
            });
            x += width + px(4);
        }
        y += h + px(4);
    }

    if !is_detached {
        y += px(4);
        elems.push(MonElem::Line { l: pad + px(6), r: w - pad - px(6), y });
        y += px(5);

        // + 新建虚拟屏 row
        let add_h = px(34);
        let full = virt_count >= MAX_VIRTUAL_DISPLAYS;
        let can_add = look.input && !full;
        let add_txt = tr("新建虚拟屏", "New virtual display");
        let add_col = if can_add { pal.link } else { pal.text3 };
        elems.push(MonElem::Button {
            r: rect(pad, y, w - pad, y + add_h),
            radius: px(8),
            text: String::new(),
            action: MonAction::OpenCreate,
            style: BtnStyle::Row,
            active: false,
            disabled: !can_add,
            font: MonFont::Regular,
        });
        elems.push(MonElem::PlusIcon {
            cx: pad + px(10) + px(6),
            cy: y + add_h / 2,
            half: px(5),
            color: add_col,
        });
        let add_l = pad + px(10) + px(13) + px(10);
        let aux_txt = if !look.input {
            Some(tr("仅观看模式", "View-only"))
        } else if full {
            Some(tr("最多 4 块虚拟屏", "Max 4 virtual displays"))
        } else {
            None
        };
        let aux_w = aux_txt.map_or(0, |t| c.text_width(t, f_xs) + px(12));
        elems.push(MonElem::Text {
            r: rect(add_l, y, w - pad - px(8) - aux_w, y + add_h),
            text: add_txt.into(),
            color: add_col,
            center: false,
            font: MonFont::Regular,
        });
        if let Some(aux) = aux_txt {
            let tw = c.text_width(aux, f_xs);
            elems.push(MonElem::Text {
                r: rect(w - pad - px(8) - tw - 2, y, w - pad - px(8), y + add_h),
                text: aux.into(),
                color: pal.text3,
                center: false,
                font: MonFont::Tiny,
            });
        }
        y += add_h;

        if look.input {
            let mem_h = px(34);
            let mem_disabled = !look.vdisplay_memory_supported && !look.remember_vdisplays;
            let sw_r = w - pad - px(8);
            let sw_l = sw_r - px(28);
            elems.push(MonElem::Button {
                r: rect(pad, y, w - pad, y + mem_h),
                radius: px(8),
                text: String::new(),
                action: MonAction::ToggleRememberVdisplays,
                style: BtnStyle::Row,
                active: false,
                disabled: mem_disabled,
                font: MonFont::Small,
            });
            let mem_aux: Option<String> = if !look.vdisplay_memory_supported {
                Some(tr("对方尚未确认支持", "Host support unconfirmed").to_string())
            } else if look.remember_vdisplays && look.remembered_vdisplay_count > 0 {
                let n = look.remembered_vdisplay_count;
                Some(tr("已记住 {n} 块", "{n} saved").replace("{n}", &n.to_string()))
            } else {
                None
            };
            let mem_aux_w = mem_aux.as_deref().map_or(0, |t| c.text_width(t, f_xs) + px(8));
            elems.push(MonElem::Text {
                r: rect(pad + px(10), y, sw_l - px(8) - mem_aux_w, y + mem_h),
                text: tr("连接此电脑时恢复虚拟屏", "Restore virtual displays").into(),
                color: if mem_disabled { pal.text3 } else { pal.text2 },
                center: false,
                font: MonFont::Small,
            });
            if let Some(aux) = mem_aux {
                let tw = c.text_width(&aux, f_xs);
                elems.push(MonElem::Text {
                    r: rect(sw_l - px(8) - tw - 2, y, sw_l - px(8), y + mem_h),
                    text: aux,
                    color: pal.text3,
                    center: false,
                    font: MonFont::Tiny,
                });
            }
            switch(&mut elems, px, pal, sw_r, y, mem_h, look.remember_vdisplays, false);
            y += mem_h;
        }
    }

    // Other displays' open windows: click an individual app to pull it onto the current display.
    append_other_windows(c, fonts, &mut elems, px, pal, pad, w, &mut y, look, &row_names, is_detached);

    // Footer shortcut hint
    y += px(4);
    let ft_txt = tr("Ctrl+Alt+Shift+→ 切到下一块", "Ctrl+Alt+Shift+→ Next display");
    elems.push(MonElem::Text {
        r: rect(pad + px(10), y, w - pad - px(10), y + px(18)),
        text: ft_txt.into(),
        color: pal.text3,
        center: false,
        font: MonFont::Tiny,
    });
    y += px(20);

    MonLayout { size: (w, y + pad), radius: px(12), elems }
}

fn more_guide_layout(c: &Canvas, fonts: PopupFonts, px: &dyn Fn(i32) -> i32, pal: &Pal) -> MonLayout {
    let (f_sm, f_xs) = (fonts.small, fonts.tiny);
    let pad = px(6);

    use crate::hotkeys::Action;
    let keys = crate::window::viewer_hotkeys();
    let label = |action| keys.get(action).map_or_else(|| tr("已禁用", "Disabled").to_owned(), |h| h.to_string());
    let shortcuts = [
        (tr("老板模式", "Boss mode"), label(Action::Boss)),
        (tr("全屏 / 退出全屏", "Toggle fullscreen"), label(Action::Fullscreen)),
        (tr("释放键鼠（切回本机）", "Release mouse & keyboard"), label(Action::Release)),
        (tr("切换游戏鼠标", "Toggle game mouse"), label(Action::GameMouse)),
        (tr("退出游戏鼠标", "Leave game mouse"), tr("长按 Esc", "Hold Esc").to_owned()),
        (tr("退出远程会话", "Close remote session"), label(Action::Quit)),
        (tr("切换远端显示器", "Switch remote display"), "Ctrl+Alt+Shift+←/→/1-9".to_owned()),
        (tr("发送 Ctrl+Alt+Del", "Send Ctrl+Alt+Del"), label(Action::Sas)),
    ];
    let tips: [&str; 2] = [
        tr("全屏：点击顶部白条展开工具栏，可左右拖动", "Fullscreen: click top pill to expand, drag to move"),
        tr("切回本机：窗口模式点窗外；释放后点画面恢复", "Switch back: click outside; click canvas to resume"),
    ];

    let mut need_w = px(324);
    for (label, key) in &shortcuts {
        let lw = c.text_width(label, f_sm);
        let kw = c.text_width(key, f_xs) + px(14);
        need_w = need_w.max(pad * 2 + px(16) + lw + px(16) + kw + px(8));
    }
    for tip in &tips {
        need_w = need_w.max(pad * 2 + px(24) + c.text_width(tip, f_xs));
    }
    let w = need_w.min(px(380));
    let mut elems = Vec::new();
    let mut y = pad;

    sub_header(&mut elems, px, pal, pad, w, &mut y, tr("使用指南", "User guide"), MonAction::MoreBackFromGuide);
    section_heading(&mut elems, px, pal, pad, w, &mut y, tr("常用快捷键", "Shortcuts"));

    let rh = px(28);
    for (label, key) in shortcuts {
        key_row(c, f_xs, &mut elems, px, pal, pad, w, y, rh, label, &key);
        y += rh;
    }

    y += px(4);
    elems.push(MonElem::Line { l: pad + px(6), r: w - pad - px(6), y });
    y += px(8);

    // Tips section
    elems.push(MonElem::Text {
        r: rect(pad + px(10), y, w - pad - px(10), y + px(16)),
        text: tr("操作提示", "Tips").into(),
        color: pal.text3,
        center: false,
        font: MonFont::Tiny,
    });
    y += px(18);
    for tip in tips {
        elems.push(MonElem::Text {
            r: rect(pad + px(10), y, w - pad - px(10), y + px(20)),
            text: format!("· {tip}"),
            color: pal.text2,
            center: false,
            font: MonFont::Tiny,
        });
        y += px(20);
    }

    MonLayout { size: (w, y + pad), radius: px(12), elems }
}

fn more_privacy_layout(
    c: &Canvas,
    fonts: PopupFonts,
    px: &dyn Fn(i32) -> i32,
    look: &Look,
    pal: &Pal,
) -> MonLayout {
    let f_xs = fonts.tiny;
    let pad = px(6);

    let overlay_sub = tr(
        "覆盖黑幕并隐藏光标，不改变显示布局",
        "Covers screen & hides cursor; layout unchanged",
    );
    let phys_sub = if look.host_linux {
        tr("仅支持 Windows 被控端", "Windows hosts only")
    } else {
        tr(
            "切至虚拟屏并熄灭本地屏，不可用时自动回退遮罩",
            "Uses virtual display; falls back to overlay if unavailable",
        )
    };
    let guide_lines = [
        tr(
            "手动关闭不锁屏；断线自动恢复显示并按策略锁屏。",
            "Turning off won't lock; disconnect restores & locks.",
        ),
        tr(
            "应急恢复：按 Ctrl+Alt+Del 退出或注销，异常时重启。",
            "Recovery: Ctrl+Alt+Del to exit/sign out, or reboot.",
        ),
    ];

    let mut need_w = px(344);
    for line in [overlay_sub, phys_sub] {
        let lw = c.text_width(line, f_xs) + pad * 2 + px(42);
        need_w = need_w.max(lw);
    }
    for line in &guide_lines {
        let lw = c.text_width(&format!("· {line}"), f_xs) + pad * 2 + px(24);
        need_w = need_w.max(lw);
    }
    let w = need_w.min(px(416));
    let mut elems = Vec::new();
    let mut y = pad;

    // Header: ‹  隐私屏
    let mh_h = px(28);
    let back_w = px(26);
    elems.push(MonElem::Button {
        r: rect(pad + px(4), y + px(2), pad + px(4) + back_w, y + mh_h - px(2)),
        radius: px(6),
        text: String::new(),
        action: MonAction::MoreBackFromPrivacy,
        style: BtnStyle::Row,
        active: false,
        disabled: false,
        font: MonFont::Bold,
    });
    elems.push(MonElem::Text {
        r: rect(pad + px(4), y + px(1), pad + px(4) + back_w, y + mh_h - px(3)),
        text: "‹".into(),
        color: pal.text,
        center: true,
        font: MonFont::Bold,
    });
    elems.push(MonElem::Text {
        r: rect(pad + px(4) + back_w + px(4), y, w - pad - px(8), y + mh_h),
        text: tr("隐私屏", "Privacy screen").into(),
        color: pal.text,
        center: false,
        font: MonFont::Bold,
    });
    y += mh_h + px(4);
    elems.push(MonElem::Line { l: pad + px(6), r: w - pad - px(6), y });
    y += px(8);

    if let Some(err) = look.privacy_error.as_ref() {
        error_banner(&mut elems, px, pal, pad, w, &mut y, err);
    }

    append_privacy_card(
        c,
        fonts,
        &mut elems,
        px,
        pal,
        pad,
        w,
        &mut y,
        look,
        tr("对方屏幕已隐藏，断开后自动锁屏", "Remote screen hidden; locks on disconnect"),
        tr("隐藏对方屏幕并屏蔽本地键鼠", "Hides remote screen and blocks local input"),
        tr("连接时自动开启", "Auto-enable on connect"),
        tr("断开后自动锁屏", "Auto-lock on disconnect"),
    );
    y += px(4);

    // Privacy mode switcher (black-screen overlay default vs physical screen off).
    let mode_title = tr("隐私模式", "Privacy mode");
    let mode_title_w = c.text_width(mode_title, f_xs);
    elems.push(MonElem::Text {
        r: rect(pad + px(10), y, pad + px(10) + mode_title_w + 4, y + px(16)),
        text: mode_title.into(),
        color: pal.text2,
        center: false,
        font: MonFont::Tiny,
    });
    if look.privacy_screen {
        elems.push(MonElem::Text {
            r: rect(pad + px(10) + mode_title_w + px(8), y, w - pad - px(10), y + px(16)),
            text: tr("· 关闭后可切换", "· Turn off to switch").into(),
            color: pal.text3,
            center: false,
            font: MonFont::Tiny,
        });
    }
    y += px(20);

    let overlay_selected = if look.host_linux {
        true
    } else if look.privacy_screen {
        !look.privacy_physical
    } else {
        look.privacy_overlay
    };
    let mode_rows = [
        (true, tr("黑屏遮罩（推荐）", "Black-screen overlay (Recommended)"), overlay_sub, overlay_selected),
        (false, tr("物理熄屏", "Physical screen off"), phys_sub, !overlay_selected),
    ];
    let mode_rh = px(44);
    let radio_cx = pad + px(12) + px(6);
    let text_l = radio_cx + px(12);
    for (overlay, label, sub, selected) in mode_rows {
        let row_disabled = look.privacy_screen || (!overlay && look.host_linux);
        elems.push(MonElem::Button {
            r: rect(pad + px(4), y, w - pad - px(4), y + mode_rh),
            radius: px(8),
            text: String::new(),
            action: MonAction::SetPrivacyMode(overlay),
            style: BtnStyle::Row,
            active: false,
            disabled: row_disabled,
            font: MonFont::Small,
        });
        elems.push(MonElem::Radio {
            cx: radio_cx,
            cy: y + px(15),
            r: px(5),
            active: selected,
            disabled: row_disabled,
        });
        elems.push(MonElem::Text {
            r: rect(text_l, y + px(5), w - pad - px(10), y + px(23)),
            text: label.into(),
            color: if row_disabled { pal.text2 } else if selected { pal.text } else { pal.text2 },
            center: false,
            font: MonFont::Small,
        });
        elems.push(MonElem::Text {
            r: rect(text_l, y + px(23), w - pad - px(10), y + px(39)),
            text: sub.into(),
            color: pal.text3,
            center: false,
            font: MonFont::Tiny,
        });
        y += mode_rh;
    }

    y += px(6);
    elems.push(MonElem::Line { l: pad + px(6), r: w - pad - px(6), y });
    y += px(8);

    for line in guide_lines {
        elems.push(MonElem::Text {
            r: rect(pad + px(10), y, w - pad - px(10), y + px(19)),
            text: format!("· {line}"),
            color: pal.text2,
            center: false,
            font: MonFont::Tiny,
        });
        y += px(19);
    }

    MonLayout { size: (w, y + pad), radius: px(12), elems }
}

#[allow(dead_code)]
pub(super) fn more_menu_layout(px: &dyn Fn(i32) -> i32, st: &State, look: &Look, pal: &Pal) -> MonLayout {
    let mut c = Canvas::offscreen(1, 1, rgb(pal.pop_bg));
    let fonts = PopupFonts::from_canvas(&mut c, px);
    more_menu_layout_with_dc(&c, fonts, px, st, look, pal)
}

pub(super) fn more_menu_layout_with_dc(
    c: &Canvas,
    fonts: PopupFonts,
    px: &dyn Fn(i32) -> i32,
    st: &State,
    look: &Look,
    pal: &Pal,
) -> MonLayout {
    if look.host_mac {
        return mac_host::more_menu_layout_with_dc(c, fonts, px, st, look, pal);
    }
    if st.more_guide {
        return more_guide_layout(c, fonts, px, pal);
    }
    let is_detached = window::detached();
    if st.more_privacy && look.input && !is_detached {
        return more_privacy_layout(c, fonts, px, look, pal);
    }
    let pad = px(6);
    let keys = window::viewer_hotkeys();
    let sas = keys.get(crate::hotkeys::Action::Sas).map(|h| h.to_string());
    let game_mouse = keys.get(crate::hotkeys::Action::GameMouse).map(|h| h.to_string());

    let mut groups: Vec<Vec<MoreRow<'_>>> = Vec::new();

    // Group 1: Quick actions (matching Mac's top section)
    let mut actions = Vec::new();
    if look.input {
        if window::remote_can_unlock() {
            actions.push(MoreRow::simple(
                ActionIconKind::SendSas,
                tr("一键解锁", "Unlock Now"),
                None,
                MonAction::MoreUnlock,
            ));
        }
        actions.push(MoreRow::simple(
            ActionIconKind::SendSas,
            tr("发送 Ctrl+Alt+Del", "Send Ctrl+Alt+Del"),
            sas.as_deref(),
            MonAction::MoreSendSas,
        ));
        actions.push(MoreRow::simple(
            ActionIconKind::GameMouse,
            tr("游戏鼠标", "Game mouse"),
            game_mouse.as_deref(),
            MonAction::MoreGameMouse,
        ));
    }
    actions.push(MoreRow::simple(
        ActionIconKind::Terminal,
        tr("打开远程终端", "Open remote terminal"),
        Some("PowerShell"),
        MonAction::MoreTerminal,
    ));
    groups.push(actions);

    // Group 2: Privacy screen (Mac-style two-line section with eye.slash + chevron)
    if look.input && !is_detached {
        let (pv_sub, pv_col) = if look.privacy_screen {
            (tr("已开启", "On"), Some(pal.green))
        } else {
            (tr("已关闭", "Off"), None)
        };
        groups.push(vec![MoreRow {
            icon: ActionIconKind::Privacy,
            icon_color: pv_col,
            title: tr("隐私屏", "Privacy screen"),
            subtitle: Some((pv_sub, pv_col)),
            hint: None,
            chevron: true,
            checked: false,
            action: MonAction::MoreOpenPrivacy,
        }]);
    }

    // Group 3: Input preferences
    if look.input {
        let mut prefs = Vec::new();
        input_preference_rows(&mut prefs, look);
        if !prefs.is_empty() {
            groups.push(prefs);
        }
    }

    // Group 4: Guide / shortcuts
    groups.push(vec![MoreRow {
        icon: ActionIconKind::Guide,
        icon_color: None,
        title: tr("使用指南", "User guide"),
        subtitle: None,
        hint: Some(tr("快捷键", "Shortcuts")),
        chevron: true,
        checked: false,
        action: MonAction::MoreOpenGuide,
    }]);

    let mut need_w = px(236);
    for g in &groups {
        for row in g {
            need_w = need_w.max(more_row_width(c, fonts, px, pad, row));
        }
    }
    let w = need_w.min(px(308));
    let mut elems = Vec::new();
    let mut y = pad;

    for (gi, group) in groups.into_iter().enumerate() {
        if gi > 0 {
            append_more_divider(&mut elems, px, pad, w, &mut y);
        }
        append_more_rows(c, fonts, &mut elems, px, pal, pad, w, &mut y, group);
    }
    MonLayout { size: (w, y + pad), radius: px(14), elems }
}

#[allow(dead_code)]
pub(super) fn no_display_card_layout(px: &dyn Fn(i32) -> i32, st: &State, look: &Look, pal: &Pal) -> MonLayout {
    let mut c = Canvas::offscreen(1, 1, rgb(pal.pop_bg));
    let fonts = PopupFonts::from_canvas(&mut c, px);
    no_display_card_layout_with_dc(&c, fonts, px, st, look, pal)
}

pub(super) fn no_display_card_layout_with_dc(
    c: &Canvas,
    fonts: PopupFonts,
    px: &dyn Fn(i32) -> i32,
    st: &State,
    look: &Look,
    pal: &Pal,
) -> MonLayout {
    let (f, f_sm, f_xs) = (fonts.regular, fonts.small, fonts.tiny);

    if look.vdriver_status == VDRIVER_INSTALLED && look.input && st.no_disp_create_open {
        let w = px(440);
        let pad_x = px(16);
        let mut elems = Vec::new();
        let mut y = px(18);
        elems.push(MonElem::Text {
            r: rect(pad_x + px(6), y, w - pad_x - px(6), y + px(22)),
            text: tr("对方没有显示器，新建一块虚拟屏", "Remote PC has no display — create one").into(),
            color: pal.text,
            center: false,
            font: MonFont::Bold,
        });
        y += px(28);
        if let Some(err) = &look.vdisplay_error {
            elems.push(MonElem::Text {
                r: rect(pad_x + px(6), y, w - pad_x - px(6), y + px(18)),
                text: err.clone(),
                color: pal.red_fg,
                center: false,
                font: MonFont::Tiny,
            });
            y += px(20);
        }
        append_vd_create_panel(
            c,
            f_sm,
            f_xs,
            px,
            st,
            pal,
            w,
            pad_x,
            &mut y,
            MonAction::CancelNoDisplayCreate,
            &mut elems,
        );
        return MonLayout { size: (w, y + px(14)), radius: px(14), elems };
    }

    // Centered hint card
    let w = px(352);
    let pad = px(22);
    let mut elems = Vec::new();
    let mut y = pad;

    let (title, sub, btn): (&str, &str, Option<(&str, MonAction)>) = match look.vdriver_status {
        VDRIVER_INSTALLED if look.input => (
            if look.host_mac {
                tr("对方 Mac 没有可用显示器", "No display available on the Mac")
            } else {
                tr("对方没有可用显示器", "No display available on remote PC")
            },
            tr("新建一块虚拟屏即可远程查看", "Create a virtual display to continue"),
            Some((tr("新建虚拟屏", "New virtual display"), MonAction::OpenNoDisplayCreate)),
        ),
        VDRIVER_NOT_INSTALLED if look.host_mac => (
            tr("对方 Mac 没有可用显示器", "No display available on the Mac"),
            tr("唤醒 Mac 或接上显示器后即可远程查看", "Wake the Mac or connect a display to continue"),
            None,
        ),
        VDRIVER_FAILED if look.host_mac => (
            tr("对方 Mac 虚拟屏不可用", "Virtual display unavailable on the Mac"),
            if look.vdriver_error.is_empty() {
                tr("唤醒 Mac 或接上显示器后即可远程查看", "Wake the Mac or connect a display to continue")
            } else {
                look.vdriver_error.as_str()
            },
            None,
        ),
        VDRIVER_NOT_INSTALLED if look.input => (
            tr("对方没有可用显示器", "No display available on remote PC"),
            tr("安装虚拟屏驱动后即可远程查看", "Install the virtual display driver to continue"),
            Some((tr("远程安装", "Install driver"), MonAction::InstallDriver)),
        ),
        VDRIVER_FAILED if look.input => (
            tr("虚拟屏驱动安装失败", "Virtual display driver install failed"),
            if look.vdriver_error.is_empty() {
                tr("请重试安装虚拟屏驱动", "Please retry installing the driver")
            } else {
                look.vdriver_error.as_str()
            },
            Some((tr("重试安装", "Retry install"), MonAction::InstallDriver)),
        ),
        VDRIVER_INSTALLING => (
            tr("正在远程安装虚拟屏驱动…", "Installing virtual display driver…"),
            tr("对方电脑上不会弹窗", "No prompt on remote PC"),
            None,
        ),
        _ => (
            tr("对方没有可用显示器", "No display available on remote PC"),
            tr("仅观看模式下无法创建虚拟屏", "Read-only mode: cannot create a virtual display"),
            None,
        ),
    };

    elems.push(MonElem::Text {
        r: rect(pad, y, w - pad, y + px(22)),
        text: title.into(),
        color: pal.text,
        center: true,
        font: MonFont::Bold,
    });
    y += px(26);
    elems.push(MonElem::Text {
        r: rect(pad, y, w - pad, y + px(18)),
        text: sub.into(),
        color: if look.vdriver_status == VDRIVER_FAILED { pal.red_fg } else { pal.text2 },
        center: true,
        font: MonFont::Small,
    });
    y += px(22);

    if let Some(err) = &look.vdisplay_error {
        elems.push(MonElem::Text {
            r: rect(pad, y, w - pad, y + px(18)),
            text: err.clone(),
            color: pal.red_fg,
            center: true,
            font: MonFont::Tiny,
        });
        y += px(20);
    }

    if let Some((btxt, action)) = btn {
        y += px(10);
        let bh = px(32);
        let is_add = matches!(action, MonAction::OpenNoDisplayCreate);
        let txt_w = c.text_width(btxt, f);
        let plus_span = if is_add { px(14) } else { 0 };
        let content_w = plus_span + txt_w;
        let bw = (content_w + px(34)).min(w - pad * 2);
        let bl = (w - bw) / 2;
        elems.push(MonElem::Button {
            r: rect(bl, y, bl + bw, y + bh),
            radius: bh / 2,
            text: if is_add { String::new() } else { btxt.into() },
            action,
            style: BtnStyle::Primary,
            active: false,
            disabled: false,
            font: MonFont::Regular,
        });
        if is_add {
            let start_x = bl + (bw - content_w) / 2;
            elems.push(MonElem::PlusIcon {
                cx: start_x + px(4),
                cy: y + bh / 2,
                half: px(4),
                color: 0xffffff,
            });
            elems.push(MonElem::Text {
                r: rect(start_x + plus_span, y, bl + bw - px(8), y + bh),
                text: btxt.into(),
                color: 0xffffff,
                center: false,
                font: MonFont::Regular,
            });
        }
        y += bh;
    }

    MonLayout { size: (w, y + pad), radius: px(14), elems }
}

pub(super) fn paint_action_icon(c: &Canvas, px: &dyn Fn(i32) -> i32, cx: i32, cy: i32, kind: ActionIconKind, color: u32) {
    use std::f32::consts::{FRAC_PI_2, PI, TAU};

    c.flush();
    let s = px(16) as f32 / 16.0;
    let (ox, oy) = (cx as f32 - 7.0 * s, cy as f32 - 7.0 * s);
    let pt = |x: f32, y: f32| (ox + x * s, oy + y * s);
    let sw = 1.35 * s;
    let col = rgb(color);

    let seg = |a: (f32, f32), b: (f32, f32)| c.aa_segment(pt(a.0, a.1), pt(b.0, b.1), sw, col, 1.0);
    let poly = |pts: &[(f32, f32)]| {
        let mut buf = [(0.0f32, 0.0f32); 16];
        let n = pts.len().min(buf.len());
        for (dst, &(x, y)) in buf[..n].iter_mut().zip(pts.iter()) {
            *dst = pt(x, y);
        }
        c.aa_polyline(&buf[..n], sw, col, 1.0);
    };
    let ring = |x: f32, y: f32, r: f32| c.aa_circle_ring(ox + x * s, oy + y * s, r * s, sw, col, 1.0);
    let disc = |x: f32, y: f32, r: f32| c.aa_disc(ox + x * s, oy + y * s, r * s, col, 1.0);
    let arc = |x: f32, y: f32, r: f32, start: f32, sweep: f32| {
        c.aa_arc(ox + x * s, oy + y * s, r * s, start, sweep, sw, col, 1.0);
    };
    let rrect = |l: f32, t: f32, r: f32, b: f32, rad: f32| {
        c.aa_round_rect_stroke([ox + l * s, oy + t * s, ox + r * s, oy + b * s], rad * s, sw, col, 1.0);
    };
    let rfill = |l: f32, t: f32, r: f32, b: f32, rad: f32| {
        c.aa_round_rect_fill([ox + l * s, oy + t * s, ox + r * s, oy + b * s], rad * s, col, 1.0);
    };
    let quad = |p0: (f32, f32), p1: (f32, f32), p2: (f32, f32)| {
        c.aa_quad(pt(p0.0, p0.1), pt(p1.0, p1.1), pt(p2.0, p2.1), sw, col, 1.0);
    };

    match kind {
        ActionIconKind::Popout => {
            // Apple SF Symbols `arrow.up.forward.square` with clean corner gap.
            seg((5.7, 2.7), (3.6, 2.7));
            arc(3.6, 4.4, 1.7, -FRAC_PI_2, -FRAC_PI_2);
            seg((1.9, 4.4), (1.9, 10.4));
            arc(3.6, 10.4, 1.7, PI, -FRAC_PI_2);
            seg((3.6, 12.1), (9.6, 12.1));
            arc(9.6, 10.4, 1.7, FRAC_PI_2, -FRAC_PI_2);
            seg((11.3, 10.4), (11.3, 8.3));
            poly(&[(8.4, 2.0), (12.0, 2.0), (12.0, 5.6)]);
            seg((6.6, 7.4), (11.7, 2.3));
        }
        ActionIconKind::PullWindow => {
            // Compact rounded window box with title bar and pull-in arrow.
            rrect(1.6, 2.2, 12.4, 11.8, 1.8);
            seg((1.6, 4.9), (12.4, 4.9));
            seg((9.1, 6.7), (5.2, 9.8));
            poly(&[(5.2, 7.2), (5.2, 9.8), (7.8, 9.8)]);
        }
        ActionIconKind::Privacy => {
            // Apple SF Symbols `eye.slash` proportions.
            quad((1.4, 7.0), (7.0, 1.8), (12.6, 7.0));
            quad((1.4, 7.0), (7.0, 12.2), (12.6, 7.0));
            ring(7.0, 7.0, 1.65);
            seg((2.3, 2.3), (11.7, 11.7));
        }
        ActionIconKind::ScrollArrows => {
            // Vertical up/down scroll arrows (`arrow.up.arrow.down`).
            seg((4.5, 11.5), (4.5, 2.5));
            poly(&[(2.3, 4.7), (4.5, 2.5), (6.7, 4.7)]);
            seg((9.5, 2.5), (9.5, 11.5));
            poly(&[(7.3, 9.3), (9.5, 11.5), (11.7, 9.3)]);
        }
        ActionIconKind::Chevron => {
            poly(&[(5.3, 3.3), (8.9, 7.0), (5.3, 10.7)]);
        }
        ActionIconKind::Checkmark => {
            poly(&[(2.4, 7.4), (5.4, 10.4), (11.6, 3.6)]);
        }
        ActionIconKind::GameMouse => {
            // Smooth capsule mouse outline with scroll wheel (`computermouse`).
            rrect(3.4, 1.6, 10.6, 12.4, 3.6);
            seg((7.0, 3.7), (7.0, 5.9));
        }
        ActionIconKind::SendSas => {
            // Compact rounded keyboard glyph.
            rrect(1.4, 3.3, 12.6, 10.7, 1.7);
            disc(4.0, 5.8, 0.72);
            disc(7.0, 5.8, 0.72);
            disc(10.0, 5.8, 0.72);
            seg((4.2, 8.3), (9.8, 8.3));
        }
        ActionIconKind::Terminal => {
            // Rounded terminal >_ glyph.
            rrect(1.4, 2.3, 12.6, 11.7, 1.8);
            poly(&[(3.8, 5.2), (6.1, 7.0), (3.8, 8.8)]);
            seg((7.1, 8.9), (10.2, 8.9));
        }
        ActionIconKind::Guide => {
            // Open book (`book`) with curved pages.
            seg((7.0, 3.6), (7.0, 11.2));
            seg((1.8, 2.8), (1.8, 10.4));
            seg((12.2, 2.8), (12.2, 10.4));
            quad((1.8, 2.8), (4.8, 2.6), (7.0, 3.6));
            quad((1.8, 10.4), (4.8, 10.2), (7.0, 11.2));
            quad((12.2, 2.8), (9.2, 2.6), (7.0, 3.6));
            quad((12.2, 10.4), (9.2, 10.2), (7.0, 11.2));
        }
        ActionIconKind::ForceQuit => {
            // Stop octagon with cross (`xmark.octagon`).
            poly(&[
                (4.7, 1.4), (9.3, 1.4), (12.6, 4.7), (12.6, 9.3),
                (9.3, 12.6), (4.7, 12.6), (1.4, 9.3), (1.4, 4.7), (4.7, 1.4),
            ]);
            seg((5.0, 5.0), (9.0, 9.0));
            seg((9.0, 5.0), (5.0, 9.0));
        }
        ActionIconKind::Key => {
            // Horizontal key (`key.horizontal`) with true circular bow.
            ring(4.3, 7.0, 2.25);
            seg((6.55, 7.0), (12.3, 7.0));
            seg((9.9, 7.0), (9.9, 9.2));
            seg((11.9, 7.0), (11.9, 8.7));
        }
        ActionIconKind::Command => {
            // Mac `⌘` command symbol (`command`) with smooth rounded corner loops.
            let csw = 1.26 * s;
            let cseg = |a: (f32, f32), b: (f32, f32)| c.aa_segment(pt(a.0, a.1), pt(b.0, b.1), csw, col, 1.0);
            let carc = |x: f32, y: f32, r: f32, start: f32, sweep: f32| {
                c.aa_arc(ox + x * s, oy + y * s, r * s, start, sweep, csw, col, 1.0);
            };
            cseg((5.2, 3.55), (5.2, 10.45));
            cseg((8.8, 3.55), (8.8, 10.45));
            cseg((3.55, 5.2), (10.45, 5.2));
            cseg((3.55, 8.8), (10.45, 8.8));
            carc(3.55, 3.55, 1.65, FRAC_PI_2, 1.5 * PI);
            carc(10.45, 3.55, 1.65, PI, 1.5 * PI);
            carc(10.45, 10.45, 1.65, -FRAC_PI_2, 1.5 * PI);
            carc(3.55, 10.45, 1.65, 0.0, 1.5 * PI);
        }
        ActionIconKind::ShieldPlus => {
            // Curved shield with `+` inside.
            poly(&[(2.4, 3.4), (7.0, 1.7), (11.6, 3.4)]);
            quad((2.4, 3.4), (2.4, 9.2), (7.0, 12.4));
            quad((11.6, 3.4), (11.6, 9.2), (7.0, 12.4));
            seg((7.0, 4.9), (7.0, 8.9));
            seg((5.0, 6.9), (9.0, 6.9));
        }
        ActionIconKind::Lock => {
            // Padlock (`lock`) with semicircular shackle and rounded body.
            arc(7.0, 4.4, 2.2, PI, PI);
            seg((4.8, 4.4), (4.8, 6.2));
            seg((9.2, 4.4), (9.2, 6.2));
            rrect(2.9, 6.2, 11.1, 12.1, 1.6);
            seg((7.0, 8.4), (7.0, 9.9));
        }
        ActionIconKind::ShieldHalf => {
            // Curved shield with left-half fill (`shield.lefthalf.filled`).
            poly(&[(2.4, 3.4), (7.0, 1.7), (11.6, 3.4)]);
            quad((2.4, 3.4), (2.4, 9.2), (7.0, 12.4));
            quad((11.6, 3.4), (11.6, 9.2), (7.0, 12.4));
            seg((7.0, 2.0), (7.0, 12.1));
            seg((4.8, 3.8), (4.8, 9.5));
            seg((5.9, 3.1), (5.9, 10.6));
        }
        ActionIconKind::HelpCircle => {
            // Circle with `?` (`questionmark.circle`).
            ring(7.0, 7.0, 5.35);
            arc(7.0, 5.4, 1.55, PI * 1.08, PI * 1.38);
            seg((7.0, 7.0), (7.0, 8.1));
            disc(7.0, 9.95, 0.78);
        }
        ActionIconKind::Display => {
            // Sleek macOS widescreen display (`display`).
            rrect(1.4, 2.0, 12.6, 9.2, 1.6);
            seg((7.0, 9.2), (7.0, 11.4));
            seg((4.6, 11.4), (9.4, 11.4));
        }
        ActionIconKind::VirtualDisplay => {
            // Symmetrical dashed rounded rectangle (`rectangle.dashed`) with uniform gaps.
            arc(3.4, 4.3, 1.8, PI, FRAC_PI_2);
            arc(10.6, 4.3, 1.8, -FRAC_PI_2, FRAC_PI_2);
            arc(10.6, 9.7, 1.8, 0.0, FRAC_PI_2);
            arc(3.4, 9.7, 1.8, FRAC_PI_2, FRAC_PI_2);
            seg((5.8, 2.5), (8.2, 2.5));
            seg((5.8, 11.5), (8.2, 11.5));
            seg((1.6, 6.65), (1.6, 7.35));
            seg((12.4, 6.65), (12.4, 7.35));
        }
        ActionIconKind::Viewfinder => {
            // Four rounded corner brackets (`viewfinder`).
            arc(3.6, 3.6, 1.8, PI, FRAC_PI_2);
            seg((3.6, 1.8), (4.9, 1.8));
            seg((1.8, 3.6), (1.8, 4.9));
            arc(10.4, 3.6, 1.8, -FRAC_PI_2, FRAC_PI_2);
            seg((9.1, 1.8), (10.4, 1.8));
            seg((12.2, 3.6), (12.2, 4.9));
            arc(10.4, 10.4, 1.8, 0.0, FRAC_PI_2);
            seg((12.2, 9.1), (12.2, 10.4));
            seg((9.1, 12.2), (10.4, 12.2));
            arc(3.6, 10.4, 1.8, FRAC_PI_2, FRAC_PI_2);
            seg((3.6, 12.2), (4.9, 12.2));
            seg((1.8, 9.1), (1.8, 10.4));
        }
        ActionIconKind::Pin => {
            // Diagonal pin (`pin`) for Remember Scale.
            seg((7.8, 2.0), (12.0, 6.2));
            poly(&[(8.6, 2.8), (5.7, 5.7), (4.0, 6.1), (7.9, 10.0), (8.3, 8.3), (11.2, 5.4)]);
            seg((5.9, 8.1), (2.2, 11.8));
        }
        ActionIconKind::TextFormat => {
            // Crisp 'A' glyph (`textformat`) for Sharp Text (4:4:4).
            poly(&[(3.0, 11.6), (7.0, 2.4), (11.0, 11.6)]);
            seg((4.5, 8.5), (9.5, 8.5));
        }
        ActionIconKind::Route => {
            // Branching arrow (`arrow.triangle.branch`) with smooth curve.
            seg((3.6, 2.3), (3.6, 11.7));
            quad((3.6, 8.8), (4.2, 5.6), (7.2, 5.6));
            seg((7.2, 5.6), (10.6, 5.6));
            poly(&[(8.6, 3.7), (10.6, 5.6), (8.6, 7.5)]);
        }
        ActionIconKind::Moon => {
            // Crescent moon (`moon`) from two exact intersecting circular arcs.
            let (ocx, ocy, r_out) = (7.0f32, 7.0f32, 5.0f32);
            let (icx, icy, r_in) = (10.4f32, 5.8f32, 4.2f32);
            let (dx, dy) = (icx - ocx, icy - ocy);
            let d = dx.hypot(dy);
            let phi = dy.atan2(dx);
            let alpha = ((r_out * r_out + d * d - r_in * r_in) / (2.0 * r_out * d)).acos();
            let t1 = phi - alpha;
            let t2 = phi + alpha;
            let p1 = (ocx + r_out * t1.cos(), ocy + r_out * t1.sin());
            let p2 = (ocx + r_out * t2.cos(), ocy + r_out * t2.sin());
            let it1 = (p1.1 - icy).atan2(p1.0 - icx);
            let it2 = (p2.1 - icy).atan2(p2.0 - icx);
            let in_sweep = (it1 - it2).rem_euclid(TAU);
            arc(ocx, ocy, r_out, t2, TAU - 2.0 * alpha);
            arc(icx, icy, r_in, it2, in_sweep);
        }
        ActionIconKind::Overlay => {
            // Outer rounded rectangle with filled inset (`rectangle.inset.filled`).
            rrect(1.5, 2.5, 12.5, 11.5, 1.8);
            rfill(3.7, 4.7, 10.3, 9.3, 1.0);
        }
        ActionIconKind::Unlock => {
            // Open padlock (`lock.open`) with raised open shackle and rounded body.
            arc(7.0, 4.0, 2.2, PI, PI * 0.80);
            seg((4.8, 4.0), (4.8, 6.2));
            rrect(2.9, 6.2, 11.1, 12.1, 1.6);
            seg((7.0, 8.4), (7.0, 9.9));
        }
        ActionIconKind::Keyboard => {
            // Compact rounded keyboard (`keyboard`).
            rrect(1.4, 3.3, 12.6, 10.7, 1.7);
            seg((3.5, 5.7), (4.5, 5.7));
            seg((6.5, 5.7), (7.5, 5.7));
            seg((9.5, 5.7), (10.5, 5.7));
            seg((4.2, 8.3), (9.8, 8.3));
        }
        ActionIconKind::Laptop => {
            // Laptop (`laptopcomputer`) with rounded display bezel.
            rrect(2.5, 2.6, 11.5, 9.2, 1.3);
            seg((1.2, 11.1), (12.8, 11.1));
        }
        ActionIconKind::DownloadCircle => {
            // Circle with down arrow (`arrow.down.circle`).
            ring(7.0, 7.0, 5.35);
            seg((7.0, 4.1), (7.0, 9.5));
            poly(&[(4.8, 7.4), (7.0, 9.6), (9.2, 7.4)]);
        }
        ActionIconKind::SpeakerSlash => {
            // Speaker cone with diagonal slash (`speaker.slash`).
            poly(&[(2.1, 5.4), (4.4, 5.4), (7.4, 2.9), (7.4, 11.1), (4.4, 8.6), (2.1, 8.6), (2.1, 5.4)]);
            seg((2.1, 2.1), (11.9, 11.9));
        }
        ActionIconKind::Gauge => {
            // Circular gauge dial with needle and pivot (`gauge.with.needle`).
            arc(7.0, 7.8, 5.1, PI * 0.82, PI * 1.36);
            seg((7.0, 8.6), (9.8, 5.3));
            disc(7.0, 8.6, 1.0);
        }
        ActionIconKind::Sparkles => {
            // SF Symbols `sparkles`: crisp 4-point concave star + delicate accent star.
            quad((6.0, 3.1), (6.45, 7.15), (10.5, 7.6));
            quad((10.5, 7.6), (6.45, 8.05), (6.0, 12.1));
            quad((6.0, 12.1), (5.55, 8.05), (1.5, 7.6));
            quad((1.5, 7.6), (5.55, 7.15), (6.0, 3.1));
            let ssw = 1.15 * s;
            c.aa_segment(pt(10.8, 1.6), pt(10.8, 4.8), ssw, col, 1.0);
            c.aa_segment(pt(9.2, 3.2), pt(12.4, 3.2), ssw, col, 1.0);
        }
        ActionIconKind::Speaker => {
            // Speaker cone with true circular sound waves (`speaker.wave.2`).
            poly(&[(1.7, 5.4), (4.0, 5.4), (7.0, 2.9), (7.0, 11.1), (4.0, 8.6), (1.7, 8.6), (1.7, 5.4)]);
            arc(7.0, 7.0, 2.65, -0.24 * PI, 0.48 * PI);
            arc(7.0, 7.0, 4.85, -0.28 * PI, 0.56 * PI);
        }
        ActionIconKind::Waveform => {
            // Vertical pill bars (`waveform`).
            seg((2.2, 6.0), (2.2, 8.0));
            seg((4.6, 4.0), (4.6, 10.0));
            seg((7.0, 2.0), (7.0, 12.0));
            seg((9.4, 4.2), (9.4, 9.8));
            seg((11.8, 5.8), (11.8, 8.2));
        }
        ActionIconKind::PlusCircle => {
            // Circle with `+` (`plus.circle`).
            ring(7.0, 7.0, 5.35);
            seg((7.0, 4.4), (7.0, 9.6));
            seg((4.4, 7.0), (9.6, 7.0));
        }
        ActionIconKind::Trash => {
            // Trash can (`trash`) with lid handle and rounded bottom.
            seg((2.4, 3.8), (11.6, 3.8));
            poly(&[(5.1, 3.8), (5.4, 2.1), (8.6, 2.1), (8.9, 3.8)]);
            poly(&[(3.6, 3.8), (4.2, 11.0), (4.9, 11.8), (9.1, 11.8), (9.8, 11.0), (10.4, 3.8)]);
            seg((5.8, 5.8), (5.8, 9.7));
            seg((8.2, 5.8), (8.2, 9.7));
        }
    }
}

#[allow(clippy::too_many_arguments, dead_code)]
pub(super) fn paint_mon_layout(
    c: &mut Canvas,
    m: &MonLayout,
    at: POINT,
    px: &dyn Fn(i32) -> i32,
    f: HFONT,
    f_sm: HFONT,
    st: &State,
    pal: &Pal,
    hits_out: &mut Vec<(MonAction, RECT)>,
) {
    let fonts = PopupFonts {
        regular: f,
        bold: c.font_weight(px(14), 600),
        small: f_sm,
        tiny: c.font(px(11), false),
    };
    paint_mon_layout_with_fonts(c, m, at, px, fonts, st, pal, hits_out);
}

#[allow(clippy::too_many_arguments)]
pub(super) fn paint_mon_layout_with_fonts(
    c: &Canvas,
    m: &MonLayout,
    at: POINT,
    px: &dyn Fn(i32) -> i32,
    fonts: PopupFonts,
    st: &State,
    pal: &Pal,
    hits_out: &mut Vec<(MonAction, RECT)>,
) {
    let pick_font = |mf: MonFont| fonts.pick(mf);
    let f_sm = fonts.small;
    let (dx, dy) = (at.x, at.y);
    let glass = c.is_glass();
    if !glass {
        let r = rect(dx, dy, dx + m.size.0, dy + m.size.1);
        c.round(&r, m.radius, Some(rgb(pal.pop_bg)), None);
    }
    for elem in &m.elems {
        match elem {
            MonElem::Fill { r: er, radius, fill, outline } => {
                if glass {
                    let fa = if *fill == Some(pal.hover) {
                        if theme::light() { (0x000000, 0.045) } else { (0xffffff, 0.075) }
                    } else if *fill == Some(pal.tag_host_bg) {
                        if theme::light() { (0x000000, 0.065) } else { (0xffffff, 0.10) }
                    } else if *fill == Some(pal.tag_temp_bg) {
                        if theme::light() { (0x6d47d9, 0.12) } else { (0x9c82ff, 0.20) }
                    } else if *fill == Some(pal.tag_auto_bg) {
                        if theme::light() { (0x28b44c, 0.13) } else { (0x30d158, 0.18) }
                    } else if *fill == Some(pal.red_tint) {
                        if theme::light() { (0xe0352b, 0.13) } else { (0xff453a, 0.20) }
                    } else {
                        (fill.unwrap_or(0), 0.72)
                    };
                    let oa = outline.map(|(col, w)| {
                        if col == pal.sep {
                            if theme::light() { (rgb(0x000000), 0.09, w) } else { (rgb(0xffffff), 0.14, w) }
                        } else {
                            (rgb(col), 0.55, w)
                        }
                    });
                    c.round_alpha(
                        &moved(er, dx, dy),
                        *radius,
                        fill.map(|_| (rgb(fa.0), fa.1)),
                        oa,
                    );
                } else {
                    c.round(&moved(er, dx, dy), *radius, fill.map(rgb), outline.map(|(col, w)| (rgb(col), w)));
                }
            }
            MonElem::Switch { r: sr, on, disabled } => {
                let dr = moved(sr, dx, dy);
                let sw_h = (dr.bottom - dr.top).max(1);
                let knob_d = (sw_h - px(4)).max(4);
                let knob_x = if *on { dr.right - px(2) - knob_d } else { dr.left + px(2) };
                let knob_r = rect(knob_x, dr.top + px(2), knob_x + knob_d, dr.top + px(2) + knob_d);
                if glass {
                    let (tr_col, tr_a) = if *on {
                        (pal.green, if *disabled { 0.44 } else { 0.90 })
                    } else {
                        (pal.glass_slider_track.0, if *disabled { pal.glass_slider_track.1 * 0.6 } else { pal.glass_slider_track.1 })
                    };
                    c.round_alpha(&dr, sw_h / 2, Some((rgb(tr_col), tr_a)), None);
                    c.round_alpha(&knob_r, knob_d / 2, Some((rgb(pal.slider_knob), if *disabled { 0.72 } else { 0.96 })), None);
                } else {
                    let track = if *on { pal.green } else { pal.slider_track };
                    c.round(&dr, sw_h / 2, Some(rgb(track)), None);
                    c.round(&knob_r, knob_d / 2, Some(rgb(pal.slider_knob)), None);
                }
            }
            MonElem::StatusDot { cx, cy, r: cr, color } => {
                if glass {
                    c.circle_alpha(dx + cx, dy + cy, *cr + px(2), Some((rgb(*color), 0.24)), None);
                }
                c.circle(dx + cx, dy + cy, *cr, Some(rgb(*color)), None);
            }
            MonElem::Radio { cx, cy, r: cr, active, disabled } => {
                if glass && *disabled {
                    let base = if theme::light() { 0x000000 } else { 0xffffff };
                    let a = if *active { 0.56 } else { 0.34 };
                    c.circle_alpha(dx + cx, dy + cy, *cr, None, Some((rgb(base), a, px(2).max(1))));
                    if *active {
                        c.circle_alpha(dx + cx, dy + cy, px(2).max(2), Some((rgb(base), a)), None);
                    }
                } else {
                    let ring = if *active { pal.radio_on } else { pal.radio_off };
                    c.circle(dx + cx, dy + cy, *cr, None, Some((rgb(ring), px(2).max(1))));
                    if *active {
                        c.circle(dx + cx, dy + cy, px(2).max(2), Some(rgb(pal.radio_on)), None);
                    }
                }
            }
            MonElem::PlusIcon { cx, cy, half, color } => {
                let (x, y, h) = ((dx + cx) as f32, (dy + cy) as f32, *half as f32);
                let sw = (px(16) as f32 / 16.0) * 1.6;
                c.lines(&[(x - h, y), (x + h, y)], sw, rgb(*color));
                c.lines(&[(x, y - h), (x, y + h)], sw, rgb(*color));
            }
            MonElem::ActionIcon { cx, cy, kind, color } => {
                paint_action_icon(c, px, dx + cx, dy + cy, *kind, *color);
            }
            MonElem::Line { l, r: lr, y } => {
                if glass {
                    c.fill_alpha(&rect(dx + l, dy + y, dx + lr, dy + y + 1), rgb(pal.glass_sep.0), pal.glass_sep.1);
                } else {
                    c.fill(&rect(dx + l, dy + y, dx + lr, dy + y + 1), rgb(pal.sep));
                }
            }
            MonElem::Text { r: tr_, text, color, center, font } => {
                let col = if glass {
                    if *color == pal.text2 {
                        if theme::light() { 0x3b3f4a } else { 0xcad0dc }
                    } else if *color == pal.text3 {
                        if theme::light() { 0x5c606c } else { 0x9ea5b4 }
                    } else {
                        *color
                    }
                } else {
                    *color
                };
                c.text(&moved(tr_, dx, dy), text, pick_font(*font), rgb(col), *center);
            }
            MonElem::Button { r: br, radius, text, action, style, active, disabled, font } => {
                let dr = moved(br, dx, dy);
                let idx = hits_out.len();
                let hot = !*disabled && st.mon_hover == Some(idx);
                let down = hot && st.mon_pressed == Some(idx);
                let text_col = if glass {
                    match style {
                        BtnStyle::Row => {
                            if hot {
                                c.round_alpha(&dr, *radius, Some((rgb(pal.glass_hover.0), pal.glass_hover.1)), None);
                            }
                            pal.text
                        }
                        BtnStyle::Chip => {
                            if *active {
                                let bg = match (hot, down) {
                                    (_, true) => pal.chip_on_down,
                                    (true, false) => pal.chip_on_hover,
                                    _ => pal.chip_on,
                                };
                                c.round_alpha(&dr, *radius, Some((rgb(bg), 0.94)), None);
                                pal.chip_on_fg
                            } else {
                                let (col, a) = if hot { pal.glass_chip_hover } else { pal.glass_chip_bg };
                                c.round_alpha(&dr, *radius, Some((rgb(col), a)), None);
                                pal.text
                            }
                        }
                        BtnStyle::Ghost => {
                            if hot {
                                c.round_alpha(&dr, *radius, Some((rgb(pal.glass_hover.0), pal.glass_hover.1)), None);
                            }
                            if hot { pal.text } else { pal.text2 }
                        }
                        BtnStyle::SubtleIcon => {
                            let (col, a) = if down {
                                if theme::light() { (0x000000, 0.14) } else { (0xffffff, 0.21) }
                            } else if hot {
                                pal.glass_chip_hover
                            } else {
                                pal.glass_chip_bg
                            };
                            let rim = if theme::light() {
                                (rgb(0x000000), if hot { 0.10 } else { 0.06 }, 1)
                            } else {
                                (rgb(0xffffff), if hot { 0.14 } else { 0.08 }, 1)
                            };
                            c.round_alpha(&dr, *radius, Some((rgb(col), a)), Some(rim));
                            if hot { pal.text } else { pal.text2 }
                        }
                        BtnStyle::Primary => {
                            if *disabled {
                                c.round_alpha(&dr, *radius, Some((rgb(pal.primary), 0.35)), None);
                                pal.text2
                            } else {
                                let bg = match (hot, down) {
                                    (_, true) => pal.primary_down,
                                    (true, false) => pal.primary_hover,
                                    _ => pal.primary,
                                };
                                c.round_alpha(&dr, *radius, Some((rgb(bg), 0.95)), None);
                                0xffffff
                            }
                        }
                        BtnStyle::Danger => {
                            let (col, a) = match (hot, down) {
                                (_, true) => pal.glass_disc_down,
                                (true, false) => pal.glass_disc_hover,
                                _ => pal.glass_disc_bg,
                            };
                            c.round_alpha(&dr, *radius, Some((rgb(col), a)), None);
                            if hot { 0xffffff } else { pal.red_fg }
                        }
                    }
                } else {
                    let (fill, tc): (Option<u32>, u32) = match style {
                        BtnStyle::Row => (if hot { Some(pal.hover) } else { None }, pal.text),
                        BtnStyle::Chip => {
                            let bg = match (*active, hot, down) {
                                (true, _, true) => pal.chip_on_down,
                                (true, true, _) => pal.chip_on_hover,
                                (true, false, _) => pal.chip_on,
                                (false, true, _) => pal.chip_hover,
                                (false, false, _) => pal.chip_bg,
                            };
                            (Some(bg), if *active { pal.chip_on_fg } else { pal.text })
                        }
                        BtnStyle::Ghost => {
                            let bg = if hot { Some(pal.hover) } else { None };
                            let tc = if hot { pal.text } else { pal.text2 };
                            (bg, tc)
                        }
                        BtnStyle::SubtleIcon => {
                            let bg = match (hot, down) {
                                (_, true) => pal.down,
                                (true, false) => pal.chip_hover,
                                _ => pal.chip_bg,
                            };
                            (Some(bg), if hot { pal.text } else { pal.text2 })
                        }
                        BtnStyle::Primary => {
                            if *disabled {
                                (Some(mix(pal.pop_bg, pal.primary, 0.40)), mix(pal.pop_bg, 0xffffff, 0.45))
                            } else {
                                let bg = match (hot, down) {
                                    (_, true) => pal.primary_down,
                                    (true, false) => pal.primary_hover,
                                    _ => pal.primary,
                                };
                                (Some(bg), 0xffffff)
                            }
                        }
                        BtnStyle::Danger => {
                            let bg = match (hot, down) {
                                (_, true) => pal.danger_down,
                                (true, false) => pal.danger_hover,
                                _ => pal.danger_bg,
                            };
                            (Some(bg), pal.red_fg)
                        }
                    };
                    if fill.is_some() {
                        let outline = if (matches!(style, BtnStyle::Chip) && !*active)
                            || matches!(style, BtnStyle::SubtleIcon)
                        {
                            Some((rgb(pal.chip_edge), 1))
                        } else {
                            None
                        };
                        c.round(&dr, *radius, fill.map(rgb), outline);
                    }
                    tc
                };
                if !text.is_empty() {
                    c.text(&dr, text, pick_font(*font), rgb(text_col), true);
                }
                if matches!(style, BtnStyle::SubtleIcon) && matches!(action, MonAction::Detach(..)) {
                    paint_action_icon(c, px, (dr.left + dr.right) / 2, (dr.top + dr.bottom) / 2, ActionIconKind::Popout, text_col);
                }
                if !*disabled {
                    hits_out.push((action.clone(), dr));
                }
            }
            MonElem::Input { r: ir, text, field } => {
                let dr = moved(ir, dx, dy);
                let focused = st.mon_field == Some(*field);
                if glass {
                    let (bg, bga) = if focused { pal.glass_input_focus } else { pal.glass_input_bg };
                    let rim = if focused { (rgb(pal.primary), 0.90, 1) } else { (rgb(pal.glass_input_edge.0), pal.glass_input_edge.1, 1) };
                    if focused {
                        c.round_alpha(&rect(dr.left - 2, dr.top - 2, dr.right + 2, dr.bottom + 2), px(10), None, Some((rgb(pal.primary), 0.25, 2)));
                    }
                    c.round_alpha(&dr, px(8), Some((rgb(bg), bga)), Some(rim));
                } else {
                    let bg = if focused { pal.input_focus } else { pal.input_bg };
                    let outline = if focused { (pal.primary, 1) } else { (pal.input_edge, 1) };
                    if focused {
                        c.round(
                            &rect(dr.left - 2, dr.top - 2, dr.right + 2, dr.bottom + 2),
                            px(10),
                            None,
                            Some((rgb(mix(pal.pop_bg, pal.primary, 0.25)), 2)),
                        );
                    }
                    c.round(&dr, px(8), Some(rgb(bg)), Some((rgb(outline.0), outline.1)));
                }
                let shown = if focused { format!("{text}|") } else { text.clone() };
                c.text(&dr, &shown, f_sm, rgb(pal.text), true);
                hits_out.push((MonAction::FocusField(*field), dr));
            }
        }
    }
}
