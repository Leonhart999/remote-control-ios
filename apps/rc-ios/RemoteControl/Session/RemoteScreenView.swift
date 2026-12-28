import Combine
import GameController
import RcCore
import SwiftUI
import UIKit

/// Only the numeric label observes pinch updates, not the session overlay and video view.
@MainActor
final class ZoomBadgeState: ObservableObject {
    @Published var scale: CGFloat = 1
}

/// Lets SwiftUI controls reach the UIKit screen view (zoom reset, wheels, keyboard focus).
@MainActor
final class ScreenController: ObservableObject {
    @Published var zoomed = false
    @Published var capturingMouse = false
    @Published var mouseLockPaused = false
    func cancelPausedMouseLock() { view?.cancelPausedMouseLock() }
    let zoomBadge = ZoomBadgeState()
    weak var view: RemoteScreenView?

    func resetZoom() { view?.resetZoom() }
    func startMouseLock() { view?.startMouseLock() }
    /// Before wheel steps: in direct mode the host cursor goes to the last tapped spot so
    /// Windows scrolls the pane under the finger, not wherever the mouse was.
    func prepareWheel() { view?.prepareWheel() }
    /// Pan wheel: `nx`, `ny` in -1…1 (stick deflection), `dt` seconds since the last step.
    func panStep(nx: CGFloat, ny: CGFloat, dt: CGFloat) { view?.panByWheel(nx: nx, ny: ny, dt: dt) }
    /// Pan wheel let go.
    func panEnded() { view?.panWheelEnded() }
    /// Flushes any pending tap in Rust's gesture surface before keyboard/modifier input.
    func flushPendingTap() { view?.flushPendingTap() }
    /// Rust input_surface confirmed a tap at normalized stream coordinates.
    func handleConfirmedTap(nx: CGFloat, ny: CGFloat) { view?.handleConfirmedTap(nx: nx, ny: ny) }
    /// The picture is about to change (another monitor): drop any gesture in progress.
    func cancelInput() { view?.cancelInput() }
    /// Gives the hardware keyboard back to the remote screen.
    func focusScreen() { _ = view?.becomeFirstResponder() }
}

/// The remote desktop: video, host cursor, and all touch / pencil / trackpad / keyboard input.
/// Trackpad and direct finger gestures run in Rust (`rc_mobile_ffi` `input_surface` + `rc_tick_frame`).
final class RemoteScreenView: UIView {
    // Inputs from SwiftUI.
    var streamSize = CGSize(width: 1920, height: 1080) {
        didSet {
            if streamSize != oldValue {
                relayout()
                syncInputSurface()
            }
        }
    }
    var monitorSize: CGSize?
    var touchMode: TouchMode = .trackpad {
        didSet {
            guard touchMode != oldValue else { return }
            cancelGesture()
            if touchMode == .native { unbindSurface() }
            relayout()
            syncInputSurface()
        }
    }
    var cursorGlyph: CursorGlyph? { didSet { updateCursor() } }
    var cursorVisible = true { didSet { if cursorVisible != oldValue { updateCursor() } } }
    var cursorMetaKind = 0
    var toggleKeyboardHandler: () -> Void = {}
    /// After a gesture's click went out: armed key bar modifiers come up.
    var releaseModifiersHandler: () -> Void = {}
    /// True for a modifier scan code the key bar holds down on the computer.
    var latchedModifier: (Int) -> Bool = { _ in false }
    /// Restarts the toolbar's idle timer.
    var onScreenInteraction: () -> Void = {}
    /// Shows a brief toast when Apple Pencil double-tap toggles eraser mode.
    var onToast: (String) -> Void = { _ in }
    /// Top area covered by the open key bar (points), for IME lift calculation.
    var topCoveredInset: CGFloat = 0 { didSet { if topCoveredInset != oldValue { setNeedsLayout() } } }
    /// Keyboard frame in the screen's coordinate space.
    var keyboardFrame: CGRect? {
        didSet {
            if keyboardFrame != oldValue {
                imeLiftSuppressed = false
                setNeedsLayout()
            }
        }
    }
    var isActive = false
    var inputEnabled = false { didSet { if oldValue && !inputEnabled { cancelInput() } } }
    weak var modifiers: KeyModifiers?
    weak var controller: ScreenController?

    private let bridge = RcBridge.shared
    private let video: VideoPipeline
    private weak var model: AppModel?
    private let cursorLayer = CALayer()
    private var hostCursorObservation: AnyCancellable?
    private var hostCursorPosition: CGPoint?

    private var canSendInput: Bool {
        inputEnabled && model?.canSendSessionInput == true
    }

    private weak var mouseLock: MouseLockController?
    private var autoMouseLock = AutoMouseLockPolicy()
    var canCaptureMouse: Bool {
        canSendInput && isActive && video.isHost(self) && window?.isKeyWindow == true
    }

    private var canAutoCaptureMouse: Bool {
        guard canCaptureMouse,
              let window,
              let presenter = window.rootViewController, presenter.presentedViewController == nil,
              let mouse = GCMouse.current ?? GCMouse.mice().first, mouse.mouseInput != nil,
              let scene = window.windowScene, scene.pointerLockState != nil, !AppModel.isWindowed(scene)
        else { return false }
        return true
    }

    private var canProbeIme: Bool {
        guard let model,
              canSendInput,
              model.feedbackPrefs.tapTextAutoIme,
              !model.hostMac,
              !model.remoteRelativeMouse,
              mouseLock == nil,
              modifiers?.anyActive != true,
              heldKeys.isEmpty,
              !pointerHovering,
              pointerTouch == nil
        else { return false }
        return true
    }

    func mouseLockText(_ zh: String, _ en: String) -> String { model?.tr(zh, en) ?? en }

    func noteLockedMouseInteraction() {
        if pendingWin != nil { pendingWinUsed = true }
    }

    func reportLockUnavailable() {
        onToast(mouseLockText("请让本应用独占 iPad 全屏后再锁定鼠标。", "Use the app full screen on iPad to lock the mouse."))
    }

    private var mouseSyncScheduled = false
    private weak var manualMouse: GCMouse?

    // Present/dismiss outside updateUIView and only act on the current session's latest state.
    func scheduleMouseLockSync() {
        guard !mouseSyncScheduled, let model, isActive, inputEnabled,
              model.remoteRelativeMouse || autoMouseLock.hostRequested || autoMouseLock.isLocked || autoMouseLock.manualPaused else { return }
        let token = model.sessionGeneration
        mouseSyncScheduled = true
        DispatchQueue.main.async { [weak self, weak model] in
            guard let self else { return }
            self.mouseSyncScheduled = false
            guard let model, model.matchesSessionToken(token), self.canCaptureMouse else { return }
            let action = self.autoMouseLock.onHostRelativeMouse(
                active: model.remoteRelativeMouse, canAutoLock: self.mouseLock == nil && self.canAutoCaptureMouse,
                cursorVisible: model.cursorVisible, escapeHeld: self.mouseLock?.escapeHeld == true
            )
            switch action {
            case .startAutoLock:
                self.startMouseLock(automatic: true)
            case .resumeManualLock:
                guard let mouse = self.manualMouse, GCMouse.mice().contains(where: { $0 === mouse }) else {
                    self.cancelPausedMouseLock()
                    return
                }
                self.startMouseLock(resuming: mouse)
            case .pauseManualLock, .stopAutoLock:
                self.mouseLock?.stop(userInitiated: false)
            case .none:
                break
            }
        }
    }

    func cancelPausedMouseLock() {
        guard autoMouseLock.manualPaused else { return }
        autoMouseLock.didEndLock(userInitiated: true)
        manualMouse = nil
        publishMouseState()
    }

    private func publishMouseState() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let controller = self.controller, controller.view === self else { return }
            if controller.capturingMouse != self.autoMouseLock.isLocked {
                controller.capturingMouse = self.autoMouseLock.isLocked
            }
            if controller.mouseLockPaused != self.autoMouseLock.manualPaused {
                controller.mouseLockPaused = self.autoMouseLock.manualPaused
            }
        }
    }

    func resetAutoMouseLock() {
        autoMouseLock.reset()
        manualMouse = nil
        publishMouseState()
    }

    func startMouseLock(automatic: Bool = false, resuming: GCMouse? = nil) {
        guard canCaptureMouse, mouseLock == nil, let model, let window,
              let presenter = window.rootViewController, presenter.presentedViewController == nil else { return }
        guard let mouse = resuming ?? GCMouse.current ?? GCMouse.mice().first, mouse.mouseInput != nil else {
            if !automatic {
                onToast(mouseLockText("请先连接支持相对移动的外接鼠标。", "Connect a mouse that supports relative movement first."))
            }
            return
        }
        guard let scene = window.windowScene, scene.pointerLockState != nil, !AppModel.isWindowed(scene) else {
            if !automatic {
                reportLockUnavailable()
            }
            return
        }
        cancelInput()
        modifiers?.releaseAll()
        let token = model.sessionGeneration
        let lock = MouseLockController(screen: self, mouse: mouse, automatic: automatic) { [weak model] in
            model?.matchesSessionToken(token) == true
        }
        mouseLock = lock
        manualMouse = automatic ? nil : mouse
        autoMouseLock.didStartLock(automatic: automatic, cursorVisible: model.cursorVisible)
        publishMouseState()
        lock.didFinish = { [weak self, weak model] userInitiated in
            guard let self else { return }
            self.mouseLock = nil
            self.autoMouseLock.didEndLock(userInitiated: userInitiated)
            if model?.matchesSessionToken(token) == true {
                self.releaseHardwareKeys()
            } else {
                self.stopKeyRepeat()
                self.heldKeys.removeAll()
                self.pendingWin = nil
            }
            if !self.autoMouseLock.manualPaused { self.manualMouse = nil }
            self.publishMouseState()
            self.updateCursor()
        }
        updateCursor()
        presenter.present(lock, animated: false)
    }

    // Local view of the picture.
    private var zoom: CGFloat = 1
    private var pan = CGPoint.zero
    /// The exact pan used by the video frame, including IME lift.
    private var drawPan = CGPoint.zero
    private var cursorNorm = CGPoint(x: 0.5, y: 0.5)
    private var lastTapNorm = CGPoint(x: 0.5, y: 0.5)
    private let pencilIndicator = PencilHoverIndicator()
    private var hoverStream = PencilHoverStream()
    private var hoverFrame: CGRect? { hoverStream.latest?.frame }
    private var hoverTick: CADisplayLink?
    private var pencilEraserMode = false
    private var pencilStrokeFlags = 0
    private var lastPenNorm = CGPoint(x: 0.5, y: 0.5)

    // Tuning in points.
    private let touchSlop: CGFloat = 8
    private let autoPanMargin: CGFloat = 28

    // Rust input_surface state (trackpad & direct modes).
    private var active: [UITouch] = []
    private var touchSlots: [ObjectIdentifier: UInt8] = [:]
    private var surfaceToken: UInt64 = 0
    private var surfaceMode = ""
    private var surfaceSize = CGSize.zero
    private var surfaceVideo = CGSize.zero
    private var surfaceImeLiftY: CGFloat = 0
    private var imeLiftSuppressed = false
    private var lastSurfaceMs: Int64 = 0
    private var frameLink: CADisplayLink?
    private var deadlineTimer: Timer?

    // Native multi-touch state (`touchMode == .native`).
    private var nativeToken: UInt64 = 0
    private var nativeSlots: [ObjectIdentifier: (slot: UInt8, point: CGPoint)] = [:]
    private var nativeHold: DispatchWorkItem?
    private var nativeTapDown: (id: ObjectIdentifier, origin: CGPoint, ms: Int64, probeIme: Bool)?
    private var pendingNativeMove: [(slot: UInt8, phase: UInt8, point: CGPoint)]?
    private var nativeMoveTick: CADisplayLink?

    private var lastMouseSentMs: Double = 0
    private var lastSentMouseNorm: CGPoint?
    private var lastPanMouseMs: Double = 0

    // Apple Pencil and iPad trackpad / mouse.
    private var penTouch: UITouch?
    private var pointerTouch: UITouch?
    /// Further pointer touches UIKit may start for a second button while one is held.
    private var extraPointerTouches: [UITouch] = []
    /// Host mouse buttons (0 left, 1 right, 2 middle, 3 X1, 4 X2) held by the iPad pointer.
    private var pointerButtons = Set<Int>()
    private var scrollRemainder = CGPoint.zero
    /// Last iPad pointer position in the view, for panning at the edges while zoomed.
    private var pointerPos = CGPoint.zero
    private var pointerHovering = false
    private var pointerEdgeTimer: Timer?
    private var pointerInteraction: UIPointerInteraction?
    /// The iPad's own pointer is hidden while the host cursor is drawn (trackpad mode).
    private var systemPointerHidden = false

    // Fallback arrow while the host has sent no cursor shape.
    private let fallbackCursorLayer = CALayer()
    private let fallbackCursorOutline = CAShapeLayer()
    private let fallbackCursorFill = CAShapeLayer()
    private var fallbackCursorSide: CGFloat = 0

    // Hardware keyboard.
    private var heldKeys = Set<Int>()
    private var pendingWin: Int?
    private var pendingWinUsed = false
    private var keyRepeatTimer: Timer?
    private var repeatingScan = 0

    // Framing the window the session was opened on.
    private var windowTarget: WindowFocusTarget?
    private var focusMonitor = 0
    private var userAdjustedViewport = false
    private var lastFocusInputs: FocusInputs?

    private var feedbackPrefs: FeedbackPrefs { model?.feedbackPrefs ?? .defaults }

    private var activeGestureHapticLevel: HapticLevel {
        touchMode == .direct ? feedbackPrefs.directHaptic : feedbackPrefs.trackpadHaptic
    }

    init(video: VideoPipeline, model: AppModel) {
        self.video = video
        self.model = model
        super.init(frame: .zero)
        backgroundColor = .black
        isMultipleTouchEnabled = true

        cursorLayer.magnificationFilter = .linear
        cursorLayer.isHidden = true
        cursorLayer.shadowColor = UIColor.black.cgColor
        cursorLayer.shadowOpacity = 0.25
        cursorLayer.shadowRadius = 1
        cursorLayer.shadowOffset = .zero
        layer.addSublayer(cursorLayer)

        fallbackCursorOutline.fillColor = nil
        fallbackCursorOutline.strokeColor = UIColor(red: 0x0D / 255, green: 0x0D / 255, blue: 0x12 / 255, alpha: 0xCC / 255).cgColor
        fallbackCursorOutline.lineWidth = 2.6
        fallbackCursorOutline.lineJoin = .round
        fallbackCursorFill.fillColor = UIColor.white.cgColor
        fallbackCursorFill.strokeColor = nil
        fallbackCursorLayer.addSublayer(fallbackCursorOutline)
        fallbackCursorLayer.addSublayer(fallbackCursorFill)
        fallbackCursorLayer.isHidden = true
        layer.addSublayer(fallbackCursorLayer)
        layer.addSublayer(pencilIndicator.layer)

        hostCursorObservation = model.hostCursor.$position.sink { [weak self] position in
            guard let self else { return }
            self.hostCursorPosition = position
            if let position { self.cursorNorm = position }
            self.updateCursor()
        }

        isAccessibilityElement = true
        accessibilityLabel = "远程桌面"
        accessibilityTraits.insert(.allowsDirectInteraction)
        accessibilityIgnoresInvertColors = true

        NotificationCenter.default.addObserver(
            self, selector: #selector(appWillLeave), name: UIApplication.didEnterBackgroundNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(appWillResignActive), name: UIApplication.willResignActiveNotification, object: nil
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(mouseDisconnected(_:)), name: .GCMouseDidDisconnect, object: nil
        )

        let hover = UIHoverGestureRecognizer(target: self, action: #selector(onHover(_:)))
        hover.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        addGestureRecognizer(hover)
        let pencilHover = UIHoverGestureRecognizer(target: self, action: #selector(onPencilHover(_:)))
        pencilHover.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        addGestureRecognizer(pencilHover)
        let scroll = UIPanGestureRecognizer(target: self, action: #selector(onScroll(_:)))
        scroll.allowedScrollTypesMask = .all
        scroll.maximumNumberOfTouches = 0
        addGestureRecognizer(scroll)

        let pencilInteraction = UIPencilInteraction()
        pencilInteraction.delegate = self
        addInteraction(pencilInteraction)

        let pointer = UIPointerInteraction(delegate: self)
        addInteraction(pointer)
        pointerInteraction = pointer
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func mouseDisconnected(_ notification: Notification) {
        if let mouse = notification.object as? GCMouse, mouse === manualMouse { cancelPausedMouseLock() }
    }

    @objc private func appWillLeave() {
        cancelInput()
    }

    @objc private func appWillResignActive() {
        if isActive && video.isHost(self) { model?.retireDirectIme() }
        cancelInput()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        frameLink?.invalidate()
        deadlineTimer?.invalidate()
        nativeMoveTick?.invalidate()
        pointerEdgeTimer?.invalidate()
        keyRepeatTimer?.invalidate()
        hoverTick?.invalidate()
    }

    // MARK: - Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        applyWindowFocusIfNeeded()
        relayout()
        syncInputSurface()
    }

    private var container: CGSize { bounds.size }

    private var hasTypingOverlay: Bool { topCoveredInset > 0 || keyboardFrame != nil }

    private var bottomCoveredInset: CGFloat {
        guard let keyboardFrame, let window else { return 0 }
        let localFrame = window.screen.coordinateSpace.convert(keyboardFrame, to: self)
        return bridge.bottomOcclusion(keyboard: localFrame, bounds: bounds)
    }

    private func relayout(clampPan: Bool = true) {
        if clampPan {
            pan = ViewMapping.clampPan(pan, scale: zoom, container: container, stream: streamSize)
        }
        let focus = touchMode == .trackpad ? cursorNorm : lastTapNorm
        let bottom = bottomCoveredInset
        let lift: CGFloat
        if !imeLiftSuppressed, bottom > 0, let focusScreen = ViewMapping.streamToScreen(focus, container: container, stream: streamSize, scale: zoom, pan: pan) {
            lift = bridge.imeLift(focus: focusScreen, height: container.height, top: topCoveredInset, bottom: bottom)
        } else {
            lift = 0
        }
        drawPan = CGPoint(x: pan.x, y: pan.y + lift)
        if let hoverFrame, hoverFrame != hoverVideoFrame { endPencilHover() }
        var shouldCheckFirstFrame = false
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if isActive, model?.layer == .fullscreen, video.isHost(self) {
            if video.displayLayer.superlayer !== layer {
                layer.insertSublayer(video.displayLayer, at: 0)
            }
            if let f = ViewMapping.videoFrame(container: container, stream: streamSize, scale: zoom, pan: drawPan) {
                video.displayLayer.frame = f
                shouldCheckFirstFrame = true
            }
            video.displayLayer.cornerRadius = 0
        }
        CATransaction.commit()
        if shouldCheckFirstFrame { video.checkFirstFrame() }
        updateCursor()
        let z = zoom > 1.02
        if controller?.zoomed != z { controller?.zoomed = z }
        let badgeScale = (zoom * 10).rounded() / 10
        if let badge = controller?.zoomBadge, badge.scale != badgeScale {
            badge.scale = badgeScale
        }
    }

    func resetZoom() {
        userAdjustedViewport = true
        imeLiftSuppressed = false
        zoom = 1
        pan = .zero
        relayout()
        syncInputSurface(force: true)
    }

    // MARK: - Rust input_surface lifecycle

    private func nextSurfaceMs() -> Int64 {
        let now = Int64(CACurrentMediaTime() * 1000)
        let clamped = max(now, lastSurfaceMs)
        lastSurfaceMs = clamped
        return clamped
    }

    private func syncInputSurface(force: Bool = false) {
        guard touchMode != .native, canSendInput, let token = model?.sessionGeneration, token != 0,
              streamSize.width > 0, streamSize.height > 0,
              let fitted = ViewMapping.fittedSize(container: container, stream: streamSize) else { return }
        let mode = touchMode == .direct ? "direct" : "trackpad"
        let currentLift = drawPan.y - pan.y
        let needsRebind = surfaceToken != token || surfaceMode != mode
        guard force || needsRebind ||
              surfaceSize != container || surfaceVideo != streamSize ||
              abs(surfaceImeLiftY - currentLift) > 0.5 else { return }
        let ok: Bool
        if needsRebind {
            let density = window?.screen.scale ?? UIScreen.main.scale
            ok = bridge.bindInputSurface(
                sessionToken: token,
                size: container,
                video: fitted,
                pan: pan,
                zoom: zoom,
                imeLiftY: currentLift,
                cursor: cursorNorm,
                precisionHover: cursorMetaKind == 1 || cursorMetaKind == 2,
                mode: mode,
                density: density,
                slop: touchSlop,
                pinchSlop: 24
            )
        } else {
            ok = bridge.updateInputSurfaceView(
                sessionToken: token,
                size: container,
                video: fitted,
                pan: pan,
                zoom: zoom,
                imeLiftY: currentLift,
                cursor: cursorNorm,
                precisionHover: cursorMetaKind == 1 || cursorMetaKind == 2
            )
        }
        if ok {
            surfaceToken = token
            surfaceMode = mode
            surfaceSize = container
            surfaceVideo = streamSize
            surfaceImeLiftY = currentLift
        }
    }

    private func unbindSurface() {
        stopSurfaceTimers()
        if surfaceToken != 0 {
            bridge.unbindInputSurface(sessionToken: surfaceToken)
            surfaceToken = 0
            surfaceMode = ""
        }
    }

    private func stopSurfaceTimers() {
        frameLink?.invalidate()
        frameLink = nil
        deadlineTimer?.invalidate()
        deadlineTimer = nil
    }

    private func tickSurface() {
        guard surfaceToken != 0, canSendInput else {
            stopSurfaceTimers()
            return
        }
        guard let fx = bridge.tickFrame(sessionToken: surfaceToken, nowMs: nextSurfaceMs()) else {
            unbindSurface()
            return
        }
        if touchMode == .trackpad, let cursor = bridge.surfaceCursor(sessionToken: surfaceToken), cursor != cursorNorm {
            cursorNorm = cursor
            updateCursor()
        }
        applyFrameEffects(fx)
    }

    private func applyFrameEffects(_ fx: RcFrameEffects) {
        let nextZoom = CGFloat(min(max(fx.viewport_scale, 1), 6))
        let nextPan = CGPoint(x: CGFloat(fx.viewport_pan_x), y: CGFloat(fx.viewport_pan_y))
        if abs(nextZoom - zoom) > 0.0005 || abs(nextPan.x - pan.x) > 0.25 || abs(nextPan.y - pan.y) > 0.25 {
            userAdjustedViewport = true
            let activeLift = (nextZoom > 1.02 && !imeLiftSuppressed) ? (drawPan.y - pan.y) : 0
            zoom = nextZoom
            if abs(activeLift) > 0.5 {
                imeLiftSuppressed = true
                let absorbed = ViewMapping.clampPan(
                    CGPoint(x: nextPan.x, y: nextPan.y + activeLift),
                    scale: nextZoom,
                    container: container,
                    stream: streamSize
                )
                pan = absorbed
                relayout(clampPan: false)
                syncInputSurface(force: true)
            } else {
                if nextZoom <= 1.02 { imeLiftSuppressed = false }
                pan = nextPan
                relayout(clampPan: false)
            }
        }
        switch fx.haptics_cue {
        case 1: playFeedbackHaptic(level: activeGestureHapticLevel, style: .light)
        case 2, 5: playFeedbackHaptic(level: activeGestureHapticLevel, style: .medium)
        case 3: playFeedbackHaptic(level: activeGestureHapticLevel, style: .heavy)
        default: break
        }
        if fx.wants_vsync != 0 {
            if frameLink == nil {
                let link = CADisplayLink(target: self, selector: #selector(surfaceFrameTick))
                link.add(to: .main, forMode: .common)
                frameLink = link
            }
        } else {
            frameLink?.invalidate()
            frameLink = nil
        }
        deadlineTimer?.invalidate()
        deadlineTimer = nil
        if fx.next_deadline_ms > 0 {
            let delay = max(0.001, Double(fx.next_deadline_ms - lastSurfaceMs) / 1000.0)
            deadlineTimer = Timer.scheduledTimer(
                timeInterval: delay,
                target: self,
                selector: #selector(surfaceDeadlineTick),
                userInfo: nil,
                repeats: false
            )
        }
    }

    @objc private func surfaceFrameTick() {
        tickSurface()
    }

    @objc private func surfaceDeadlineTick() {
        deadlineTimer = nil
        tickSurface()
    }

    func handleConfirmedTap(nx: CGFloat, ny: CGFloat) {
        lastTapNorm = CGPoint(x: nx, y: ny)
        imeLiftSuppressed = false
        if hasTypingOverlay { relayout() }
    }

    // MARK: - Window framing

    struct WindowFocusTarget: Equatable {
        var hwnd: UInt64
        var bounds: CGRect
        var monitor: Int
        var monitorSize: CGSize?
    }

    private struct FocusInputs: Equatable {
        var target: WindowFocusTarget?
        var currentMonitor: Int
        var container: CGSize
        var stream: CGSize
    }

    func setWindowFocus(_ target: WindowFocusTarget?, currentMonitor: Int) {
        if target?.hwnd != windowTarget?.hwnd || currentMonitor != focusMonitor {
            endPencilHover()
            userAdjustedViewport = false
        }
        if target?.hwnd != windowTarget?.hwnd {
            if let t = target, Self.hasBounds(t.bounds) {
                cursorNorm = CGPoint(x: ViewMapping.clamp01(t.bounds.midX), y: ViewMapping.clamp01(t.bounds.midY))
            } else {
                cursorNorm = CGPoint(x: 0.5, y: 0.5)
            }
            updateCursor()
        }
        windowTarget = target
        focusMonitor = currentMonitor
        applyWindowFocusIfNeeded()
    }

    private static func hasBounds(_ r: CGRect) -> Bool { r.width > 0.02 && r.height > 0.02 }

    private func applyWindowFocusIfNeeded() {
        guard container.width > 0, container.height > 0 else { return }
        let inputs = FocusInputs(
            target: windowTarget,
            currentMonitor: focusMonitor,
            container: container,
            stream: streamSize
        )
        guard inputs != lastFocusInputs else { return }
        lastFocusInputs = inputs
        guard !userAdjustedViewport else { return }
        guard let win = windowTarget, Self.hasBounds(win.bounds), win.monitor == focusMonitor else {
            if zoom != 1 || pan != .zero {
                zoom = 1
                pan = .zero
                relayout()
                syncInputSurface(force: true)
            }
            return
        }
        var frameSize = streamSize
        if let m = win.monitorSize, m.width > 0, m.height > 0 { frameSize = m }
        guard let focus = ViewMapping.windowAutoFocus(window: win.bounds, container: container, stream: frameSize) else { return }
        zoom = focus.scale
        pan = focus.pan
        cursorNorm = CGPoint(x: ViewMapping.clamp01(win.bounds.midX), y: ViewMapping.clamp01(win.bounds.midY))
        relayout()
        syncInputSurface(force: true)
    }

    func prepareWheel() {
        guard canSendInput else { return }
        flushPendingTap()
        if touchMode != .trackpad { bridge.mouseMove(lastTapNorm.x, lastTapNorm.y) }
    }

    private func toStream(_ p: CGPoint, clamp: Bool = true) -> CGPoint? {
        ViewMapping.screenToStream(p, container: container, stream: streamSize, scale: zoom, pan: drawPan, clamp: clamp)
    }

    private func toScreen(_ n: CGPoint) -> CGPoint? {
        ViewMapping.streamToScreen(n, container: container, stream: streamSize, scale: zoom, pan: drawPan)
    }

    private func updateCursor() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let position: CGPoint?
        if let hostCursorPosition {
            position = hostCursorPosition
        } else if touchMode == .trackpad && cursorVisible {
            position = cursorNorm
        } else {
            position = nil
        }
        let externalPointer = pointerHovering || pointerTouch != nil
        let hideSystemPointer = !externalPointer && touchMode == .trackpad && position != nil
        if hideSystemPointer != systemPointerHidden {
            systemPointerHidden = hideSystemPointer
            pointerInteraction?.invalidate()
        }
        guard !externalPointer, mouseLock == nil, hoverFrame == nil, let position, let pos = toScreen(position) else {
            cursorLayer.isHidden = true
            fallbackCursorLayer.isHidden = true
            return
        }
        var s = ViewMapping.hostToScreenScale(container: container, stream: streamSize, monitor: monitorSize, zoom: zoom)
        guard let g = cursorGlyph else {
            cursorLayer.isHidden = true
            showFallbackCursor(at: pos, hostScale: s)
            return
        }
        fallbackCursorLayer.isHidden = true
        let longest = CGFloat(max(g.displayWidth, g.displayHeight)) * s
        if longest < 16 { s *= 16 / max(longest, 0.01) }
        let drawW = CGFloat(g.displayWidth) * s
        let drawH = CGFloat(g.displayHeight) * s
        let hotScaleX = drawW / CGFloat(max(g.width, 1))
        let hotScaleY = drawH / CGFloat(max(g.height, 1))
        cursorLayer.contents = g.image
        cursorLayer.frame = CGRect(
            x: pos.x - CGFloat(g.hotX) * hotScaleX,
            y: pos.y - CGFloat(g.hotY) * hotScaleY,
            width: drawW,
            height: drawH
        )
        cursorLayer.isHidden = false
    }

    private func showFallbackCursor(at pos: CGPoint, hostScale: CGFloat) {
        let side = max(17 * hostScale, 16 * 0.6) / 1.12
        if abs(side - fallbackCursorSide) > 0.01 {
            fallbackCursorSide = side
            let path = Self.arrowPath(side: side)
            fallbackCursorOutline.path = path
            fallbackCursorFill.path = path
        }
        fallbackCursorLayer.frame = CGRect(origin: pos, size: .zero)
        fallbackCursorLayer.isHidden = false
    }

    private static func arrowPath(side s: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: .zero)
        p.addLine(to: CGPoint(x: 0, y: s))
        p.addLine(to: CGPoint(x: s * 0.28, y: s * 0.74))
        p.addLine(to: CGPoint(x: s * 0.50, y: s * 1.12))
        p.addLine(to: CGPoint(x: s * 0.66, y: s * 1.04))
        p.addLine(to: CGPoint(x: s * 0.44, y: s * 0.66))
        p.addLine(to: CGPoint(x: s * 0.76, y: s * 0.62))
        p.closeSubpath()
        return p
    }

    // MARK: - Shared helpers

    private static func nowMs() -> Double { CACurrentMediaTime() * 1000 }

    private func mouseMoveThrottled(_ n: CGPoint, force: Bool = false) {
        let now = Self.nowMs()
        if !force, let last = lastSentMouseNorm,
           abs(last.x - n.x) < 0.00001, abs(last.y - n.y) < 0.00001 {
            return
        }
        if force || now - lastMouseSentMs >= 7 {
            bridge.mouseMove(n.x, n.y)
            lastMouseSentMs = now
            lastSentMouseNorm = n
        }
    }

    private func edgeAutoPan(_ pos: CGPoint, margin: CGFloat = 48, maxStep: CGFloat = 14) -> Bool {
        guard zoom > 1.02, container.width > 0, container.height > 0 else { return false }
        func step(_ v: CGFloat, _ size: CGFloat) -> CGFloat {
            if v < margin { return maxStep * (1 - max(v, 0) / margin) }
            if v > size - margin { return -maxStep * (1 - max(size - v, 0) / margin) }
            return 0
        }
        let d = CGPoint(x: step(pos.x, container.width), y: step(pos.y, container.height))
        guard d != .zero,
              let base = ViewMapping.fittedSize(container: container, stream: streamSize) else { return false }
        let maxX = max(0, (base.width * zoom - container.width) * 0.5)
        let maxY = max(0, (base.height * zoom - container.height) * 0.5)
        let next = CGPoint(
            x: min(max(pan.x + d.x, min(-maxX, pan.x)), max(maxX, pan.x)),
            y: min(max(pan.y + d.y, min(-maxY, pan.y)), max(maxY, pan.y))
        )
        guard next != pan else { return false }
        userAdjustedViewport = true
        pan = next
        relayout()
        return true
    }

    // MARK: - Pan wheel (bottom left, while zoomed)

    func panByWheel(nx: CGFloat, ny: CGFloat, dt: CGFloat) {
        guard canSendInput, zoom > 1.02, container.width > 0, container.height > 0 else { return }
        userAdjustedViewport = true
        let maxSpeed = max(container.width, container.height) * 0.92
        let dx = -nx * maxSpeed * dt
        let dy = -ny * maxSpeed * dt
        guard dx != 0 || dy != 0 else { return }
        let prev = pan
        let activeLift = (zoom > 1.02 && !imeLiftSuppressed) ? (drawPan.y - pan.y) : 0
        let baseY: CGFloat
        if abs(activeLift) > 0.5 {
            imeLiftSuppressed = true
            baseY = prev.y + activeLift
        } else {
            baseY = prev.y
        }
        pan = ViewMapping.clampPan(CGPoint(x: prev.x + dx, y: baseY + dy), scale: zoom, container: container, stream: streamSize)
        let moved = CGPoint(x: pan.x - prev.x, y: pan.y - baseY)
        if touchMode == .trackpad, let fitted = ViewMapping.fittedSize(container: container, stream: streamSize) {
            let effW = max(fitted.width * zoom, 1)
            let effH = max(fitted.height * zoom, 1)
            cursorNorm = CGPoint(
                x: ViewMapping.clamp01(cursorNorm.x - moved.x / effW),
                y: ViewMapping.clamp01(cursorNorm.y - moved.y / effH)
            )
            let now = Self.nowMs()
            if now - lastPanMouseMs >= 16 {
                bridge.mouseMove(cursorNorm.x, cursorNorm.y)
                lastPanMouseMs = now
            }
        }
        relayout()
    }

    func panWheelEnded() {
        guard canSendInput else { return }
        if touchMode == .trackpad { bridge.mouseMove(cursorNorm.x, cursorNorm.y) }
        syncInputSurface(force: true)
    }

    // MARK: - Native multi-touch (`touchMode == .native`)

    @objc private func flushNativeMove() {
        nativeMoveTick?.invalidate()
        nativeMoveTick = nil
        guard let move = pendingNativeMove else { return }
        pendingNativeMove = nil
        guard canSendInput, video.isHost(self), model?.matchesSessionToken(nativeToken) == true,
              model?.sessionSheetPresented == false else { cancelNativeFingers(); return }
        bridge.touchFrame(move, sessionToken: nativeToken)
    }

    private func cancelNativeFingers() {
        nativeMoveTick?.invalidate()
        nativeMoveTick = nil
        pendingNativeMove = nil
        nativeTapDown = nil
        nativeHold?.cancel()
        nativeHold = nil
        if !nativeSlots.isEmpty {
            nativeSlots.removeAll()
            if nativeToken != 0 {
                bridge.touchFrame([], sessionToken: nativeToken)
            }
        }
        nativeToken = 0
    }

    private func nativeSample(_ touches: Set<UITouch>, phase: UInt8, event: UIEvent?) {
        guard touchMode == .native, penTouch == nil else { return }
        guard let model, model.touchCapable, model.touchMode == .native, !model.sessionSheetPresented,
              video.isHost(self), nativeToken == 0 || nativeToken == model.sessionGeneration,
              container.width > 0, container.height > 0
        else { cancelNativeFingers(); return }

        let fingers = touches.filter { $0.type == .direct }
        guard !fingers.isEmpty else { return }
        if phase == 1 { nativeTapDown = nil }
        if let tap = nativeTapDown, let finger = fingers.first(where: { ObjectIdentifier($0) == tap.id }) {
            let p = finger.location(in: self)
            if phase == 4 || hypot(p.x - tap.origin.x, p.y - tap.origin.y) > touchSlop {
                nativeTapDown = nil
            }
        }
        if phase != 2 { flushNativeMove() }

        var frame: [(slot: UInt8, phase: UInt8, point: CGPoint)] = []
        var changedIds = Set<ObjectIdentifier>()

        for finger in fingers {
            let id = ObjectIdentifier(finger)
            guard let norm = toStream(finger.location(in: self), clamp: phase != 1) else { continue }
            let wire = CGPoint(x: ViewMapping.clamp01(norm.x), y: ViewMapping.clamp01(norm.y))
            switch phase {
            case 1:
                if let existing = nativeSlots[id] {
                    nativeSlots[id] = (existing.slot, wire)
                    frame.append((existing.slot, 2, wire))
                } else if let slot = (UInt8(0)..<10).first(where: { s in !nativeSlots.values.contains(where: { $0.slot == s }) }) {
                    nativeSlots[id] = (slot, wire)
                    frame.append((slot, 1, wire))
                }
                changedIds.insert(id)
            case 2:
                if let existing = nativeSlots[id] {
                    nativeSlots[id] = (existing.slot, wire)
                    frame.append((existing.slot, 2, wire))
                    changedIds.insert(id)
                }
            case 3, 4:
                if let existing = nativeSlots.removeValue(forKey: id) {
                    frame.append((existing.slot, phase, wire))
                    changedIds.insert(id)
                }
            default:
                break
            }
        }
        guard !changedIds.isEmpty else { return }

        for (id, entry) in nativeSlots where !changedIds.contains(id) {
            frame.append((entry.slot, 2, entry.point))
        }
        frame.sort { $0.slot < $1.slot }

        if nativeSlots.count != 1 {
            nativeHold?.cancel()
            nativeHold = nil
        }
        if phase == 1 {
            nativeToken = model.sessionGeneration
            model.retireDirectIme()
            if nativeSlots.count == 1, let finger = fingers.first,
               event?.touches(for: self)?.filter({ $0.type == .direct && $0.phase != .ended && $0.phase != .cancelled }).count == 1 {
                nativeTapDown = (ObjectIdentifier(finger), finger.location(in: self),
                                 Int64(finger.timestamp * 1000), canProbeIme)
                let token = nativeToken
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.nativeSlots.count == 1, self.nativeToken == token,
                          self.model?.matchesSessionToken(token) == true, self.canSendInput else { return }
                    playFeedbackHaptic(level: self.feedbackPrefs.directHaptic, style: .medium)
                }
                nativeHold = work
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(580), execute: work)
            }
        }
        if phase == 2 {
            pendingNativeMove = frame
            if nativeMoveTick == nil {
                let link = CADisplayLink(target: self, selector: #selector(flushNativeMove))
                link.add(to: .main, forMode: .common)
                nativeMoveTick = link
            }
        } else {
            bridge.touchFrame(frame, sessionToken: nativeToken)
        }
        if nativeSlots.isEmpty {
            if phase == 3, let tap = nativeTapDown,
               let finger = fingers.first(where: { ObjectIdentifier($0) == tap.id }) {
                let p = finger.location(in: self)
                let elapsed = Int64(finger.timestamp * 1000) - tap.ms
                if elapsed <= 350, hypot(p.x - tap.origin.x, p.y - tap.origin.y) <= touchSlop,
                   let norm = toStream(p) {
                    lastTapNorm = norm
                    if tap.probeIme && !model.directIme && canProbeIme {
                        model.sendImeProbe(nx: norm.x, ny: norm.y)
                    }
                }
            }
            nativeTapDown = nil
            nativeToken = 0
            releaseModifiersHandler()
            if hasTypingOverlay { relayout() }
        }
    }

    // MARK: - UIKit touches

    private func slotForTouch(_ t: UITouch) -> UInt8? {
        let key = ObjectIdentifier(t)
        if let existing = touchSlots[key] { return existing }
        guard let next = (UInt8(0)..<16).first(where: { !touchSlots.values.contains($0) }) else { return nil }
        touchSlots[key] = next
        return next
    }

    private func normalizedViewPoint(_ t: UITouch) -> (CGFloat, CGFloat) {
        let p = t.location(in: self)
        let w = max(container.width, 1)
        let h = max(container.height, 1)
        return (ViewMapping.clamp01(p.x / w), ViewMapping.clamp01(p.y / h))
    }

    private func sendSurfaceFrame(changed: Set<UITouch>, changedPhase: UInt8) {
        syncInputSurface()
        guard surfaceToken != 0 else { return }
        var contacts: [(id: UInt8, phase: UInt8, nx: CGFloat, ny: CGFloat)] = []
        contacts.reserveCapacity(active.count + changed.count)
        var included = Set<ObjectIdentifier>()

        for t in changed {
            let key = ObjectIdentifier(t)
            guard let slot = slotForTouch(t) else { continue }
            let (nx, ny) = normalizedViewPoint(t)
            contacts.append((slot, changedPhase, nx, ny))
            included.insert(key)
        }
        for t in active {
            let key = ObjectIdentifier(t)
            guard !included.contains(key), let slot = touchSlots[key] else { continue }
            let (nx, ny) = normalizedViewPoint(t)
            contacts.append((slot, 2, nx, ny))
        }
        guard !contacts.isEmpty else { return }
        bridge.feedLocalTouch(sessionToken: surfaceToken, contacts: contacts, nowMs: nextSurfaceMs())
        tickSurface()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        endPencilHover()
        guard canSendInput else { return }
        onScreenInteraction()
        userAdjustedViewport = true
        if pendingWin != nil { pendingWinUsed = true }

        for t in touches where t.type == .pencil {
            penBegan(t)
        }
        var fingerBegan = Set<UITouch>()
        for t in touches where t.type != .pencil {
            if t.type == .indirectPointer {
                pointerBegan(t, event: event)
            } else if penTouch == nil && touchMode != .native {
                if !active.contains(where: { $0 === t }) {
                    active.append(t)
                }
                fingerBegan.insert(t)
            }
        }
        nativeSample(touches, phase: 1, event: event)
        if !fingerBegan.isEmpty {
            model?.retireDirectIme()
            sendSurfaceFrame(changed: fingerBegan, changedPhase: 1)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard canSendInput else { return }
        onScreenInteraction()
        var fingerMoved = Set<UITouch>()
        for t in touches {
            if t === penTouch {
                let samples = event?.coalescedTouches(for: t) ?? []
                if samples.isEmpty {
                    penMoved(t)
                } else {
                    for sample in samples { penMoved(sample) }
                }
            } else if isPointerTouch(t) {
                pointerMoved(t, event: event)
            } else if active.contains(where: { $0 === t }) {
                fingerMoved.insert(t)
            }
        }
        nativeSample(touches, phase: 2, event: event)
        if !fingerMoved.isEmpty {
            sendSurfaceFrame(changed: fingerMoved, changedPhase: 2)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        lifted(touches, event: event, cancelled: false)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        lifted(touches, event: event, cancelled: true)
    }

    private func lifted(_ touches: Set<UITouch>, event: UIEvent?, cancelled: Bool) {
        guard canSendInput else {
            cancelInput()
            return
        }
        onScreenInteraction()
        var fingerLifted = Set<UITouch>()
        for t in touches {
            if t === penTouch {
                penEnded(t, cancelled: cancelled)
            } else if isPointerTouch(t) {
                if cancelled { releasePointer() } else { pointerLifted(t, event: event) }
            } else if let i = active.firstIndex(where: { $0 === t }) {
                fingerLifted.insert(t)
                active.remove(at: i)
            }
        }
        nativeSample(touches, phase: cancelled ? 4 : 3, event: event)
        guard !fingerLifted.isEmpty else { return }
        sendSurfaceFrame(changed: fingerLifted, changedPhase: cancelled ? 4 : 3)
        for t in fingerLifted {
            touchSlots.removeValue(forKey: ObjectIdentifier(t))
        }
        if active.isEmpty && !cancelled {
            releaseModifiersHandler()
            if hasTypingOverlay { relayout() }
        }
    }

    func flushPendingTap() {
        tickSurface()
    }

    func cancelInput() {
        cancelPausedMouseLock()
        mouseLock?.stop(userInitiated: false)
        endPencilHover()
        cancelGesture()
        unbindSurface()
        finishPenStroke(at: lastPenNorm, tilt: (0, 0), cancelled: true)
        releasePointer()
        releaseHardwareKeys()
    }

    private func cancelGesture() {
        cancelNativeFingers()
        if !active.isEmpty, surfaceToken != 0 {
            bridge.feedLocalTouch(sessionToken: surfaceToken, contacts: [(0, 4, 0, 0)], nowMs: nextSurfaceMs())
            tickSurface()
        }
        active.removeAll()
        touchSlots.removeAll()
        stopSurfaceTimers()
    }

    // MARK: - Apple Pencil (pen input with pressure, tilt, and double-tap eraser toggle)

    private var hoverVideoFrame: CGRect? {
        ViewMapping.videoFrame(container: container, stream: streamSize, scale: zoom, pan: drawPan)
    }

    private var canHover: Bool {
        guard canSendInput, isActive, window != nil, video.isHost(self), penTouch == nil,
              active.isEmpty, pointerTouch == nil, pointerButtons.isEmpty else { return false }
        if #available(iOS 17.5, *) { return UIPencilInteraction.prefersHoverToolPreview }
        return true
    }

    @objc private func onPencilHover(_ gesture: UIHoverGestureRecognizer) {
        let point = gesture.location(in: self)
        guard gesture.state == .began || gesture.state == .changed,
              canHover, bounds.contains(point), let frame = hoverVideoFrame else {
            endPencilHover()
            return
        }
        var altitude: CGFloat = .pi / 2, azimuth: CGFloat = 0
        if #available(iOS 16.4, *) {
            altitude = gesture.altitudeAngle
            azimuth = gesture.azimuthAngle(in: self)
        }
        let distance: CGFloat
        if #available(iOS 16.1, *) {
            distance = gesture.zOffset
        } else {
            distance = 0
        }
        guard let sample = PencilHoverSample(point: point, frame: frame, altitude: altitude, azimuth: azimuth, distance: distance) else {
            endPencilHover()
            return
        }
        presentPencilHover(sample)
    }

    private func presentPencilHover(_ sample: PencilHoverSample) {
        let entering = hoverStream.latest == nil
        pencilIndicator.show(sample, erasing: pencilEraserMode)
        if let packet = hoverStream.offer(sample, erasing: pencilEraserMode, now: CACurrentMediaTime()) {
            sendPencilHover(packet)
        }
        if entering { updateCursor() }
        if hoverStream.pending == nil {
            stopHoverTick()
        } else if hoverTick == nil {
            let tick = CADisplayLink(target: self, selector: #selector(flushPencilHover))
            tick.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            hoverTick = tick
            tick.add(to: .main, forMode: .common)
        }
    }

    @objc private func flushPencilHover() {
        guard canHover, let hoverFrame, hoverFrame == hoverVideoFrame else {
            endPencilHover()
            return
        }
        guard let packet = hoverStream.flush(now: CACurrentMediaTime()) else {
            if hoverStream.pending == nil { stopHoverTick() }
            return
        }
        sendPencilHover(packet)
    }

    private func stopHoverTick() {
        hoverTick?.invalidate()
        hoverTick = nil
    }

    private func sendPencilHover(_ packet: PencilHoverStream.Packet) {
        bridge.pen(phase: 0, packet.position.x, packet.position.y, pressure: 0,
                   tiltX: packet.tiltX, tiltY: packet.tiltY, flags: packet.erasing ? 2 : 0)
    }

    private func endPencilHover() {
        stopHoverTick()
        guard hoverStream.latest != nil else { return }
        hoverStream.reset()
        pencilIndicator.hide()
        updateCursor()
    }

    private func penPressure(_ t: UITouch) -> CGFloat {
        t.maximumPossibleForce > 0 ? t.force / t.maximumPossibleForce : 0.5
    }

    private func penTilt(_ t: UITouch) -> (x: Int, y: Int) {
        PencilTilt.tiltDegrees(altitudeAngle: t.altitudeAngle, azimuthUnitVector: t.azimuthUnitVector(in: self))
    }

    private func penBegan(_ t: UITouch) {
        guard penTouch == nil, let n = toStream(t.location(in: self)) else { return }
        flushPendingTap()
        if !active.isEmpty || !nativeSlots.isEmpty { cancelGesture() }
        model?.retireDirectIme()
        penTouch = t
        lastPenNorm = n
        pencilStrokeFlags = pencilEraserMode ? 2 : 0
        let tilt = penTilt(t)
        bridge.pen(phase: 1, n.x, n.y, pressure: penPressure(t), tiltX: tilt.x, tiltY: tilt.y, flags: pencilStrokeFlags)
    }

    private func penMoved(_ t: UITouch) {
        guard let n = toStream(t.location(in: self)) else { return }
        lastPenNorm = n
        let tilt = penTilt(t)
        bridge.pen(phase: 2, n.x, n.y, pressure: penPressure(t), tiltX: tilt.x, tiltY: tilt.y, flags: pencilStrokeFlags)
    }

    private func penEnded(_ t: UITouch, cancelled: Bool) {
        finishPenStroke(at: toStream(t.location(in: self)) ?? lastPenNorm, tilt: penTilt(t), cancelled: cancelled)
    }

    private func finishPenStroke(at n: CGPoint, tilt: (x: Int, y: Int), cancelled: Bool) {
        guard penTouch != nil else { return }
        bridge.pen(phase: cancelled ? 4 : 3, n.x, n.y, pressure: 0, tiltX: tilt.x, tiltY: tilt.y, flags: pencilStrokeFlags)
        penTouch = nil
    }

    // MARK: - iPad trackpad / mouse (absolute pointer, real buttons, wheel)

    private func isPointerTouch(_ t: UITouch) -> Bool {
        t === pointerTouch || extraPointerTouches.contains(where: { $0 === t })
    }

    private static func hostButtons(_ mask: UIEvent.ButtonMask) -> Set<Int> {
        var buttons = Set<Int>()
        for n in 1...5 where mask.contains(.button(n)) {
            buttons.insert(n - 1)
        }
        return buttons
    }

    private func setPointerButtons(_ target: Set<Int>) {
        for b in pointerButtons.subtracting(target).sorted() {
            bridge.mouseButton(b, down: false)
        }
        for b in target.subtracting(pointerButtons).sorted() {
            bridge.mouseButton(b, down: true)
        }
        pointerButtons = target
    }

    private func pointerAt(_ p: CGPoint) {
        pointerPos = p
        guard let n = toStream(p) else { return }
        cursorNorm = n
        mouseMoveThrottled(n)
        updateCursor()
        updatePointerEdgePan()
    }

    private func pointerBegan(_ t: UITouch, event: UIEvent?) {
        let buttons = Self.hostButtons(event?.buttonMask ?? [])
        guard pointerTouch == nil else {
            extraPointerTouches.append(t)
            if !buttons.isEmpty { setPointerButtons(pointerButtons.union(buttons)) }
            return
        }
        flushPendingTap()
        pointerTouch = t
        let p = t.location(in: self)
        pointerPos = p
        if let n = toStream(p) {
            cursorNorm = n
            bridge.mouseMove(n.x, n.y)
            lastMouseSentMs = Self.nowMs()
            if touchMode == .direct { lastTapNorm = n }
        }
        setPointerButtons(buttons.isEmpty ? [0] : buttons)
        updateCursor()
    }

    private func pointerMoved(_ t: UITouch, event: UIEvent?) {
        pointerAt(t.location(in: self))
        let buttons = Self.hostButtons(event?.buttonMask ?? [])
        if !buttons.isEmpty && buttons != pointerButtons { setPointerButtons(buttons) }
    }

    private func pointerLifted(_ t: UITouch, event: UIEvent?) {
        if let i = extraPointerTouches.firstIndex(where: { $0 === t }) {
            extraPointerTouches.remove(at: i)
        } else if t === pointerTouch && !extraPointerTouches.isEmpty {
            pointerTouch = extraPointerTouches.removeFirst()
        } else {
            pointerEnded()
            return
        }
        let buttons = Self.hostButtons(event?.buttonMask ?? [])
        if !buttons.isEmpty && buttons != pointerButtons { setPointerButtons(buttons) }
    }

    private func pointerEnded() {
        mouseMoveThrottled(cursorNorm, force: true)
        setPointerButtons([])
        pointerTouch = nil
        extraPointerTouches.removeAll()
        releaseModifiersHandler()
        if hasTypingOverlay { relayout() } else { updateCursor() }
    }

    private func releasePointer() {
        setPointerButtons([])
        pointerTouch = nil
        pointerHovering = false
        extraPointerTouches.removeAll()
        stopPointerEdgeTimer()
        updateCursor()
    }

    private func updatePointerEdgePan() {
        let m = autoPanMargin
        let nearEdge = pointerPos.x < m || pointerPos.y < m ||
            pointerPos.x > container.width - m || pointerPos.y > container.height - m
        if zoom > 1.02 && nearEdge {
            if pointerEdgeTimer == nil {
                pointerEdgeTimer = Timer.scheduledTimer(
                    timeInterval: 0.016, target: self, selector: #selector(pointerEdgeTick), userInfo: nil, repeats: true
                )
            }
        } else {
            stopPointerEdgeTimer()
        }
    }

    private func stopPointerEdgeTimer() {
        pointerEdgeTimer?.invalidate()
        pointerEdgeTimer = nil
    }

    @objc private func pointerEdgeTick() {
        guard canSendInput, edgeAutoPan(pointerPos, margin: autoPanMargin) else {
            stopPointerEdgeTimer()
            return
        }
        guard let n = toStream(pointerPos) else { return }
        cursorNorm = n
        mouseMoveThrottled(n)
        updateCursor()
    }

    @objc private func onHover(_ g: UIHoverGestureRecognizer) {
        switch g.state {
        case .began, .changed:
            guard canSendInput else { return }
            endPencilHover()
            pointerHovering = true
            onScreenInteraction()
            pointerAt(g.location(in: self))
        default:
            pointerHovering = false
            stopPointerEdgeTimer()
            updateCursor()
        }
    }

    @objc private func onScroll(_ g: UIPanGestureRecognizer) {
        guard canSendInput else { return }
        switch g.state {
        case .began:
            onScreenInteraction()
            flushPendingTap()
            if pendingWin != nil { pendingWinUsed = true }
            scrollRemainder = .zero
            pointerPos = g.location(in: self)
            if let n = toStream(pointerPos) {
                cursorNorm = n
                bridge.mouseMove(n.x, n.y)
                lastMouseSentMs = Self.nowMs()
                updateCursor()
            }
        case .changed:
            onScreenInteraction()
            let t = g.translation(in: self)
            g.setTranslation(.zero, in: self)
            scrollRemainder.x += t.x * 3
            scrollRemainder.y += t.y * 3
            let vy = Int(scrollRemainder.y)
            if vy != 0 {
                bridge.wheel(vy, horizontal: false)
                scrollRemainder.y -= CGFloat(vy)
            }
            let vx = Int(scrollRemainder.x)
            if vx != 0 {
                bridge.wheel(-vx, horizontal: true)
                scrollRemainder.x -= CGFloat(vx)
            }
        default:
            break
        }
    }

    // MARK: - Hardware keyboard

    override var canBecomeFirstResponder: Bool { true }

    override var editingInteractionConfiguration: UIEditingInteractionConfiguration { .none }

    private static let modifierScans: Set<Int> = [0x1D, 0xE01D, 0x2A, 0x36, 0x38, 0xE038, 0xE05B, 0xE05C]
    private static let winScans: Set<Int> = [0xE05B, 0xE05C]
    private static let toggleScans: Set<Int> = [0x3A, 0x45, 0x46]
    private static let keyRepeatDelay: TimeInterval = 0.5
    private static let keyRepeatInterval: TimeInterval = 0.033

    private static func scan(_ p: UIPress) -> Int {
        guard let k = p.key else { return 0 }
        return Scan.forHIDUsage(k.keyCode.rawValue)
    }

    private func remoteScan(_ p: UIPress) -> Int {
        let s = Self.scan(p)
        return model?.hostMac == true ? MacKeys.hardwareScan(s) : s
    }

    private var holdsBackWin: Bool { model?.hostMac != true }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            if isActive && model?.layer == .fullscreen {
                video.claimHost(self)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.window != nil, self.isActive, self.model?.layer == .fullscreen else { return }
                    _ = self.becomeFirstResponder()
                    self.scheduleMouseLockSync()
                    self.syncInputSurface()
                }
            }
            setNeedsLayout()
        } else {
            cancelInput()
            unbindSurface()
        }
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { releaseHardwareKeys() }
        return resigned
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard canSendInput else {
            super.pressesBegan(presses, with: event)
            return
        }
        var unhandled = Set<UIPress>()
        var scans: [Int] = []
        for press in presses {
            let scan = remoteScan(press)
            if scan == 0 {
                unhandled.insert(press)
            } else {
                scans.append(scan)
            }
        }
        if !scans.isEmpty {
            flushPendingTap()
            for scan in scans where Self.winScans.contains(scan) { hardwareKeyDown(scan) }
            for scan in scans where Self.modifierScans.contains(scan) && !Self.winScans.contains(scan) {
                hardwareKeyDown(scan)
            }
            for scan in scans where !Self.modifierScans.contains(scan) { hardwareKeyDown(scan) }
        }
        if !unhandled.isEmpty { super.pressesBegan(unhandled, with: event) }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        keysUp(presses, event: event, cancelled: false)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        keysUp(presses, event: event, cancelled: true)
    }

    private func keysUp(_ presses: Set<UIPress>, event: UIPressesEvent?, cancelled: Bool) {
        guard canSendInput else {
            releaseHardwareKeys()
            if cancelled { super.pressesCancelled(presses, with: event) } else { super.pressesEnded(presses, with: event) }
            return
        }
        var unhandled = Set<UIPress>()
        var scans: [Int] = []
        for press in presses {
            let scan = remoteScan(press)
            if scan == 0 {
                unhandled.insert(press)
            } else {
                scans.append(scan)
            }
        }
        var keyUp = false
        if !scans.isEmpty {
            flushPendingTap()
            for scan in scans where !Self.modifierScans.contains(scan) {
                if hardwareKeyUp(scan, cancelled: cancelled) { keyUp = true }
            }
            for scan in scans where Self.modifierScans.contains(scan) { _ = hardwareKeyUp(scan, cancelled: cancelled) }
        }
        if keyUp && !cancelled { releaseModifiersHandler() }
        if unhandled.isEmpty { return }
        if cancelled { super.pressesCancelled(unhandled, with: event) } else { super.pressesEnded(unhandled, with: event) }
    }

    private func hardwareKeyDown(_ s: Int) {
        if s == Scan.esc, let mouseLock {
            guard !heldKeys.contains(s) else { return }
            mouseLock.beginEscapeHold()
        }
        if holdsBackWin && Self.winScans.contains(s) {
            if pendingWin == nil && !heldKeys.contains(s) {
                pendingWin = s
                pendingWinUsed = false
            }
            return
        }
        if Self.modifierScans.contains(s) {
            if pendingWin != nil { pendingWinUsed = true }
        } else {
            sendPendingWin()
        }
        if Self.modifierScans.contains(s) { modifiers?.setHardwareModifier(s, down: true) } else { bridge.key(s, down: true) }
        heldKeys.insert(s)
        if !Self.modifierScans.contains(s) && !Self.toggleScans.contains(s) && !(s == Scan.esc && mouseLock != nil) {
            startKeyRepeat(s)
        }
    }

    private func hardwareKeyUp(_ s: Int, cancelled: Bool) -> Bool {
        if s == Scan.esc { mouseLock?.endEscapeHold() }
        if s == repeatingScan { stopKeyRepeat() }
        if s == pendingWin {
            pendingWin = nil
            if !cancelled && !pendingWinUsed && !latchedModifier(s) {
                bridge.key(s, down: true)
                bridge.key(s, down: false)
            }
            return false
        }
        guard heldKeys.remove(s) != nil else { return false }
        if Self.modifierScans.contains(s) { modifiers?.setHardwareModifier(s, down: false) } else { bridge.key(s, down: false) }
        return !Self.modifierScans.contains(s)
    }

    private func sendPendingWin() {
        guard let w = pendingWin else { return }
        pendingWin = nil
        modifiers?.setHardwareModifier(w, down: true)
        heldKeys.insert(w)
    }

    private func releaseHardwareKeys() {
        mouseLock?.endEscapeHold()
        stopKeyRepeat()
        pendingWin = nil
        pendingWinUsed = false
        guard !heldKeys.isEmpty else { return }
        let held = heldKeys
        heldKeys.removeAll()
        let keys = held.filter { !Self.modifierScans.contains($0) }.sorted()
        let mods = held.filter { Self.modifierScans.contains($0) }.sorted()
        for s in keys {
            bridge.key(s, down: false)
        }
        modifiers?.releaseHardwareModifiers(Set(mods))
    }

    private func startKeyRepeat(_ s: Int) {
        stopKeyRepeat()
        repeatingScan = s
        keyRepeatTimer = Timer.scheduledTimer(
            timeInterval: Self.keyRepeatDelay, target: self, selector: #selector(keyRepeatBegin), userInfo: nil, repeats: false
        )
    }

    private func stopKeyRepeat() {
        keyRepeatTimer?.invalidate()
        keyRepeatTimer = nil
        repeatingScan = 0
    }

    @objc private func keyRepeatBegin() {
        keyRepeatTimer = Timer.scheduledTimer(
            timeInterval: Self.keyRepeatInterval, target: self, selector: #selector(keyRepeatTick), userInfo: nil, repeats: true
        )
        keyRepeatTick()
    }

    @objc private func keyRepeatTick() {
        guard canSendInput, repeatingScan != 0, heldKeys.contains(repeatingScan) else {
            stopKeyRepeat()
            return
        }
        bridge.key(repeatingScan, down: true)
    }
}

extension RemoteScreenView: UIPencilInteractionDelegate {
    func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        let action = UIPencilInteraction.preferredTapAction
        guard action == .switchEraser || action == .switchPrevious else { return }
        togglePencilEraser()
    }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        let action = UIPencilInteraction.preferredTapAction
        guard action == .switchEraser || action == .switchPrevious else { return }
        togglePencilEraser()
    }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        let action = UIPencilInteraction.preferredSqueezeAction
        guard squeeze.phase == .ended, action == .switchEraser || action == .switchPrevious else { return }
        togglePencilEraser()
    }

    private func togglePencilEraser() {
        guard isActive, canSendInput else { return }
        pencilEraserMode.toggle()
        if let sample = hoverStream.latest {
            if canHover, sample.frame == hoverVideoFrame { presentPencilHover(sample) } else { endPencilHover() }
        }
        playFeedbackHaptic(level: feedbackPrefs.uiHaptic, style: .selection)
        onScreenInteraction()
        onToast(pencilEraserMode ? "Apple Pencil：橡皮擦" : "Apple Pencil：画笔")
    }
}

extension RemoteScreenView: UIPointerInteractionDelegate {
    func pointerInteraction(_ interaction: UIPointerInteraction, styleFor region: UIPointerRegion) -> UIPointerStyle? {
        systemPointerHidden ? UIPointerStyle.hidden() : nil
    }
}

/// SwiftUI host for [RemoteScreenView].
struct RemoteScreen: UIViewRepresentable {
    @ObservedObject var model: AppModel
    let controller: ScreenController
    let modifiers: KeyModifiers
    let active: Bool
    let topCoveredInset: CGFloat
    let keyboardFrame: CGRect?
    let onToggleKeyboard: () -> Void
    let onReleaseModifiers: () -> Void
    let onScreenInteraction: () -> Void
    let latchedModifier: (Int) -> Bool

    func makeUIView(context: Context) -> RemoteScreenView {
        let v = RemoteScreenView(video: RcBridge.shared.video, model: model)
        v.modifiers = modifiers
        v.controller = controller
        v.isActive = active
        controller.view = v
        if active && model.layer == .fullscreen {
            RcBridge.shared.video.claimHost(v)
        }
        return v
    }

    func updateUIView(_ v: RemoteScreenView, context: Context) {
        v.isActive = active
        v.inputEnabled = active && model.canSendSessionInput && !model.sessionSheetPresented
        if active && model.layer == .fullscreen {
            RcBridge.shared.video.claimHost(v)
        }
        v.toggleKeyboardHandler = onToggleKeyboard
        v.releaseModifiersHandler = onReleaseModifiers
        v.onScreenInteraction = onScreenInteraction
        v.onToast = { [weak model] msg in model?.showToast(msg) }
        v.latchedModifier = latchedModifier
        v.topCoveredInset = topCoveredInset
        v.keyboardFrame = keyboardFrame
        v.streamSize = model.streamSize
        if let m = model.monitors.first(where: { $0.index == model.currentMonitor }) {
            v.monitorSize = CGSize(width: m.width, height: m.height)
        } else {
            v.monitorSize = nil
        }
        v.cursorMetaKind = model.cursorMetaKind
        v.cursorVisible = model.cursorVisible
        v.touchMode = model.touchMode
        if v.cursorGlyph?.image !== model.cursor?.image {
            v.cursorGlyph = model.cursor
        }
        v.setWindowFocus(Self.windowFocusTarget(model), currentMonitor: model.currentMonitor)
        v.scheduleMouseLockSync()
    }

    private static func windowFocusTarget(_ model: AppModel) -> RemoteScreenView.WindowFocusTarget? {
        guard let w = model.activeWindow else { return nil }
        var size: CGSize?
        if let m = model.monitors.first(where: { $0.index == w.monitor }), m.width > 0, m.height > 0 {
            size = CGSize(width: m.width, height: m.height)
        }
        return RemoteScreenView.WindowFocusTarget(
            hwnd: w.hwnd,
            bounds: CGRect(x: w.rx, y: w.ry, width: w.rw, height: w.rh),
            monitor: w.monitor,
            monitorSize: size
        )
    }

    static func dismantleUIView(_ v: RemoteScreenView, coordinator: ()) {
        v.isActive = false
        v.cancelInput()
        v.resetAutoMouseLock()
        RcBridge.shared.video.releaseHost(v)
    }
}
