import CoreGraphics
import Foundation

let gestureLongPressMs: Int64 = Int64(MobileUiTokens.Gesture.touchpadLongPressMs)
let trackpadDoubleTapWindowMs: Int64 = Int64(MobileUiTokens.Gesture.trackpadDoubleTapWindowMs)
let trackpadDoubleTapLiftMaxMs: Int64 = Int64(MobileUiTokens.Gesture.trackpadDoubleTapLiftMaxMs)
let directDoubleTapWindowMs: Int64 = Int64(MobileUiTokens.Gesture.directDoubleTapWindowMs)
let directDoubleTapMaxDistDp: CGFloat = MobileUiTokens.Gesture.directDoubleTapMaxDistDp
let twoFingerTapMaxMs: Int64 = Int64(MobileUiTokens.Gesture.twoFingerTapMaxMs)
let threeFingerTapMaxMs: Int64 = Int64(MobileUiTokens.Gesture.threeFingerTapMaxMs)
let directLongPressMs: Int64 = Int64(MobileUiTokens.Gesture.directLongPressMs)

enum PadGesture {
    case pending, trackpadMove, tapDragArmed, dragging, longPressed
    case twoPending, twoPinchLocal, twoScroll, threePending, done
}

enum DirectGesture {
    case pending, pan, drag, hold, twoPending, twoPinch, twoScroll, three, done
}

struct GestureContact {
    let id: Int
    let pos: CGPoint
}

private func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
private func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
private func * (a: CGPoint, k: CGFloat) -> CGPoint { CGPoint(x: a.x * k, y: a.y * k) }
private func length(_ p: CGPoint) -> CGFloat { hypot(p.x, p.y) }
private func dot(_ a: CGPoint, _ b: CGPoint) -> CGFloat { a.x * b.x + a.y * b.y }

/// Millisecond input timestamps allow at most 60 samples plus the interpolation endpoints.
private struct MotionWindow {
    private var times = Array(repeating: Int64(0), count: 64)
    private var positions = Array(repeating: CGPoint.zero, count: 64)
    private var first = 0, last = 0

    mutating func reset(_ p: CGPoint, _ ms: Int64) {
        first = 0; last = 0
        times[0] = ms; positions[0] = p
    }

    mutating func sample(_ p: CGPoint, _ ms: Int64) -> CGPoint {
        if times[last] != ms { last = (last + 1) % times.count }
        times[last] = ms; positions[last] = p
        let cutoff = ms - 60
        while first != last && times[(first + 1) % times.count] <= cutoff { first = (first + 1) % times.count }
        guard first != last else { return .zero }
        if times[first] >= cutoff {
            return (p - positions[first]) * (1000 / CGFloat(ms - times[first]))
        }
        let second = (first + 1) % times.count
        var anchor = positions[first]
        if second != last {
            let t = CGFloat(cutoff - times[first]) / CGFloat(times[second] - times[first])
            anchor = anchor + (positions[second] - anchor) * t
        }
        return (p - anchor) * (1000 / 60)
    }
}

final class WheelCarry {
    private var units: CGFloat = 0
    func add(_ delta: CGFloat) -> Int {
        units += delta
        guard abs(units) >= 12 else { return 0 }
        let step = Int(units)
        units -= CGFloat(step)
        return step
    }
}

private struct TwoFingerScrollEmitter {
    var horizontal = false
    var crossTravel: CGFloat = 0
    var carry = WheelCarry()
    var velocity: CGFloat = 0
    var lastMoveMs: Int64?
    var emitted = 0

    mutating func stop() {
        velocity = 0; lastMoveMs = nil; crossTravel = 0; carry = WheelCarry()
    }

    mutating func feed(_ delta: CGPoint, speed: CGPoint, ms: Int64, density: CGFloat, callbacks: TwoFingerCallbacks) {
        let along = horizontal ? delta.x : delta.y, cross = horizontal ? delta.y : delta.x
        if abs(cross) > 2 * abs(along) {
            crossTravel = crossTravel * cross < 0 ? cross : crossTravel + cross
            if abs(crossTravel) >= 28 * density { horizontal.toggle(); stop() }
        } else if along != 0 { crossTravel = 0 }
        let dp = (horizontal ? -delta.x : delta.y) / density
        guard dp != 0 else { return }
        let rate = (horizontal ? -speed.x : speed.y) / density
        let t = min(max((abs(rate) - 120) / 1080, 0), 1)
        let gain = 3 + 6 * t * t * (3 - 2 * t)
        velocity = rate * gain
        lastMoveMs = ms
        let step = carry.add(dp * gain)
        if step != 0 { emitted += abs(step); callbacks.sendWheel(delta: step, horizontal: horizontal) }
    }

    func fling(_ ms: Int64, callbacks: TwoFingerCallbacks) {
        guard let lastMoveMs else { return }
        let factor = min(max(CGFloat(120 - (ms - lastMoveMs)) / 75, 0), 1)
        let speed = min(max(velocity, -2600), 2600) * factor
        if abs(speed) >= 160 { callbacks.onScrollFling(velocity: speed, horizontal: horizontal, carry: carry) }
    }
}

protocol TwoFingerCallbacks: AnyObject {
    func onLocalPinchPan(centroid: CGPoint, prevCentroid: CGPoint?, span: CGFloat, prevSpan: CGFloat)
    func onPinchEnded()
    func sendWheel(delta: Int, horizontal: Bool)
    func onScrollFling(velocity: CGFloat, horizontal: Bool, carry: WheelCarry)
    func onThreeFingerHaptic()
    func onToggleKeyboard()
    func onScrollStart(anchor: CGPoint?)
    func onTwoFingerTap(anchor: CGPoint?)
    func clearHoldRing()
}

private enum MultiPhase { case pending, scroll, pinch, three, suspended, pan, ended }

private final class TwoFingerArbitrator {
    private unowned let callbacks: TwoFingerCallbacks
    private let direct: Bool
    private let downMs: Int64, twoTapMs: Int64, threeTapMs: Int64
    private let touchSlop: CGFloat, density: CGFloat, slop: CGFloat, pinchThreshold: CGFloat
    private var origins: [Int: CGPoint]
    private var eligible: Bool, remoteAllowed: Bool
    private var previousCount: Int
    private var a0: GestureContact, b0: GestureContact
    private var center0 = CGPoint.zero, previousCenter = CGPoint.zero
    private var span0: CGFloat = 0, previousSpan: CGFloat = 0
    private var candidate = false, hadPinch = false
    private var scrollStart: Int64 = 0
    private var survivor: (finger: GestureContact, ms: Int64)?
    private var motion = MotionWindow()
    private var scroll = TwoFingerScrollEmitter()
    private(set) var phase = MultiPhase.pending
    var visible: MultiPhase { survivor == nil ? phase : .suspended }

    init(direct: Bool, callbacks: TwoFingerCallbacks, touchSlop: CGFloat, density: CGFloat,
         pinchSlop: CGFloat, twoTapMs: Int64, threeTapMs: Int64, first: GestureContact,
         firstMs: Int64, travel: CGFloat, canTap: Bool, points: [GestureContact], ms: Int64,
         remote: Bool = true) {
        self.direct = direct; self.callbacks = callbacks; self.touchSlop = touchSlop; self.density = density
        self.twoTapMs = twoTapMs; self.threeTapMs = threeTapMs; downMs = ms
        slop = ms - firstMs <= 60 ? 8 * density : min(max(touchSlop, 8 * density), 10 * density)
        pinchThreshold = max(1.25 * slop, pinchSlop)
        origins = [first.id: first.pos]
        eligible = canTap && travel < slop && points.contains { $0.id == first.id }
        remoteAllowed = remote
        previousCount = points.count; a0 = points[0]; b0 = points[1]
        for p in points { if origins[p.id] == nil { origins[p.id] = p.pos }; observe(p) }
        if points.count == 2 { rebase(points, ms) }
        else { phase = points.count <= 4 && eligible ? .three : .ended }
    }

    func observe(_ p: GestureContact) {
        guard eligible else { return }
        guard let start = origins[p.id], length(p.pos - start) < slop else { eligible = false; return }
    }

    private func rebase(_ points: [GestureContact], _ ms: Int64) {
        a0 = points[0]; b0 = points[1]
        center0 = (a0.pos + b0.pos) * 0.5; span0 = length(a0.pos - b0.pos)
        previousCenter = center0; previousSpan = span0
        candidate = false; survivor = nil
        motion.reset(center0, ms)
    }

    func update(_ points: [GestureContact], _ ms: Int64, remote: Bool = true, zoom: CGFloat = 1) {
        guard phase != .ended else { return }
        remoteAllowed = remoteAllowed && remote
        let count = points.count
        if count > 4 || (count >= 3 && phase != .three) {
            guard count <= 4, phase == .pending, survivor == nil, ms - downMs <= threeTapMs,
                  points.contains(where: { $0.id == a0.id }), points.contains(where: { $0.id == b0.id })
            else { phase = .ended; return }
            for p in points where origins[p.id] == nil { origins[p.id] = p.pos }
            phase = .three
        } else if phase == .three && count == 4 && previousCount == 3 {
            guard origins.count == 3, survivor == nil, ms - downMs <= threeTapMs,
                  origins.keys.allSatisfy({ id in points.contains { $0.id == id } })
            else { phase = .ended; return }
            for p in points where origins[p.id] == nil { origins[p.id] = p.pos }
        } else if count > previousCount { eligible = false }
        previousCount = count
        for p in points { observe(p) }
        if phase == .three { if !eligible { phase = .ended }; return }
        if count == 1 {
            let p = points[0]
            if let s = survivor {
                if s.finger.id != p.id { phase = .ended }
                else if direct && phase == .pinch && zoom > 1.02 && length(p.pos - s.finger.pos) > touchSlop {
                    phase = .pan; survivor = nil
                }
            } else { survivor = (p, ms) }
            return
        }
        if phase == .pan { phase = .pinch; rebase(points, ms); return }
        if let s = survivor {
            guard ms - s.ms <= 160, points.contains(where: { $0.id == s.finger.id })
            else { phase = .ended; return }
            scroll.stop(); rebase(points, ms); return
        }
        let a = points[0].id == a0.id ? points[0] : points[1]
        let b = points[0].id == a0.id ? points[1] : points[0]
        guard a.id == a0.id, b.id == b0.id else {
            eligible = false; scroll.stop(); rebase(points, ms); return
        }
        let center = (a.pos + b.pos) * 0.5, span = length(a.pos - b.pos)
        let speed = motion.sample(center, ms)
        let u = a.pos - a0.pos, v = b.pos - b0.pos, mid = (u + v) * 0.5
        let m = length(mid), s = abs(span - span0), alignment = dot(u, v)
        if phase == .pending {
            let shared = m == 0 ? 0 : min(dot(u, mid), dot(v, mid)) / m
            let pinch = s >= pinchThreshold && s >= 0.85 * m
            if m >= slop, alignment > 0, shared >= slop * 0.5, s < 1.25 * m {
                phase = .scroll; scrollStart = ms; scroll.horizontal = abs(mid.x) > 1.2 * abs(mid.y)
                if remoteAllowed { callbacks.onScrollStart(anchor: direct ? center0 : nil) }
            } else if pinch && (candidate || min(length(u), length(v)) >= slop * 0.5 || s >= 2 * slop) {
                phase = .pinch; hadPinch = true
            }
            candidate = pinch
        } else if phase == .scroll, ms - scrollStart <= 180, scroll.emitted < 120,
                  alignment < 0, s >= max(18 * density, pinchThreshold) {
            scroll.stop(); phase = .pinch; hadPinch = true
            previousCenter = center; previousSpan = span; return
        }
        if phase == .scroll && remoteAllowed {
            scroll.feed(center - previousCenter, speed: speed, ms: ms, density: density, callbacks: callbacks)
        } else if phase == .pinch || phase == .scroll {
            callbacks.onLocalPinchPan(centroid: center, prevCentroid: previousCenter, span: span,
                                      prevSpan: phase == .pinch ? previousSpan : span)
        }
        previousCenter = center; previousSpan = span
    }

    func finish(_ ms: Int64) {
        switch phase {
        case .pending where remoteAllowed && eligible && ms - downMs <= twoTapMs:
            callbacks.onTwoFingerTap(anchor: direct ? center0 : nil)
        case .three where remoteAllowed && eligible && ms - downMs <= threeTapMs:
            callbacks.onThreeFingerHaptic(); callbacks.onToggleKeyboard()
        case .scroll where remoteAllowed: scroll.fling(ms, callbacks: callbacks)
        case .pinch: callbacks.onPinchEnded()
        case .ended where hadPinch: callbacks.onPinchEnded()
        default: break
        }
    }
}

protocol TrackpadCallbacks: TwoFingerCallbacks {
    func currentCursor() -> CGPoint
    func syncCursorForGestureStart()
    func sendMouseMove(nx: CGFloat, ny: CGFloat)
    func sendMouseButton(button: Int, down: Bool)
    func applyTrackpadDelta(dx: CGFloat, dy: CGFloat, dtMs: CGFloat, forceSend: Bool)
    func onTapDragArmedHaptic()
    func onTapHaptic()
    func onLongPressRightBuzz()
    func onTrackpadHoldArmed()
    func onRightClickHaptic()
    func onRippleAtCursor(isRight: Bool)
    func onReleaseModifiers()
    func schedulePendingTapFlush(token: Int64, delayMs: Int64)
    func cancelPendingTapFlush()
}

extension TrackpadCallbacks {
    func trackpadTwoFingerTap() {
        onRightClickHaptic()
        onRippleAtCursor(isRight: true)
        let p = currentCursor()
        sendMouseMove(nx: p.x, ny: p.y)
        sendMouseButton(button: 1, down: true)
        sendMouseButton(button: 1, down: false)
        onReleaseModifiers()
    }
}

/// Pure laptop Precision Touchpad state machine.
/// - A single tap waits for `doubleTapWindowMs` so a quick second tap-and-hold starts a
///   single-button drag without sending WM_LBUTTONDBLCLK (which can maximize a window or open a file).
/// - Lifting the second tap quickly within `dragMicroSlopPx` completes a double-click on lift.
/// - A single-finger long press (`longPressTimeoutMs`) right-clicks on lift and never starts a drag.
/// - A two-finger tap also right-clicks. The cursor stays in place on lift.
/// - A parallel two-finger drag scrolls naturally on both axes, even when zoomed in.
/// - A two-finger pinch zooms and pans the canvas, including on virtual displays.
/// - A three-finger tap toggles the keyboard bar.
final class TrackpadGestureController {
    private let touchSlop: CGFloat
    private let dragMicroSlopPx: CGFloat
    private let doubleTapMaxDistPx: CGFloat
    private unowned let callbacks: TrackpadCallbacks
    private let densityScale: CGFloat
    private let longPressTimeoutMs: Int64
    private let doubleTapWindowMs: Int64
    private let doubleTapLiftMaxMs: Int64
    private let twoFingerTapLimitMs: Int64
    private let threeFingerTapLimitMs: Int64

    private struct PendingTap {
        let token: Int64
        let upMs: Int64
        let upPos: CGPoint
        let cursor: CGPoint
    }

    private var nextTapToken: Int64 = 0
    private var pendingTap: PendingTap?
    private(set) var mode: PadGesture = .done
    private(set) var leftButtonDown = false

    private var startPos = CGPoint.zero
    private var suppressTap = false
    private var downTime: Int64 = 0
    private var prevSinglePos = CGPoint.zero
    private var prevMoveMs: Int64 = 0

    private var firstID = 0
    private var firstTravel: CGFloat = 0
    private var lastEventMs: Int64 = 0
    private let pinchSlop: CGFloat
    private var multi: TwoFingerArbitrator?

    init(
        touchSlop: CGFloat,
        dragMicroSlopPx: CGFloat,
        doubleTapMaxDistPx: CGFloat,
        pinchSlopPx: CGFloat = 0,
        callbacks: TrackpadCallbacks,
        densityScale: CGFloat = 1,
        longPressTimeoutMs: Int64 = gestureLongPressMs,
        doubleTapWindowMs: Int64 = trackpadDoubleTapWindowMs,
        doubleTapLiftMaxMs: Int64 = trackpadDoubleTapLiftMaxMs,
        twoFingerTapMaxMs twoFingerTapLimitMs: Int64 = twoFingerTapMaxMs,
        threeFingerTapMaxMs threeFingerTapLimitMs: Int64 = threeFingerTapMaxMs
    ) {
        self.touchSlop = touchSlop
        self.dragMicroSlopPx = dragMicroSlopPx
        self.doubleTapMaxDistPx = doubleTapMaxDistPx
        self.callbacks = callbacks
        self.densityScale = densityScale
        self.longPressTimeoutMs = longPressTimeoutMs
        self.doubleTapWindowMs = doubleTapWindowMs
        self.doubleTapLiftMaxMs = doubleTapLiftMaxMs
        self.twoFingerTapLimitMs = twoFingerTapLimitMs
        self.threeFingerTapLimitMs = threeFingerTapLimitMs
        pinchSlop = pinchSlopPx
    }

    func hasPendingTap() -> Bool {
        pendingTap != nil
    }

    /// Remaining milliseconds until the single-finger long press fires, or nil if no timer applies.
    func longPressRemainingMs(nowMs: Int64) -> Int64? {
        guard mode == .pending else { return nil }
        return max(longPressTimeoutMs &- (nowMs &- downTime), 0)
    }

    func flushPendingTap() {
        guard let tap = pendingTap else { return }
        pendingTap = nil
        callbacks.cancelPendingTapFlush()
        callbacks.onTapHaptic()
        callbacks.onRippleAtCursor(isRight: false)
        callbacks.sendMouseMove(nx: tap.cursor.x, ny: tap.cursor.y)
        callbacks.sendMouseButton(button: 0, down: true)
        callbacks.sendMouseButton(button: 0, down: false)
        callbacks.onReleaseModifiers()
    }

    func cancelPendingTap() {
        if pendingTap != nil {
            pendingTap = nil
            callbacks.cancelPendingTapFlush()
        }
    }

    func onPendingTapTimeout(token: Int64) {
        if pendingTap?.token == token {
            flushPendingTap()
        }
    }

    func onFirstDown(pos: CGPoint, nowMs: Int64, id: Int = 0, suppressTap: Bool = false) {
        self.suppressTap = suppressTap
        startPos = pos
        downTime = nowMs
        prevSinglePos = pos
        prevMoveMs = nowMs
        leftButtonDown = false
        firstID = id; firstTravel = 0; multi = nil; lastEventMs = nowMs

        callbacks.syncCursorForGestureStart()
        if suppressTap { cancelPendingTap() }
        if let tap = pendingTap {
            let withinTime = (nowMs &- tap.upMs) <= doubleTapWindowMs
            let withinDist = length(pos - tap.upPos) <= doubleTapMaxDistPx
            if withinTime && withinDist {
                // Consume the first tap and hold the button until the second tap drags or lifts.
                pendingTap = nil
                callbacks.cancelPendingTapFlush()
                let cursor = callbacks.currentCursor()
                callbacks.sendMouseMove(nx: cursor.x, ny: cursor.y)
                callbacks.sendMouseButton(button: 0, down: true)
                leftButtonDown = true
                callbacks.onTapDragArmedHaptic()
                mode = .tapDragArmed
                return
            }
            flushPendingTap()
        }
        mode = .pending
    }

    func onLongPressTimeout() {
        guard mode == .pending else { return }
        mode = .longPressed
        callbacks.onLongPressRightBuzz()
        callbacks.onTrackpadHoldArmed()
    }

    func onLift(_ p: GestureContact) {
        if p.id == firstID { firstTravel = max(firstTravel, length(p.pos - startPos)) }
        multi?.observe(p)
    }

    @discardableResult
    func update(_ pressed: [GestureContact], nowMs: Int64) -> Bool {
        let dt = min(max(nowMs - lastEventMs, 4), 32)
        lastEventMs = nowMs
        if pressed.isEmpty { finishOnAllUp(upMs: nowMs); return true }
        if pressed.count > 1 || multi != nil {
            if mode == .longPressed { callbacks.clearHoldRing() }
            if leftButtonDown { releaseLeftIfHeld(); callbacks.onReleaseModifiers() }
            if let multi { multi.update(pressed, nowMs) }
            else {
                multi = TwoFingerArbitrator(direct: false, callbacks: callbacks, touchSlop: touchSlop, density: densityScale,
                    pinchSlop: pinchSlop, twoTapMs: twoFingerTapLimitMs, threeTapMs: threeFingerTapLimitMs,
                    first: GestureContact(id: firstID, pos: startPos), firstMs: downTime, travel: firstTravel,
                    canTap: !suppressTap && mode == .pending && nowMs - downTime <= twoFingerTapLimitMs,
                    points: pressed, ms: nowMs)
            }
            switch multi!.visible {
            case .pending: mode = .twoPending
            case .pinch: mode = .twoPinchLocal
            case .scroll: mode = .twoScroll
            case .three: mode = .threePending
            default: mode = .done
            }
            return false
        }
        let pos = pressed[0].pos
        let delta = pos - startPos
        firstTravel = max(firstTravel, length(delta))
        switch mode {
        case .pending, .tapDragArmed, .longPressed:
            let armed = mode == .tapDragArmed
            if length(delta) > (armed ? dragMicroSlopPx : touchSlop) {
                if mode == .longPressed { callbacks.clearHoldRing() }
                mode = armed ? .dragging : .trackpadMove
                prevSinglePos = pos; prevMoveMs = nowMs
                callbacks.applyTrackpadDelta(dx: delta.x, dy: delta.y, dtMs: CGFloat(dt), forceSend: armed)
            }
        case .trackpadMove, .dragging:
            let d = pos - prevSinglePos
            callbacks.applyTrackpadDelta(dx: d.x, dy: d.y, dtMs: CGFloat(max(nowMs - prevMoveMs, 1)), forceSend: false)
            prevSinglePos = pos; prevMoveMs = nowMs
        default: break
        }
        return false
    }

    private func finishOnAllUp(upMs: Int64) {
        multi?.finish(upMs); multi = nil
        switch mode {
        case .pending:
            guard !suppressTap, firstTravel <= touchSlop else { break }
            let cursor = callbacks.currentCursor()
            nextTapToken &+= 1
            let token = nextTapToken
            pendingTap = PendingTap(token: token, upMs: upMs, upPos: startPos, cursor: cursor)
            callbacks.schedulePendingTapFlush(token: token, delayMs: doubleTapWindowMs)
        case .trackpadMove:
            let cursor = callbacks.currentCursor()
            callbacks.sendMouseMove(nx: cursor.x, ny: cursor.y)
        case .tapDragArmed:
            releaseLeftIfHeld()
            if (0...doubleTapLiftMaxMs).contains(upMs - downTime), firstTravel <= dragMicroSlopPx {
                let cursor = callbacks.currentCursor()
                callbacks.onRippleAtCursor(isRight: false)
                callbacks.sendMouseMove(nx: cursor.x, ny: cursor.y)
                callbacks.sendMouseButton(button: 0, down: true)
                callbacks.sendMouseButton(button: 0, down: false)
            }
            callbacks.onReleaseModifiers()
        case .dragging:
            if leftButtonDown {
                let cursor = callbacks.currentCursor()
                callbacks.sendMouseMove(nx: cursor.x, ny: cursor.y)
                callbacks.sendMouseButton(button: 0, down: false)
                leftButtonDown = false
                callbacks.onReleaseModifiers()
            }

        case .longPressed:
            callbacks.clearHoldRing()
            let cursor = callbacks.currentCursor()
            callbacks.onRippleAtCursor(isRight: true)
            callbacks.sendMouseMove(nx: cursor.x, ny: cursor.y)
            callbacks.sendMouseButton(button: 1, down: true)
            callbacks.sendMouseButton(button: 1, down: false)
            callbacks.onReleaseModifiers()
        default: break
        }
        mode = .done
    }

    func onGestureFinally() {
        if mode == .longPressed { callbacks.clearHoldRing() }
        if leftButtonDown { releaseLeftIfHeld(); callbacks.onReleaseModifiers() }
        multi = nil; mode = .done
    }
    private func releaseLeftIfHeld() {
        if leftButtonDown {
            callbacks.sendMouseButton(button: 0, down: false)
            leftButtonDown = false
        }
    }
}

protocol DirectCallbacks: TwoFingerCallbacks {
    func onMouseTo(pos: CGPoint)
    func sendMouseButton(button: Int, down: Bool)
    func onLocalPan(_ delta: CGPoint)
    func zoomScale() -> CGFloat
    func onPanFling(_ velocity: CGPoint)
    func onDirectHoldArmed(_ pos: CGPoint)
    func onDragHaptic()
    func onDragStarted(pos: CGPoint)
    func onDragMoved(pos: CGPoint)
    func onDragEnded()
    func onHoldBuzz()
    func onTapHaptic()
    func onRipple(pos: CGPoint, isRight: Bool)
    func onReleaseModifiers()
}

extension DirectCallbacks {
    func directTwoFingerTap(at p: CGPoint) {
        onHoldBuzz(); onRipple(pos: p, isRight: true); onMouseTo(pos: p)
        sendMouseButton(button: 1, down: true); sendMouseButton(button: 1, down: false)
        onReleaseModifiers()
    }
}

/// Before a hold, a direct swipe pans only the viewport. A hold can become a drag or right-click.
final class DirectGestureController {
    private let touchSlop: CGFloat
    private let doubleTapMaxDistPx: CGFloat
    private unowned let callbacks: DirectCallbacks
    private let densityScale: CGFloat
    private let longPressTimeoutMs: Int64
    private let doubleTapWindowMs: Int64
    private let twoFingerTapLimitMs: Int64
    private let threeFingerTapLimitMs: Int64

    private(set) var mode: DirectGesture = .done
    private(set) var leftButtonDown = false

    private var startPos = CGPoint.zero
    private var suppressTap = false
    private var tapTargetPos = CGPoint.zero
    private var isMultiTapCandidate = false
    private var lastTapAnchorPos: CGPoint?
    private var lastTapUpMs: Int64 = 0
    private var downMs: Int64 = 0
    private var lastDragPos = CGPoint.zero
    private var multi: TwoFingerArbitrator?
    private var firstID = 0
    private var firstTravel: CGFloat = 0
    private var previousPos = CGPoint.zero
    private var panMotion = MotionWindow()
    private var panVelocity = CGPoint.zero
    private var lastPanMs: Int64 = 0
    private var remoteAllowed = true
    private let pinchSlop: CGFloat

    init(
        touchSlop: CGFloat,
        pinchSlopPx: CGFloat = 0,
        callbacks: DirectCallbacks,
        densityScale: CGFloat = 1,
        longPressTimeoutMs: Int64 = directLongPressMs,
        doubleTapWindowMs: Int64 = directDoubleTapWindowMs,
        doubleTapMaxDistPx: CGFloat? = nil,
        twoFingerTapMaxMs twoFingerTapLimitMs: Int64 = twoFingerTapMaxMs,
        threeFingerTapMaxMs threeFingerTapLimitMs: Int64 = threeFingerTapMaxMs
    ) {
        self.touchSlop = touchSlop
        self.doubleTapMaxDistPx = doubleTapMaxDistPx ?? (directDoubleTapMaxDistDp * max(densityScale, 1))
        self.callbacks = callbacks
        self.densityScale = densityScale
        self.longPressTimeoutMs = longPressTimeoutMs
        self.doubleTapWindowMs = doubleTapWindowMs
        self.twoFingerTapLimitMs = twoFingerTapLimitMs
        self.threeFingerTapLimitMs = threeFingerTapLimitMs
        pinchSlop = pinchSlopPx
    }

    func longPressRemainingMs(nowMs: Int64) -> Int64? {
        guard remoteAllowed, mode == .pending else { return nil }
        return max(longPressTimeoutMs &- (nowMs &- downMs), 0)
    }

    func onFirstDown(pos: CGPoint, nowMs: Int64, id: Int = 0, onVideo: Bool = true, suppressTap: Bool = false) {
        remoteAllowed = onVideo
        self.suppressTap = suppressTap || !onVideo
        startPos = pos
        downMs = nowMs
        lastDragPos = pos
        leftButtonDown = false
        firstID = id; firstTravel = 0; multi = nil; previousPos = pos
        panMotion.reset(pos, nowMs); panVelocity = .zero

        if !self.suppressTap, let anchor = lastTapAnchorPos,
           nowMs >= lastTapUpMs,
           (nowMs &- lastTapUpMs) <= doubleTapWindowMs,
           length(pos - anchor) <= doubleTapMaxDistPx {
            tapTargetPos = anchor
            isMultiTapCandidate = true
        } else {
            tapTargetPos = pos
            isMultiTapCandidate = false
            lastTapAnchorPos = nil
        }
        mode = .pending
    }

    func onLongPressTimeout() {
        guard remoteAllowed, mode == .pending else { return }
        mode = .hold; lastTapAnchorPos = nil; isMultiTapCandidate = false
        callbacks.onHoldBuzz(); callbacks.onDirectHoldArmed(startPos)
    }

    func onLift(_ p: GestureContact) { multi?.observe(p) }

    @discardableResult
    func update(_ pressed: [GestureContact], nowMs: Int64, onVideo: Bool = true) -> Bool {
        if pressed.isEmpty { finishOnAllUp(nowMs); return true }
        remoteAllowed = remoteAllowed && onVideo
        if pressed.count > 1 || (multi != nil && mode != .pan) {
            if mode == .hold { callbacks.clearHoldRing() }
            releaseDragIfHeld()
            isMultiTapCandidate = false; lastTapAnchorPos = nil
            if let multi { multi.update(pressed, nowMs, remote: remoteAllowed, zoom: callbacks.zoomScale()) }
            else {
                multi = TwoFingerArbitrator(direct: true, callbacks: callbacks, touchSlop: touchSlop, density: densityScale,
                    pinchSlop: pinchSlop, twoTapMs: twoFingerTapLimitMs, threeTapMs: threeFingerTapLimitMs,
                    first: GestureContact(id: firstID, pos: startPos), firstMs: downMs, travel: firstTravel,
                    canTap: !suppressTap && mode == .pending && nowMs - downMs <= twoFingerTapLimitMs,
                    points: pressed, ms: nowMs, remote: remoteAllowed)
            }
            switch multi!.visible {
            case .pending: mode = .twoPending
            case .pinch: mode = .twoPinch
            case .scroll: mode = .twoScroll
            case .three: mode = .three
            case .pan:
                mode = .pan; previousPos = pressed[0].pos
                panMotion.reset(previousPos, nowMs); panVelocity = .zero
            default: mode = .done
            }
            return false
        }
        let pos = pressed[0].pos, delta = pos - startPos
        firstTravel = max(firstTravel, length(delta))
        if mode == .pending || mode == .pan {
            panVelocity = panMotion.sample(pos, nowMs); lastPanMs = nowMs
        }
        switch mode {
        case .pending where length(delta) > touchSlop * (isMultiTapCandidate ? 1.75 : 1):
            mode = .pan; isMultiTapCandidate = false; lastTapAnchorPos = nil
            previousPos = pos; callbacks.onLocalPan(delta)
        case .pan:
            if pos != previousPos { callbacks.onLocalPan(pos - previousPos); previousPos = pos }
        case .hold where length(delta) >= 10 * densityScale:
            mode = .drag; callbacks.clearHoldRing(); callbacks.onMouseTo(pos: startPos)
            callbacks.sendMouseButton(button: 0, down: true); leftButtonDown = true
            callbacks.onDragHaptic(); lastDragPos = pos; callbacks.onMouseTo(pos: pos); callbacks.onDragStarted(pos: pos)
        case .drag where pos != lastDragPos:
            lastDragPos = pos; callbacks.onMouseTo(pos: pos); callbacks.onDragMoved(pos: pos)
        default: break
        }
        return false
    }

    private func finishOnAllUp(_ ms: Int64) {
        let fromPinch = multi?.phase == .pan
        multi?.finish(ms); multi = nil
        switch mode {
        case .pending where !suppressTap:
            lastTapAnchorPos = tapTargetPos; lastTapUpMs = ms
            callbacks.onTapHaptic(); callbacks.onRipple(pos: tapTargetPos, isRight: false)
            callbacks.onMouseTo(pos: tapTargetPos); callbacks.sendMouseButton(button: 0, down: true)
            callbacks.sendMouseButton(button: 0, down: false); callbacks.onReleaseModifiers()
        case .pan:
            if fromPinch && callbacks.zoomScale() <= 1.04 { callbacks.onPinchEnded() }
            else if callbacks.zoomScale() > 1.02, ms - lastPanMs <= 60, length(panVelocity) >= 100 * densityScale {
                callbacks.onPanFling(panVelocity)
            }
        case .drag: callbacks.onMouseTo(pos: lastDragPos); releaseDragIfHeld()
        case .hold:
            callbacks.clearHoldRing(); callbacks.onRipple(pos: startPos, isRight: true); callbacks.onMouseTo(pos: startPos)
            callbacks.sendMouseButton(button: 1, down: true); callbacks.sendMouseButton(button: 1, down: false)
            callbacks.onReleaseModifiers()
        default: break
        }
        isMultiTapCandidate = false; mode = .done
    }

    func onGestureFinally() {
        if mode != .done { lastTapAnchorPos = nil }
        if mode == .hold { callbacks.clearHoldRing() }
        releaseDragIfHeld(); multi = nil; isMultiTapCandidate = false; mode = .done
    }

    private func releaseDragIfHeld() {
        guard leftButtonDown else { return }
        callbacks.sendMouseButton(button: 0, down: false); leftButtonDown = false
        callbacks.onDragEnded(); callbacks.onReleaseModifiers()
    }
}

/// Integral of velocity(t) = velocity(0) * exp(-8t), shared by wheel and canvas decay.
struct GestureDecay {
    var velocity: CGFloat
    let stopSpeed: CGFloat

    mutating func step(seconds: CGFloat) -> CGFloat? {
        guard abs(velocity) >= stopSpeed else { return nil }
        let decay = exp(-8 * seconds)
        let delta = velocity * (1 - decay) / 8
        velocity *= decay
        return delta
    }
}
