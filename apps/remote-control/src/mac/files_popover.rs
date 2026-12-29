//! Native AppKit NSPopover for file transfers in the macOS viewer.
use std::cell::{Cell, OnceCell, RefCell};

use objc2::{
    AnyThread, DefinedClass, MainThreadMarker, MainThreadOnly, define_class, msg_send,
    rc::{Retained, Weak},
    runtime::{AnyObject, NSObject, NSObjectProtocol, ProtocolObject},
    sel,
};
use objc2_app_kit::{
    NSAppearance, NSAppearanceNameDarkAqua, NSBezelStyle, NSBorderType, NSBox, NSBoxType, NSButton,
    NSCellImagePosition, NSColor, NSControlSize, NSEvent, NSFont, NSFontWeightMedium,
    NSDragOperation, NSDraggingDestination, NSDraggingInfo, NSFontWeightRegular, NSImageView, NSLineBreakMode,
    NSPasteboardTypeFileURL, NSPopover, NSPopoverBehavior,
    NSPopoverDelegate, NSProgressIndicator, NSProgressIndicatorStyle, NSResponder, NSScrollView,
    NSTextAlignment, NSTextField, NSTrackingArea, NSTrackingAreaOptions, NSView, NSViewController, NSWindowStyleMask,
};
use objc2_foundation::{NSArray, NSNotification, NSPoint, NSRect, NSRectEdge, NSSize, NSString, NSTimer};

use crate::{
    files::{Phase, TransferJobSnapshot, format_bytes},
    i18n::tr,
    proto::Msg,
    toolbar, viewer_menu, window,
};

const POPOVER_W: f64 = 320.0;
const HEADER_H: f64 = 44.0;
const ACTIVE_ROW_H: f64 = 52.0;
const IDLE_ROW_H: f64 = 40.0;
const MAX_ROWS: usize = 6;
const AUTO_CLOSE_SECS: f64 = 2.5;

#[derive(Clone, Copy)]
enum RowAction {
    None,
    Cancel,
    Retry,
}

struct JobRowUi {
    job_id: String,
    active: bool,
    view: Retained<NSView>,
    icon: Retained<NSImageView>,
    title: Retained<NSTextField>,
    detail: Retained<NSTextField>,
    progress: Option<Retained<NSProgressIndicator>>,
    button: Retained<NSButton>,
    action: RowAction,
}

struct Widgets {
    popover: Retained<NSPopover>,
    content: Retained<ContentView>,
    scroll: Retained<NSScrollView>,
    list: Retained<ListDocView>,
    send_btn: Retained<NSButton>,
    folder_btn: Retained<NSButton>,
    empty_lbl: Retained<NSTextField>,
}

#[derive(Default)]
pub(super) struct PopoverState {
    owner: super::Owner,
    ui: OnceCell<Widgets>,
    rows: RefCell<Vec<JobRowUi>>,
    completed_at_open: RefCell<Option<String>>,
    timer: RefCell<Option<(String, Retained<NSTimer>)>>,
    hovered: Cell<bool>,
}

define_class!(
    // SAFETY: NSView subclass on main thread; no Drop.
    #[unsafe(super(NSView, NSResponder, NSObject))]
    #[thread_kind = MainThreadOnly]
    #[name = "RcFilesPopoverListDocView"]
    struct ListDocView;

    unsafe impl NSObjectProtocol for ListDocView {}

    impl ListDocView {
        #[unsafe(method(isFlipped))]
        fn is_flipped(&self) -> bool {
            true
        }
    }
);

define_class!(
    // SAFETY: NSView subclass on main thread; no Drop.
    #[unsafe(super(NSView, NSResponder, NSObject))]
    #[thread_kind = MainThreadOnly]
    #[name = "RcFilesPopoverContentView"]
    #[ivars = Weak<FilesPopover>]
    struct ContentView;

    unsafe impl NSObjectProtocol for ContentView {}

    unsafe impl NSDraggingDestination for ContentView {
        #[unsafe(method(draggingEntered:))]
        fn dragging_entered(&self, sender: &ProtocolObject<dyn NSDraggingInfo>) -> NSDragOperation {
            self.ivars().load().map_or(NSDragOperation::None, |c| c.ivars().owner.drag_operation(sender))
        }

        #[unsafe(method(performDragOperation:))]
        fn perform_drag_operation(&self, sender: &ProtocolObject<dyn NSDraggingInfo>) -> bool {
            self.ivars().load().is_some_and(|c| c.ivars().owner.perform_drop(sender))
        }
    }

    impl ContentView {
        #[unsafe(method(isFlipped))]
        fn is_flipped(&self) -> bool {
            true
        }

        #[unsafe(method(mouseEntered:))]
        fn mouse_entered(&self, _ev: &NSEvent) {
            if let Some(ctrl) = self.ivars().load() {
                ctrl.set_hovered(true);
            }
        }

        #[unsafe(method(mouseExited:))]
        fn mouse_exited(&self, _ev: &NSEvent) {
            if let Some(ctrl) = self.ivars().load() {
                ctrl.set_hovered(false);
            }
        }
    }
);

define_class!(
    // SAFETY: NSObject subclass on main thread; no Drop.
    #[unsafe(super(NSObject))]
    #[thread_kind = MainThreadOnly]
    #[name = "RcFilesPopoverController"]
    #[ivars = PopoverState]
    pub(super) struct FilesPopover;

    unsafe impl NSObjectProtocol for FilesPopover {}

    unsafe impl NSPopoverDelegate for FilesPopover {
        #[unsafe(method(popoverWillClose:))]
        fn popover_will_close(&self, _n: &NSNotification) {
            let _scope = self.ivars().owner.bind();
            self.cancel_timer();
            self.ivars().hovered.set(false);
        }
    }

    impl FilesPopover {
        #[unsafe(method(sendFilesClicked:))]
        fn send_files_clicked(&self, _sender: Option<&AnyObject>) {
            let _scope = self.ivars().owner.bind();
            super::open_send_files_panel();
        }

        #[unsafe(method(openFolderClicked:))]
        fn open_folder_clicked(&self, _sender: Option<&AnyObject>) {
            let _scope = self.ivars().owner.bind();
            self.close();
            if viewer_menu::files_caps(window::input(), toolbar::has_file_peer()).can_open_remote_dir {
                window::send_ctrl(Msg::OpenFileTransferDir);
            }
        }

        #[unsafe(method(jobActionClicked:))]
        fn job_action_clicked(&self, sender: &NSButton) {
            let _scope = self.ivars().owner.bind();
            let action = self.ivars().rows.borrow().get(sender.tag() as usize).map(|r| (r.action, r.job_id.clone()));
            match action {
                Some((RowAction::Cancel, id)) => toolbar::cancel_file_job(id),
                Some((RowAction::Retry, id)) => toolbar::retry_file_job(id),
                _ => {}
            }
        }

        #[unsafe(method(autoCloseTimerFired:))]
        fn auto_close_timer_fired(&self, _timer: &NSTimer) {
            let _scope = self.ivars().owner.bind();
            let Some((scheduled, _)) = self.ivars().timer.take() else { return };
            let jobs = toolbar::file_jobs();
            if self.new_completion(&jobs) == Some(scheduled.as_str()) {
                self.close();
            } else {
                self.update_auto_close(&jobs);
            }
        }
    }
);

pub(super) fn is_active_phase(phase: Phase) -> bool {
    matches!(phase, Phase::Preparing | Phase::Transferring | Phase::Reconnecting)
}

// The file hub inserts new jobs at the front and updates existing jobs in place.
fn completed_since<'a>(jobs: &'a [TransferJobSnapshot], acknowledged: Option<&str>) -> Option<&'a str> {
    let id = jobs.first()?.job_id.as_str();
    (Some(id) != acknowledged && jobs.iter().all(|j| j.phase == Phase::Completed)).then_some(id)
}

fn fmt_eta(secs: u64) -> String {
    if secs >= 3600 {
        format!("{}h {}m", secs / 3600, (secs % 3600) / 60)
    } else if secs >= 60 {
        format!("{}m {}s", secs / 60, secs % 60)
    } else {
        format!("{secs}s")
    }
}

fn row_label(mtm: MainThreadMarker, parent: &NSView, frame: NSRect, font: &NSFont, color: &NSColor) -> Retained<NSTextField> {
    let lbl = NSTextField::labelWithString(&NSString::from_str(""), mtm);
    lbl.setFrame(frame);
    lbl.setFont(Some(font));
    lbl.setTextColor(Some(color));
    lbl.setLineBreakMode(NSLineBreakMode::ByTruncatingTail);
    lbl.setMaximumNumberOfLines(1);
    parent.addSubview(&lbl);
    lbl
}

fn job_detail(job: &TransferJobSnapshot) -> (String, &'static str, Retained<NSColor>, RowAction, Option<(&'static str, &'static str)>) {
    match job.phase {
        Phase::Preparing | Phase::Transferring | Phase::Reconnecting => {
            let text = match job.phase {
                Phase::Reconnecting => crate::view::reconnecting_file_line(job),
                Phase::Preparing => tr("准备中…", "Preparing…").into(),
                _ => match job.eta_secs.filter(|&s| s > 0) {
                    Some(eta) => format!("{} · {}", job.progress_line(), fmt_eta(eta)),
                    None => job.progress_line(),
                },
            };
            let (action, btn) = if job.can_cancel {
                (RowAction::Cancel, Some(("xmark.circle", tr("取消", "Cancel"))))
            } else {
                (RowAction::None, None)
            };
            (text, "arrow.up.circle.fill", NSColor::controlAccentColor(), action, btn)
        }
        Phase::Completed => (
            format!("{} · {}", tr("已发送", "Sent"), format_bytes(job.bytes_total.max(job.bytes_done))),
            "checkmark.circle.fill",
            NSColor::systemGreenColor(),
            RowAction::None,
            None,
        ),
        Phase::Failed | Phase::Cancelled => {
            let text = if job.phase == Phase::Failed {
                job.error_message.clone().unwrap_or_else(|| tr("传输失败", "Transfer failed").into())
            } else {
                tr("已取消", "Canceled").into()
            };
            let (icon, color) = if job.phase == Phase::Failed {
                ("exclamationmark.circle.fill", NSColor::systemRedColor())
            } else {
                ("xmark.circle", NSColor::secondaryLabelColor())
            };
            let (action, btn) = if job.can_retry {
                (RowAction::Retry, Some(("arrow.clockwise.circle", tr("重试", "Retry"))))
            } else {
                (RowAction::None, None)
            };
            (text, icon, color, action, btn)
        }
    }
}

impl FilesPopover {
    pub(super) fn new(mtm: MainThreadMarker) -> Retained<Self> {
        let this = Self::alloc(mtm).set_ivars(PopoverState::default());
        let ctrl: Retained<Self> = unsafe { msg_send![super(this), init] };

        let content_this = ContentView::alloc(mtm).set_ivars(Weak::from_retained(&ctrl));
        let content: Retained<ContentView> = unsafe {
            msg_send![super(content_this), initWithFrame: NSRect::new(NSPoint::new(0.0, 0.0), NSSize::new(POPOVER_W, 92.0))]
        };
        let opts = NSTrackingAreaOptions::MouseEnteredAndExited
            | NSTrackingAreaOptions::ActiveAlways
            | NSTrackingAreaOptions::InVisibleRect;
        let area = unsafe {
            NSTrackingArea::initWithRect_options_owner_userInfo(
                NSTrackingArea::alloc(),
                NSRect::default(),
                opts,
                Some(&*content),
                None,
            )
        };
        content.addTrackingArea(&area);
        content.registerForDraggedTypes(&NSArray::from_slice(&[unsafe { NSPasteboardTypeFileURL }]));

        let make_btn = |title: &str, icon: &str, x: f64, action| -> Retained<NSButton> {
            let btn = unsafe {
                NSButton::buttonWithTitle_target_action(
                    &NSString::from_str(title),
                    Some(&*ctrl),
                    Some(action),
                    mtm,
                )
            };
            btn.setFrame(NSRect::new(NSPoint::new(x, 10.0), NSSize::new(144.0, 24.0)));
            btn.setBezelStyle(NSBezelStyle::Push);
            btn.setControlSize(NSControlSize::Small);
            btn.setFont(Some(&NSFont::systemFontOfSize(12.0)));
            btn.setImagePosition(NSCellImagePosition::ImageLeading);
            if let Some(img) = super::symbol_image(icon, 12.0, None, None) {
                btn.setImage(Some(&img));
            }
            content.addSubview(&btn);
            btn
        };
        let send_btn = make_btn(tr("发送文件…", "Send Files…"), "paperplane", 12.0, sel!(sendFilesClicked:));
        let folder_btn = make_btn(tr("打开文件目录", "Open File Folder"), "folder", 164.0, sel!(openFolderClicked:));

        let sep = NSBox::initWithFrame(
            NSBox::alloc(mtm),
            NSRect::new(NSPoint::new(12.0, HEADER_H), NSSize::new(POPOVER_W - 24.0, 1.0)),
        );
        sep.setBoxType(NSBoxType::Separator);
        content.addSubview(&sep);

        let empty_lbl = NSTextField::labelWithString(&NSString::from_str(""), mtm);
        empty_lbl.setFrame(NSRect::new(NSPoint::new(14.0, HEADER_H + 14.0), NSSize::new(POPOVER_W - 28.0, 20.0)));
        empty_lbl.setAlignment(NSTextAlignment::Center);
        empty_lbl.setFont(Some(&NSFont::systemFontOfSize(12.0)));
        empty_lbl.setTextColor(Some(&NSColor::secondaryLabelColor()));
        content.addSubview(&empty_lbl);

        let list: Retained<ListDocView> = unsafe {
            msg_send![super(ListDocView::alloc(mtm).set_ivars(())), initWithFrame: NSRect::new(NSPoint::new(0.0, 0.0), NSSize::new(POPOVER_W, 0.0))]
        };
        let scroll = NSScrollView::initWithFrame(
            NSScrollView::alloc(mtm),
            NSRect::new(NSPoint::new(0.0, HEADER_H + 8.0), NSSize::new(POPOVER_W, 0.0)),
        );
        scroll.setDrawsBackground(false);
        scroll.setBorderType(NSBorderType::NoBorder);
        scroll.setHasVerticalScroller(true);
        scroll.setAutohidesScrollers(true);
        scroll.setDocumentView(Some(&list));
        scroll.setHidden(true);
        content.addSubview(&scroll);

        let vc = NSViewController::init(NSViewController::alloc(mtm));
        vc.setView(&content);

        let popover = NSPopover::init(NSPopover::alloc(mtm));
        popover.setBehavior(NSPopoverBehavior::Semitransient);
        popover.setAppearance(NSAppearance::appearanceNamed(unsafe { NSAppearanceNameDarkAqua }).as_deref());
        popover.setContentViewController(Some(&vc));
        popover.setDelegate(Some(ProtocolObject::from_ref(&*ctrl)));

        let _ = ctrl.ivars().ui.set(Widgets { popover, content, scroll, list, send_btn, folder_btn, empty_lbl });
        ctrl
    }

    fn ui(&self) -> &Widgets {
        self.ivars().ui.get().expect("initialized in new")
    }

    pub(super) fn is_shown(&self) -> bool {
        self.ui().popover.isShown()
    }

    pub(super) fn show(&self, button: Option<&NSButton>, picture: &NSView) {
        let jobs = toolbar::file_jobs();
        self.sync_ui(&jobs);
        // An explicit show (including a second drop) acknowledges what's already finished.
        self.ivars().completed_at_open.replace(completed_since(&jobs, None).map(str::to_owned));
        let p = &self.ui().popover;
        if !p.isShown() {
            let button = button.filter(|b| !b.isHiddenOrHasHiddenAncestor() && b.window().is_some()
                && picture.window().is_some_and(|w| !w.styleMask().contains(NSWindowStyleMask::FullScreen)
                    && w.toolbar().is_some_and(|t| t.isVisible())));
            if let Some(b) = button {
                p.showRelativeToRect_ofView_preferredEdge(b.bounds(), b, NSRectEdge::MinY);
            } else {
                // PictureView is flipped: its top edge is bounds.origin.y (visibleRect can extend
                // above bounds into negative y on macOS 14+ when clipsToBounds is false, which makes
                // NSPopover silently refuse to show).
                let bounds = picture.bounds();
                let top = NSPoint::new(bounds.origin.x + (bounds.size.width - 1.0) * 0.5, bounds.origin.y);
                p.showRelativeToRect_ofView_preferredEdge(NSRect::new(top, NSSize::new(1.0, 1.0)), picture, NSRectEdge::MaxY);
            }
        }
        self.update_auto_close(&jobs);
    }

    pub(super) fn close(&self) {
        self.cancel_timer();
        self.ivars().hovered.set(false);
        let p = &self.ui().popover;
        if p.isShown() {
            p.close();
        }
    }

    pub(super) fn refresh_if_shown(&self, jobs: &[TransferJobSnapshot]) {
        if self.is_shown() {
            self.sync_ui(jobs);
            self.update_auto_close(jobs);
        }
    }

    fn set_hovered(&self, hovered: bool) {
        let _scope = self.ivars().owner.bind();
        self.ivars().hovered.set(hovered);
        if hovered {
            self.cancel_timer();
        } else {
            self.update_auto_close(&toolbar::file_jobs());
        }
    }

    fn cancel_timer(&self) {
        if let Some((_, t)) = self.ivars().timer.take() {
            t.invalidate();
        }
    }

    fn new_completion<'a>(&self, jobs: &'a [TransferJobSnapshot]) -> Option<&'a str> {
        if !self.is_shown() || self.ivars().hovered.get() { return None; }
        completed_since(jobs, self.ivars().completed_at_open.borrow().as_deref())
    }

    fn update_auto_close(&self, jobs: &[TransferJobSnapshot]) {
        let next = self.new_completion(jobs);
        if self.ivars().timer.borrow().as_ref().map(|(id, _)| id.as_str()) == next { return; }
        self.cancel_timer();
        if let Some(id) = next {
            let timer = unsafe {
                NSTimer::scheduledTimerWithTimeInterval_target_selector_userInfo_repeats(
                    AUTO_CLOSE_SECS, self, sel!(autoCloseTimerFired:), None, false,
                )
            };
            self.ivars().timer.replace(Some((id.to_owned(), timer)));
        }
    }

    fn sync_ui(&self, jobs: &[TransferJobSnapshot]) {
        let ui = self.ui();
        let caps = viewer_menu::files_caps(window::input(), toolbar::has_file_peer());
        ui.send_btn.setEnabled(caps.can_send);
        ui.folder_btn.setEnabled(caps.can_open_remote_dir);

        ui.empty_lbl.setHidden(!jobs.is_empty());
        if jobs.is_empty() {
            let hint = if caps.can_send {
                tr("拖入本机文件到窗口即可发送", "Drop local files onto this window to send")
            } else if !window::input() {
                tr("只读会话无法发送文件", "File transfer is unavailable in a read-only session")
            } else {
                tr("文件传输通道连接中…", "Connecting file transfer channel…")
            };
            ui.empty_lbl.setStringValue(&NSString::from_str(hint));
        }

        let same_shape = {
            let rows = self.ivars().rows.borrow();
            rows.len() == jobs.len()
                && rows.iter().zip(jobs).all(|(r, j)| r.job_id == j.job_id && r.active == is_active_phase(j.phase))
        };

        if !same_shape {
            self.rebuild_rows(jobs);
        }

        let mut rows = self.ivars().rows.borrow_mut();
        for (row, job) in rows.iter_mut().zip(jobs) {
            update_row(row, job);
        }
    }

    fn rebuild_rows(&self, jobs: &[TransferJobSnapshot]) {
        let mtm = self.mtm();
        let ui = self.ui();
        {
            let mut rows = self.ivars().rows.borrow_mut();
            for row in rows.drain(..) {
                row.view.removeFromSuperview();
            }
        }

        let title_font = NSFont::systemFontOfSize_weight(12.5, unsafe { NSFontWeightMedium });
        let detail_font = NSFont::monospacedDigitSystemFontOfSize_weight(11.0, unsafe { NSFontWeightRegular });
        let title_color = NSColor::labelColor();
        let detail_color = NSColor::secondaryLabelColor();

        let mut y = 0.0;
        let mut visible_h = 0.0;
        let mut built = Vec::with_capacity(jobs.len());
        for (idx, job) in jobs.iter().enumerate() {
            let active = is_active_phase(job.phase);
            let h = if active { ACTIVE_ROW_H } else { IDLE_ROW_H };
            let row_view = NSView::initWithFrame(
                NSView::alloc(mtm),
                NSRect::new(NSPoint::new(12.0, y), NSSize::new(POPOVER_W - 24.0, h)),
            );

            let icon = NSImageView::initWithFrame(
                NSImageView::alloc(mtm),
                NSRect::new(NSPoint::new(0.0, h - 18.0), NSSize::new(16.0, 16.0)),
            );
            row_view.addSubview(&icon);

            let title = row_label(
                mtm,
                &row_view,
                NSRect::new(NSPoint::new(22.0, h - 19.0), NSSize::new(POPOVER_W - 76.0, 18.0)),
                &title_font,
                &title_color,
            );

            let button = unsafe {
                NSButton::buttonWithTitle_target_action(&NSString::from_str(""), Some(self), Some(sel!(jobActionClicked:)), mtm)
            };
            button.setFrame(NSRect::new(NSPoint::new(POPOVER_W - 48.0, h - 20.0), NSSize::new(22.0, 20.0)));
            button.setBordered(false);
            button.setImagePosition(NSCellImagePosition::ImageOnly);
            button.setTag(idx as isize);
            row_view.addSubview(&button);

            let progress = if active {
                let bar = NSProgressIndicator::initWithFrame(
                    NSProgressIndicator::alloc(mtm),
                    NSRect::new(NSPoint::new(22.0, 22.0), NSSize::new(POPOVER_W - 48.0, 8.0)),
                );
                bar.setStyle(NSProgressIndicatorStyle::Bar);
                bar.setControlSize(NSControlSize::Small);
                bar.setMinValue(0.0);
                bar.setMaxValue(100.0);
                bar.setIndeterminate(false);
                row_view.addSubview(&bar);
                Some(bar)
            } else {
                None
            };

            let detail = row_label(
                mtm,
                &row_view,
                NSRect::new(NSPoint::new(22.0, 4.0), NSSize::new(POPOVER_W - 48.0, 15.0)),
                &detail_font,
                &detail_color,
            );

            ui.list.addSubview(&row_view);
            built.push(JobRowUi {
                job_id: job.job_id.clone(),
                active,
                view: row_view,
                icon,
                title,
                detail,
                progress,
                button,
                action: RowAction::None,
            });
            y += h + 4.0;
            if idx < MAX_ROWS {
                visible_h = y;
            }
        }
        *self.ivars().rows.borrow_mut() = built;

        ui.list.setFrameSize(NSSize::new(POPOVER_W, y));
        ui.scroll.setFrame(NSRect::new(NSPoint::new(0.0, HEADER_H + 8.0), NSSize::new(POPOVER_W, visible_h)));
        ui.scroll.setHidden(jobs.is_empty());

        let total_h = if jobs.is_empty() { 92.0 } else { HEADER_H + 8.0 + visible_h + 6.0 };
        ui.content.setFrameSize(NSSize::new(POPOVER_W, total_h));
        ui.popover.setContentSize(NSSize::new(POPOVER_W, total_h));
    }
}

fn update_row(row: &mut JobRowUi, job: &TransferJobSnapshot) {
    let (detail_text, icon_name, icon_color, action, btn_spec) = job_detail(job);
    row.title.setStringValue(&NSString::from_str(&job.title));
    let detail = NSString::from_str(&detail_text);
    row.detail.setStringValue(&detail);
    row.detail.setToolTip(Some(&detail));
    if let Some(img) = super::symbol_image(icon_name, 13.0, None, Some(&icon_color)) {
        row.icon.setImage(Some(&img));
    }
    if let Some(bar) = row.progress.as_ref() {
        let indet = job.phase == Phase::Preparing || job.bytes_total == 0;
        if bar.isIndeterminate() != indet {
            bar.setIndeterminate(indet);
            unsafe {
                if indet {
                    bar.startAnimation(None);
                } else {
                    bar.stopAnimation(None);
                }
            }
        }
        if !indet {
            let pct = (job.bytes_done.min(job.bytes_total) as f64 / job.bytes_total as f64) * 100.0;
            bar.setDoubleValue(pct);
        }
    }
    row.action = action;
    match btn_spec {
        Some((sym_name, tip)) => {
            if let Some(img) = super::symbol_image(sym_name, 13.0, None, Some(&NSColor::secondaryLabelColor())) {
                row.button.setImage(Some(&img));
            }
            row.button.setToolTip(Some(&NSString::from_str(tip)));
            row.button.setHidden(false);
        }
        None => row.button.setHidden(true),
    }
}
