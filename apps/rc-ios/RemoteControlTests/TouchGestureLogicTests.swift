import CoreGraphics
import Foundation
import XCTest

// Simple fixtures number fingers in array order. Identity and staggered-lift tests use explicit IDs.
private extension TrackpadGestureController {
    @discardableResult
    func onPointerUpdate(pressed: [CGPoint], nowMs: Int64) -> Bool {
        update(pressed.enumerated().map { GestureContact(id: $0.offset, pos: $0.element) }, nowMs: nowMs)
    }
}

private extension DirectGestureController {
    @discardableResult
    func onPointerUpdate(pressed: [CGPoint], nowMs: Int64) -> Bool {
        update(pressed.enumerated().map { GestureContact(id: $0.offset, pos: $0.element) }, nowMs: nowMs)
    }
}

private final class FakeTrackpadHost: TrackpadCallbacks {
    var cursorX: CGFloat = 0.5
    var cursorY: CGFloat = 0.5
    var hostCursor: CGPoint?
    var events: [String] = []
    var scheduledToken: Int64?
    var scheduledDelayMs: Int64?
    var buzzCount = 0
    var tapHapticCount = 0
    var tapDragHapticCount = 0
    var pinchPanCount = 0
    var keyboardToggleCount = 0
    var wheels: [(delta: Int, horizontal: Bool)] = []
    var flings: [CGPoint] = []

    func currentCursor() -> CGPoint {
        CGPoint(x: cursorX, y: cursorY)
    }

    func syncCursorForGestureStart() {
        guard let hostCursor else { return }
        cursorX = hostCursor.x
        cursorY = hostCursor.y
    }

    func sendMouseMove(nx: CGFloat, ny: CGFloat) {
        events.append(String(format: "move(%.2f,%.2f)", Double(nx), Double(ny)))
    }

    func sendMouseButton(button: Int, down: Bool) {
        let b = button == 0 ? "L" : "R"
        events.append("\(b):\(down ? "down" : "up")")
    }

    func applyTrackpadDelta(dx: CGFloat, dy: CGFloat, dtMs: CGFloat, forceSend: Bool) {
        cursorX = CGFloat(min(max(Float(cursorX) + Float(dx) / 1000, 0), 1))
        cursorY = CGFloat(min(max(Float(cursorY) + Float(dy) / 1000, 0), 1))
        let event = String(format: "delta(%.1f,%.1f,force=\(forceSend))", Double(dx), Double(dy))
        events.append(event)
    }

    func onLocalPinchPan(centroid: CGPoint, prevCentroid: CGPoint?, span: CGFloat, prevSpan: CGFloat) {
        pinchPanCount += 1
    }

    func sendWheel(delta: Int, horizontal: Bool) {
        wheels.append((delta, horizontal))
    }

    var holdRing = false
    func clearHoldRing() { holdRing = false }
    func onTrackpadHoldArmed() { holdRing = true }
    func onPinchEnded() {}
    func onScrollStart(anchor: CGPoint?) { XCTAssertNil(anchor) }
    func onTwoFingerTap(anchor: CGPoint?) { XCTAssertNil(anchor); trackpadTwoFingerTap() }
    func onTapDragArmedHaptic() { tapDragHapticCount += 1 }
    func onTapHaptic() { tapHapticCount += 1 }
    func onLongPressRightBuzz() { buzzCount += 1 }
    func onRightClickHaptic() { events.append("rHaptic") }
    func onThreeFingerHaptic() {}

    func onRippleAtCursor(isRight: Bool) {
        events.append(isRight ? "rippleR" : "rippleL")
    }

    func onReleaseModifiers() { events.append("relMod") }
    func onToggleKeyboard() { keyboardToggleCount += 1 }

    func schedulePendingTapFlush(token: Int64, delayMs: Int64) {
        scheduledToken = token
        scheduledDelayMs = delayMs
    }

    func cancelPendingTapFlush() {
        scheduledToken = nil
        scheduledDelayMs = nil
    }

    func onScrollFling(velocity: CGFloat, horizontal: Bool, carry: WheelCarry) {
        flings.append(horizontal ? CGPoint(x: velocity, y: 0) : CGPoint(x: 0, y: velocity))
    }

    func newController(touchSlop: CGFloat = 24, densityScale: CGFloat = 1) -> TrackpadGestureController {
        TrackpadGestureController(
            touchSlop: touchSlop,
            dragMicroSlopPx: 18,
            doubleTapMaxDistPx: 120,
            pinchSlopPx: 0,
            callbacks: self,
            densityScale: densityScale
        )
    }
}

private final class FakeDirectHost: DirectCallbacks {
    var events: [String] = []
    var dragActive = false
    var buzzCount = 0
    var tapHapticCount = 0
    var pinchPanCount = 0
    var keyboardToggleCount = 0
    var wheels: [(delta: Int, horizontal: Bool)] = []

    func onMouseTo(pos: CGPoint) {
        events.append("to(\(Int(pos.x)),\(Int(pos.y)))")
    }

    func sendMouseButton(button: Int, down: Bool) {
        let b = button == 0 ? "L" : "R"
        events.append("\(b):\(down ? "down" : "up")")
    }

    func onLocalPinchPan(centroid: CGPoint, prevCentroid: CGPoint?, span: CGFloat, prevSpan: CGFloat) {
        pinchPanCount += 1
    }

    func sendWheel(delta: Int, horizontal: Bool) {
        wheels.append((delta, horizontal))
        events.append("wheel(\(delta),\(horizontal ? "H" : "V"))")
    }

    var pans: [CGPoint] = []
    var panFlings: [CGPoint] = []
    var pinchEnds = 0
    var zoom: CGFloat = 1
    func zoomScale() -> CGFloat { zoom }
    func onLocalPan(_ delta: CGPoint) { pans.append(delta) }
    func onPanFling(_ velocity: CGPoint) { panFlings.append(velocity) }
    func onDirectHoldArmed(_ pos: CGPoint) {}
    func onDragHaptic() {}
    func clearHoldRing() {}
    func onPinchEnded() { pinchEnds += 1 }
    func onScrollStart(anchor: CGPoint?) { onMouseTo(pos: anchor!) }
    func onTwoFingerTap(anchor: CGPoint?) { directTwoFingerTap(at: anchor!) }
    func onDragStarted(pos: CGPoint) {
        dragActive = true
        events.append("dragStart")
    }

    func onDragMoved(pos: CGPoint) { events.append("dragMove") }

    func onDragEnded() {
        dragActive = false
        events.append("dragEnd")
    }

    func onHoldBuzz() { buzzCount += 1 }
    func onTapHaptic() { tapHapticCount += 1 }
    func onThreeFingerHaptic() {}

    func onRipple(pos: CGPoint, isRight: Bool) {
        events.append(isRight ? "rippleR" : "rippleL")
    }

    func onReleaseModifiers() { events.append("relMod") }
    func onToggleKeyboard() { keyboardToggleCount += 1 }

    var flings: [CGPoint] = []
    func onScrollFling(velocity: CGFloat, horizontal: Bool, carry: WheelCarry) {
        flings.append(horizontal ? CGPoint(x: velocity, y: 0) : CGPoint(x: 0, y: velocity))
    }

    func newController(touchSlop: CGFloat = 24, densityScale: CGFloat = 1) -> DirectGestureController {
        DirectGestureController(
            touchSlop: touchSlop,
            pinchSlopPx: 0,
            callbacks: self,
            densityScale: densityScale
        )
    }
}

final class TouchGestureLogicTests: XCTestCase {
    func testTrackpadSingleTapFlushesAfter180ms() throws {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        ctrl.onFirstDown(pos: CGPoint(x: 500, y: 500), nowMs: 100)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 140))
        // Not sent yet — waiting for potential tap-2
        XCTAssertEqual(host.events, [])
        XCTAssertTrue(ctrl.hasPendingTap())
        XCTAssertEqual(host.scheduledDelayMs, trackpadDoubleTapWindowMs)

        let token = try XCTUnwrap(host.scheduledToken)
        ctrl.onPendingTapTimeout(token: token)
        XCTAssertFalse(ctrl.hasPendingTap())
        XCTAssertEqual(host.events, ["rippleL", "move(0.50,0.50)", "L:down", "L:up", "relMod"])
    }

    func testTrackpadFarTouchImmediatelyFlushesPendingTap() {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        ctrl.onFirstDown(pos: CGPoint(x: 500, y: 500), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [], nowMs: 140)
        XCTAssertTrue(ctrl.hasPendingTap())

        // Touch down 300px away within 180ms: flushes tap-1 immediately and starts a fresh Pending
        ctrl.onFirstDown(pos: CGPoint(x: 800, y: 500), nowMs: 200)
        XCTAssertFalse(ctrl.hasPendingTap())
        XCTAssertEqual(ctrl.mode, .pending)
        XCTAssertFalse(ctrl.leftButtonDown)
        XCTAssertEqual(host.events, ["rippleL", "move(0.50,0.50)", "L:down", "L:up", "relMod"])
    }

    func testTrackpadDoubleTapLiftFiresCleanDoubleClickOnLift() {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        // Tap 1: down & up (held back)
        ctrl.onFirstDown(pos: CGPoint(x: 500, y: 500), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [], nowMs: 140)
        XCTAssertEqual(host.events, [])

        // Tap 2 down within 180ms: sends ONLY the 1st LeftDown (no double-click yet)
        ctrl.onFirstDown(pos: CGPoint(x: 506, y: 502), nowMs: 240)
        XCTAssertEqual(ctrl.mode, .tapDragArmed)
        XCTAssertTrue(ctrl.leftButtonDown)
        XCTAssertNil(ctrl.longPressRemainingMs(nowMs: 240))
        XCTAssertEqual(host.tapDragHapticCount, 1)
        XCTAssertEqual(host.events, ["move(0.50,0.50)", "L:down"])

        // Tap 2 lifts quickly without moving past dragMicroSlopPx -> completes double-click ON LIFT
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 310))
        XCTAssertFalse(ctrl.leftButtonDown)
        let expected: [String] = [
            "move(0.50,0.50)",
            "L:down",
            "L:up",
            "rippleL",
            "move(0.50,0.50)",
            "L:down",
            "L:up",
            "relMod",
        ]
        XCTAssertEqual(host.events, expected)
    }

    func testTrackpadDoubleTapAndHoldDragNeverSendsDoubleClick() {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        // Tap 1
        ctrl.onFirstDown(pos: CGPoint(x: 500, y: 500), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [], nowMs: 140)

        // Tap 2 down -> immediately holds LeftDown (single press, NO click 1 was ever sent)
        ctrl.onFirstDown(pos: CGPoint(x: 504, y: 502), nowMs: 250)
        XCTAssertEqual(ctrl.mode, .tapDragArmed)
        XCTAssertTrue(ctrl.leftButtonDown)

        // Small wobble inside dragMicroSlopPx (18px) stays TapDragArmed
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 510, y: 502)], nowMs: 270)
        XCTAssertEqual(ctrl.mode, .tapDragArmed)

        // Move past 18px -> enters Dragging smoothly
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 540, y: 502)], nowMs: 300)
        XCTAssertEqual(ctrl.mode, .dragging)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 620, y: 520)], nowMs: 350)

        // Lift -> releases LeftUp only (ZERO double-click!)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 420))
        XCTAssertFalse(ctrl.leftButtonDown)
        XCTAssertEqual(host.events.filter { $0 == "L:down" }.count, 1)
        XCTAssertEqual(host.events.filter { $0 == "L:up" }.count, 1)
        XCTAssertEqual(host.events.filter { $0.hasPrefix("R:") }.count, 0)
    }

    func testTrackpadDoubleTapLongStationaryHoldReleasesSinglePress() {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        ctrl.onFirstDown(pos: CGPoint(x: 500, y: 500), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [], nowMs: 140)
        ctrl.onFirstDown(pos: CGPoint(x: 500, y: 500), nowMs: 240)

        // Held 400ms (> 260ms) without moving, then lifted -> single LeftUp only, no double-click
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 640))
        XCTAssertEqual(host.events.filter { $0 == "L:down" }.count, 1)
        XCTAssertEqual(host.events.filter { $0 == "L:up" }.count, 1)
    }

    func testTrackpadHoldArmsAt380AndRightClicksOnlyOnLift() {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()
        ctrl.onFirstDown(pos: .zero, nowMs: 100)
        XCTAssertEqual(ctrl.longPressRemainingMs(nowMs: 479), 1)
        ctrl.onLongPressTimeout()
        XCTAssertTrue(host.holdRing)
        XCTAssertEqual(ctrl.mode, .longPressed)
        XCTAssertEqual(host.buzzCount, 1)
        XCTAssertTrue(host.events.isEmpty)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 500))
        XCTAssertFalse(host.holdRing)
        XCTAssertEqual(host.events, ["rippleR", "move(0.50,0.50)", "R:down", "R:up", "relMod"])

        host.events.removeAll()
        ctrl.onFirstDown(pos: .zero, nowMs: 1000)
        ctrl.onLongPressTimeout()
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 25, y: 0)], nowMs: 1400)
        XCTAssertEqual(ctrl.mode, .trackpadMove)
        XCTAssertFalse(host.holdRing)
        ctrl.onPointerUpdate(pressed: [], nowMs: 1410)
        XCTAssertFalse(host.events.contains("R:down"))
        XCTAssertFalse(host.events.contains("L:down"))
    }

    func testSecondFingerAfterTrackpadHoldCanScrollWithoutRightClick() {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()
        ctrl.onFirstDown(pos: CGPoint(x: 500, y: 500), nowMs: 100)
        ctrl.onLongPressTimeout()
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 500, y: 500), CGPoint(x: 600, y: 500)], nowMs: 490)
        XCTAssertEqual(ctrl.mode, .twoPending)
        XCTAssertFalse(host.holdRing)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 500, y: 600), CGPoint(x: 600, y: 600)], nowMs: 540)
        XCTAssertEqual(ctrl.mode, .twoScroll)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 600))
        XCTAssertFalse(host.events.contains("R:down"))
        XCTAssertFalse(host.wheels.isEmpty)
        XCTAssertEqual(host.pinchPanCount, 0)
    }

    func testTrackpadTwoFingerTapFiresRightClick() {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        ctrl.onFirstDown(pos: CGPoint(x: 500, y: 500), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 500, y: 500), CGPoint(x: 600, y: 500)], nowMs: 110)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 180))

        XCTAssertEqual(host.events, ["rHaptic", "rippleR", "move(0.50,0.50)", "R:down", "R:up", "relMod"])
        XCTAssertTrue(host.wheels.isEmpty)
    }

    func testTrackpadTwoFingerParallelSwipeUpScrollsDown() {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController(touchSlop: 24, densityScale: 3)

        ctrl.onFirstDown(pos: CGPoint(x: 400, y: 500), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 400, y: 500), CGPoint(x: 520, y: 500)], nowMs: 110)
        XCTAssertEqual(ctrl.mode, .twoPending)

        // Parallel swipe UP by 60px (= 20dp -> -90 wheel units)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 400, y: 440), CGPoint(x: 520, y: 440)], nowMs: 140)
        XCTAssertEqual(ctrl.mode, .twoScroll)
        XCTAssertEqual(host.pinchPanCount, 0)
        XCTAssertFalse(host.wheels.isEmpty)
        XCTAssertTrue(host.wheels.allSatisfy { $0.delta < 0 && !$0.horizontal })

        // Continue swiping UP
        let prevCount = host.wheels.count
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 400, y: 380), CGPoint(x: 520, y: 380)], nowMs: 170)
        XCTAssertTrue(host.wheels.count > prevCount)
        XCTAssertTrue(host.wheels.allSatisfy { $0.delta < 0 && !$0.horizontal })

        // One finger lifts -> Done cleanly
        XCTAssertFalse(ctrl.onPointerUpdate(pressed: [CGPoint(x: 400, y: 380)], nowMs: 190))
        XCTAssertEqual(ctrl.mode, .done)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 210))
        XCTAssertEqual(host.pinchPanCount, 0)
    }

    func testTrackpadTwoFingerParallelSwipeLeftScrollsRight() {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController(touchSlop: 24, densityScale: 3)

        ctrl.onFirstDown(pos: CGPoint(x: 500, y: 400), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 500, y: 400), CGPoint(x: 500, y: 520)], nowMs: 110)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 440, y: 400), CGPoint(x: 440, y: 520)], nowMs: 140)

        XCTAssertEqual(ctrl.mode, .twoScroll)
        XCTAssertEqual(host.pinchPanCount, 0)
        XCTAssertFalse(host.wheels.isEmpty)
        XCTAssertTrue(host.wheels.allSatisfy { $0.delta > 0 && $0.horizontal })
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 180))
    }

    func testTrackpadTwoFingerPinchSpreadEntersPinchWithoutWheel() {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController(touchSlop: 24, densityScale: 3)

        ctrl.onFirstDown(pos: CGPoint(x: 400, y: 500), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 400, y: 500), CGPoint(x: 520, y: 500)], nowMs: 110)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 350, y: 500), CGPoint(x: 570, y: 500)], nowMs: 150)

        XCTAssertEqual(ctrl.mode, .twoPinchLocal)
        XCTAssertTrue(host.pinchPanCount > 0)
        XCTAssertTrue(host.wheels.isEmpty)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 200))
    }

    func testTrackpadThumbAnchoredPinchEntersPinchWithoutWheel() {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        // 1px == 1dp, touchSlop = 8dp, twoDecisionSlop = 12dp
        let ctrl = host.newController(touchSlop: 8, densityScale: 1)

        ctrl.onFirstDown(pos: CGPoint(x: 100, y: 100), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 100, y: 100), CGPoint(x: 160, y: 100)], nowMs: 110)
        XCTAssertEqual(ctrl.mode, .twoPending)

        // Finger 0 stationary (thumb), finger 1 slides out by +20dp (spanDiff = 20, moveDist = 10)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 100, y: 100), CGPoint(x: 180, y: 100)], nowMs: 150)
        XCTAssertEqual(ctrl.mode, .twoPinchLocal)
        XCTAssertTrue(host.pinchPanCount > 0)
        XCTAssertTrue(host.wheels.isEmpty)

        // Once locked into TwoPinchLocal, moving in parallel must NOT switch to TwoScroll
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 100, y: 140), CGPoint(x: 180, y: 140)], nowMs: 190)
        XCTAssertEqual(ctrl.mode, .twoPinchLocal)
        XCTAssertTrue(host.wheels.isEmpty)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 220))
    }

    func testTrackpadSloppyParallelScrollEntersScrollWithoutPinch() {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        // 1px == 1dp, touchSlop = 8dp, twoDecisionSlop = 12dp
        let ctrl = host.newController(touchSlop: 8, densityScale: 1)

        ctrl.onFirstDown(pos: CGPoint(x: 100, y: 100), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 100, y: 100), CGPoint(x: 100, y: 160)], nowMs: 110)
        XCTAssertEqual(ctrl.mode, .twoPending)

        // Sloppy parallel scroll: finger 0 moves +14dp, finger 1 moves +17dp (moveDist = 15.5, spanDiff = 3)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 100, y: 114), CGPoint(x: 100, y: 177)], nowMs: 150)
        XCTAssertEqual(ctrl.mode, .twoScroll)
        XCTAssertEqual(host.pinchPanCount, 0)
        XCTAssertFalse(host.wheels.isEmpty)
        XCTAssertTrue(host.wheels.allSatisfy { $0.delta > 0 && !$0.horizontal })

        // Once locked into TwoScroll, spreading fingers must NOT switch to pinch
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 100, y: 100), CGPoint(x: 100, y: 220)], nowMs: 190)
        XCTAssertEqual(ctrl.mode, .twoScroll)
        XCTAssertEqual(host.pinchPanCount, 0)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 220))
    }

    func testDirectTapFiresLeftClickAtPosition() {
        let host = FakeDirectHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        ctrl.onFirstDown(pos: CGPoint(x: 320, y: 440), nowMs: 100)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 160))
        XCTAssertEqual(host.events, ["rippleL", "to(320,440)", "L:down", "L:up", "relMod"])
    }

    func testDirectSwipeWithoutHoldOnlyPansAndFlingsLocally() {
        let host = FakeDirectHost()
        defer { withExtendedLifetime(host) {} }
        host.zoom = 2
        let ctrl = host.newController()
        ctrl.onFirstDown(pos: CGPoint(x: 300, y: 400), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 340, y: 400)], nowMs: 120)
        XCTAssertEqual(ctrl.mode, .pan)
        XCTAssertFalse(ctrl.leftButtonDown)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 500, y: 420)], nowMs: 180)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 220))
        XCTAssertEqual(host.pans, [CGPoint(x: 40, y: 0), CGPoint(x: 160, y: 20)])
        XCTAssertEqual(host.panFlings.count, 1)
        XCTAssertTrue(host.events.isEmpty)
    }

    func testDirectHoldArmsAt300AndCrossing10StartsAnAnchoredDrag() {
        let host = FakeDirectHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()
        let pos = CGPoint(x: 300, y: 400)
        ctrl.onFirstDown(pos: pos, nowMs: 100)
        XCTAssertEqual(ctrl.longPressRemainingMs(nowMs: 399), 1)
        ctrl.onLongPressTimeout()
        XCTAssertEqual(ctrl.mode, .hold)
        XCTAssertEqual(host.buzzCount, 1)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 309, y: 400)], nowMs: 420)
        XCTAssertFalse(ctrl.leftButtonDown)
        ctrl.onPointerUpdate(pressed: [], nowMs: 430)
        XCTAssertEqual(host.events, ["rippleR", "to(300,400)", "R:down", "R:up", "relMod"])
        host.events.removeAll()
        ctrl.onFirstDown(pos: pos, nowMs: 600)
        ctrl.onLongPressTimeout()
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 310, y: 400)], nowMs: 920)
        XCTAssertEqual(ctrl.mode, .drag)
        XCTAssertTrue(ctrl.leftButtonDown)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 340, y: 420)], nowMs: 940)
        ctrl.onPointerUpdate(pressed: [], nowMs: 960)
        XCTAssertEqual(host.events, ["to(300,400)", "L:down", "to(310,400)", "dragStart",
                                    "to(340,420)", "dragMove", "to(340,420)", "L:up", "dragEnd", "relMod"])
    }

    func testDirectTwoFingerTapFiresRightClickAtMidpoint() {
        let host = FakeDirectHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        ctrl.onFirstDown(pos: CGPoint(x: 200, y: 400), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 200, y: 400), CGPoint(x: 400, y: 400)], nowMs: 110)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 190))
        XCTAssertEqual(host.buzzCount, 1)
        XCTAssertEqual(host.events, ["rippleR", "to(300,400)", "R:down", "R:up", "relMod"])
        XCTAssertTrue(host.wheels.isEmpty)
    }

    func testDirectTwoFingerPinchPansCanvasWithoutClicking() {
        let host = FakeDirectHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        ctrl.onFirstDown(pos: CGPoint(x: 200, y: 400), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 200, y: 400), CGPoint(x: 400, y: 400)], nowMs: 110)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 150, y: 400), CGPoint(x: 450, y: 400)], nowMs: 150)
        XCTAssertEqual(ctrl.mode, .twoPinch)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 200))
        XCTAssertTrue(host.pinchPanCount > 0)
        XCTAssertTrue(host.wheels.isEmpty)
        XCTAssertTrue(host.events.isEmpty)
    }

    func testDirectTwoFingerParallelSwipeUpScrollsDownAndMovesCursorFirst() {
        let host = FakeDirectHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController(touchSlop: 24, densityScale: 3)

        ctrl.onFirstDown(pos: CGPoint(x: 200, y: 400), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 200, y: 400), CGPoint(x: 400, y: 400)], nowMs: 110)
        XCTAssertEqual(ctrl.mode, .twoPending)

        // Parallel swipe UP by 60px (= 20dp -> -90 wheel units); midpoint was (300, 400)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 200, y: 340), CGPoint(x: 400, y: 340)], nowMs: 140)
        XCTAssertEqual(ctrl.mode, .twoScroll)
        XCTAssertEqual(host.pinchPanCount, 0)
        XCTAssertFalse(host.wheels.isEmpty)
        XCTAssertTrue(host.wheels.allSatisfy { $0.delta < 0 && !$0.horizontal })
        // Cursor must be moved to initial midpoint ONCE, before the first wheel event
        XCTAssertEqual(host.events.first, "to(300,400)")
        XCTAssertTrue(host.events.dropFirst().first?.hasPrefix("wheel(-") == true)
        XCTAssertEqual(host.events.filter { $0.hasPrefix("to(") }.count, 1)
        XCTAssertEqual(host.events.filter { $0.hasPrefix("L:") || $0.hasPrefix("R:") }.count, 0)

        // One finger lifts -> transitions cleanly to Done
        XCTAssertFalse(ctrl.onPointerUpdate(pressed: [CGPoint(x: 200, y: 340)], nowMs: 170))
        XCTAssertEqual(ctrl.mode, .done)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 190))
    }

    func testDirectTwoFingerParallelSwipeLeftScrollsRight() {
        let host = FakeDirectHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController(touchSlop: 24, densityScale: 3)

        ctrl.onFirstDown(pos: CGPoint(x: 400, y: 300), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 400, y: 300), CGPoint(x: 400, y: 420)], nowMs: 110)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 340, y: 300), CGPoint(x: 340, y: 420)], nowMs: 140)

        XCTAssertEqual(ctrl.mode, .twoScroll)
        XCTAssertEqual(host.pinchPanCount, 0)
        XCTAssertFalse(host.wheels.isEmpty)
        XCTAssertTrue(host.wheels.allSatisfy { $0.delta > 0 && $0.horizontal })
        XCTAssertEqual(host.events.first, "to(400,360)")
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 180))
    }

    func testDirectThumbAnchoredPinchEntersPinchWithoutWheel() {
        let host = FakeDirectHost()
        defer { withExtendedLifetime(host) {} }
        // 1px == 1dp, touchSlop = 8dp, twoDecisionSlop = 12dp
        let ctrl = host.newController(touchSlop: 8, densityScale: 1)

        ctrl.onFirstDown(pos: CGPoint(x: 100, y: 100), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 100, y: 100), CGPoint(x: 160, y: 100)], nowMs: 110)
        XCTAssertEqual(ctrl.mode, .twoPending)

        // Finger 0 stationary (thumb), finger 1 slides out by +20dp (spanDiff = 20, moveDist = 10)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 100, y: 100), CGPoint(x: 180, y: 100)], nowMs: 150)
        XCTAssertEqual(ctrl.mode, .twoPinch)
        XCTAssertTrue(host.pinchPanCount > 0)
        XCTAssertTrue(host.wheels.isEmpty)
        XCTAssertTrue(host.events.isEmpty)

        // Once locked into TwoPinch, moving in parallel must NOT switch to TwoScroll
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 100, y: 140), CGPoint(x: 180, y: 140)], nowMs: 190)
        XCTAssertEqual(ctrl.mode, .twoPinch)
        XCTAssertTrue(host.wheels.isEmpty)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 220))
    }

    func testDirectSloppyParallelScrollEntersScrollWithoutPinch() {
        let host = FakeDirectHost()
        defer { withExtendedLifetime(host) {} }
        // 1px == 1dp, touchSlop = 8dp, twoDecisionSlop = 12dp
        let ctrl = host.newController(touchSlop: 8, densityScale: 1)

        ctrl.onFirstDown(pos: CGPoint(x: 100, y: 100), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 100, y: 100), CGPoint(x: 100, y: 160)], nowMs: 110)
        XCTAssertEqual(ctrl.mode, .twoPending)

        // Sloppy parallel scroll: finger 0 moves +14dp, finger 1 moves +17dp (moveDist = 15.5, spanDiff = 3)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 100, y: 114), CGPoint(x: 100, y: 177)], nowMs: 150)
        XCTAssertEqual(ctrl.mode, .twoScroll)
        XCTAssertEqual(host.pinchPanCount, 0)
        XCTAssertFalse(host.wheels.isEmpty)
        XCTAssertTrue(host.wheels.allSatisfy { $0.delta > 0 && !$0.horizontal })

        // Once locked into TwoScroll, spreading fingers must NOT switch to pinch
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 100, y: 100), CGPoint(x: 100, y: 220)], nowMs: 190)
        XCTAssertEqual(ctrl.mode, .twoScroll)
        XCTAssertEqual(host.pinchPanCount, 0)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 220))
    }

    // MARK: Cancellation, three-finger tap, host cursor, stale tap tokens

    func testTrackpadGestureFinallyReleasesHeldLeftDuringTapDragArmed() {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        ctrl.onFirstDown(pos: CGPoint(x: 500, y: 500), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [], nowMs: 140)
        ctrl.onFirstDown(pos: CGPoint(x: 504, y: 502), nowMs: 240)
        XCTAssertEqual(ctrl.mode, .tapDragArmed)
        XCTAssertTrue(ctrl.leftButtonDown)

        // The system cancels the touch: the held button comes up, nothing else is sent.
        ctrl.onGestureFinally()
        XCTAssertEqual(ctrl.mode, .done)
        XCTAssertFalse(ctrl.leftButtonDown)
        XCTAssertEqual(host.events, ["move(0.50,0.50)", "L:down", "L:up", "relMod"])
        XCTAssertEqual(host.events.filter { $0.hasPrefix("R:") }.count, 0)
    }

    func testTrackpadGestureFinallyReleasesHeldLeftWhileDragging() {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        ctrl.onFirstDown(pos: CGPoint(x: 500, y: 500), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [], nowMs: 140)
        ctrl.onFirstDown(pos: CGPoint(x: 504, y: 502), nowMs: 240)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 560, y: 502)], nowMs: 280)
        XCTAssertEqual(ctrl.mode, .dragging)

        ctrl.onGestureFinally()
        XCTAssertEqual(ctrl.mode, .done)
        XCTAssertFalse(ctrl.leftButtonDown)
        XCTAssertEqual(Array(host.events.suffix(2)), ["L:up", "relMod"])
        XCTAssertEqual(host.events.filter { $0 == "L:down" }.count, 1)
        XCTAssertEqual(host.events.filter { $0 == "L:up" }.count, 1)

        // A second cleanup sends nothing more.
        let count = host.events.count
        ctrl.onGestureFinally()
        XCTAssertEqual(host.events.count, count)
    }

    func testTrackpadGestureFinallyOnPlainTouchSendsNothing() {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        ctrl.onFirstDown(pos: CGPoint(x: 500, y: 500), nowMs: 100)
        ctrl.onGestureFinally()
        XCTAssertEqual(ctrl.mode, .done)
        XCTAssertTrue(host.events.isEmpty)
        XCTAssertFalse(ctrl.hasPendingTap())
    }

    func testTrackpadThreeFingerTapTogglesKeyboard() {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        let three = [CGPoint(x: 300, y: 500), CGPoint(x: 400, y: 500), CGPoint(x: 500, y: 500)]
        ctrl.onFirstDown(pos: three[0], nowMs: 100)
        ctrl.onPointerUpdate(pressed: three, nowMs: 110)
        XCTAssertEqual(ctrl.mode, .threePending)
        // Fingers lift one by one; the tap completes when the last one is up.
        XCTAssertFalse(ctrl.onPointerUpdate(pressed: Array(three.prefix(2)), nowMs: 200))
        XCTAssertFalse(ctrl.onPointerUpdate(pressed: Array(three.prefix(1)), nowMs: 230))
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 260))
        XCTAssertEqual(host.keyboardToggleCount, 1)
        XCTAssertTrue(host.events.isEmpty, "a three-finger tap clicks nothing")
        XCTAssertFalse(ctrl.hasPendingTap())
    }

    func testTrackpadSlowOrMovedThreeFingersDoNotToggleKeyboard() {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        let three = [CGPoint(x: 300, y: 500), CGPoint(x: 400, y: 500), CGPoint(x: 500, y: 500)]
        ctrl.onFirstDown(pos: three[0], nowMs: 100)
        ctrl.onPointerUpdate(pressed: three, nowMs: 110)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 110 + threeFingerTapMaxMs + 1))
        XCTAssertEqual(host.keyboardToggleCount, 0)

        ctrl.onFirstDown(pos: three[0], nowMs: 1000)
        ctrl.onPointerUpdate(pressed: three, nowMs: 1010)
        let moved = three.map { CGPoint(x: $0.x, y: $0.y + 80) }
        ctrl.onPointerUpdate(pressed: moved, nowMs: 1040)
        XCTAssertEqual(ctrl.mode, .done)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 1060))
        XCTAssertEqual(host.keyboardToggleCount, 0)
    }

    func testTrackpadFirstTapUsesVisibleHostCursorAndPreservesItsTapLocation() throws {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        host.hostCursor = CGPoint(x: 0.25, y: 0.75)
        let ctrl = host.newController()
        ctrl.onFirstDown(pos: CGPoint(x: 500, y: 500), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [], nowMs: 140)
        host.hostCursor = CGPoint(x: 0.9, y: 0.9)
        ctrl.onPendingTapTimeout(token: try XCTUnwrap(host.scheduledToken))
        XCTAssertEqual(host.events, ["rippleL", "move(0.25,0.75)", "L:down", "L:up", "relMod"])
    }

    func testTrackpadTapDragStartsAtLatestHostCursor() {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()
        ctrl.onFirstDown(pos: CGPoint(x: 500, y: 500), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [], nowMs: 140)
        host.hostCursor = CGPoint(x: 0.75, y: 0.25)
        ctrl.onFirstDown(pos: CGPoint(x: 504, y: 502), nowMs: 240)
        XCTAssertEqual(ctrl.mode, .tapDragArmed)
        XCTAssertEqual(host.events, ["move(0.75,0.25)", "L:down"])
    }

    func testTrackpadStalePendingTapTokenSendsNothing() throws {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        ctrl.onFirstDown(pos: CGPoint(x: 500, y: 500), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [], nowMs: 140)
        let token = try XCTUnwrap(host.scheduledToken)

        // A timer from another tap: ignored, the tap still waits.
        ctrl.onPendingTapTimeout(token: token &+ 1)
        XCTAssertTrue(ctrl.hasPendingTap())
        XCTAssertEqual(host.events, [])

        // The tap went out already (a far touch flushed it): its own timer fires late.
        ctrl.onFirstDown(pos: CGPoint(x: 900, y: 500), nowMs: 200)
        XCTAssertFalse(ctrl.hasPendingTap())
        let afterFlush = host.events
        ctrl.onPendingTapTimeout(token: token)
        XCTAssertEqual(host.events, afterFlush)
        XCTAssertEqual(host.events.filter { $0 == "L:down" }.count, 1)
    }

    func testTrackpadCancelledPendingTapNeverClicks() throws {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        ctrl.onFirstDown(pos: CGPoint(x: 500, y: 500), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [], nowMs: 140)
        let token = try XCTUnwrap(host.scheduledToken)
        ctrl.cancelPendingTap()
        XCTAssertNil(host.scheduledToken)
        ctrl.onPendingTapTimeout(token: token)
        XCTAssertEqual(host.events, [])
    }

    func testDirectGestureFinallyReleasesDrag() {
        let host = FakeDirectHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        ctrl.onFirstDown(pos: CGPoint(x: 300, y: 400), nowMs: 100)
        ctrl.onLongPressTimeout()
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 340, y: 400)], nowMs: 420)
        XCTAssertEqual(ctrl.mode, .drag)
        XCTAssertTrue(host.dragActive)

        ctrl.onGestureFinally()
        XCTAssertEqual(ctrl.mode, .done)
        XCTAssertFalse(ctrl.leftButtonDown)
        XCTAssertFalse(host.dragActive)
        XCTAssertEqual(Array(host.events.suffix(3)), ["L:up", "dragEnd", "relMod"])
        XCTAssertEqual(host.events.filter { $0 == "relMod" }.count, 1)

        let count = host.events.count
        ctrl.onGestureFinally()
        XCTAssertEqual(host.events.count, count)
    }

    func testDirectGestureFinallyDuringHoldSendsNoRightClick() {
        let host = FakeDirectHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        ctrl.onFirstDown(pos: CGPoint(x: 300, y: 400), nowMs: 100)
        ctrl.onLongPressTimeout()
        XCTAssertEqual(ctrl.mode, .hold)
        ctrl.onGestureFinally()
        XCTAssertEqual(ctrl.mode, .done)
        // Only the hold feedback; a cancelled hold never right-clicks.
        XCTAssertEqual(host.events, [])
    }

    func testDirectThreeFingerTapTogglesKeyboard() {
        let host = FakeDirectHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        let three = [CGPoint(x: 300, y: 500), CGPoint(x: 400, y: 500), CGPoint(x: 500, y: 500)]
        ctrl.onFirstDown(pos: three[0], nowMs: 100)
        ctrl.onPointerUpdate(pressed: Array(three.prefix(2)), nowMs: 105)
        ctrl.onPointerUpdate(pressed: three, nowMs: 110)
        XCTAssertEqual(ctrl.mode, .three)
        XCTAssertFalse(ctrl.onPointerUpdate(pressed: Array(three.prefix(1)), nowMs: 220))
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 250))
        XCTAssertEqual(host.keyboardToggleCount, 1)
        XCTAssertTrue(host.events.isEmpty, "a three-finger tap clicks nothing")

        // Held too long: no toggle.
        ctrl.onFirstDown(pos: three[0], nowMs: 1000)
        ctrl.onPointerUpdate(pressed: three, nowMs: 1010)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 1010 + threeFingerTapMaxMs + 1))
        XCTAssertEqual(host.keyboardToggleCount, 1)
    }

    func testDirectDragIntoThreeFingersReleasesButton() {
        let host = FakeDirectHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        ctrl.onFirstDown(pos: CGPoint(x: 300, y: 400), nowMs: 100)
        ctrl.onLongPressTimeout()
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 340, y: 400)], nowMs: 420)
        XCTAssertTrue(ctrl.leftButtonDown)
        let three = [CGPoint(x: 340, y: 400), CGPoint(x: 400, y: 400), CGPoint(x: 460, y: 400)]
        ctrl.onPointerUpdate(pressed: three, nowMs: 440)
        XCTAssertFalse(ctrl.leftButtonDown)
        XCTAssertEqual(host.events.filter { $0 == "L:up" }.count, 1)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 480))
        XCTAssertEqual(host.events.filter { $0 == "L:up" }.count, 1)
    }

    func testDirectDoubleTapAnchorsCoordinateAndSuppressesMicroDragJitter() {
        let host = FakeDirectHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController(touchSlop: 8, densityScale: 1)

        // Tap 1 at (300, 400)
        ctrl.onFirstDown(pos: CGPoint(x: 300, y: 400), nowMs: 100)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 150))
        XCTAssertEqual(host.events, ["rippleL", "to(300,400)", "L:down", "L:up", "relMod"])
        host.events.removeAll()

        // Tap 2 lands 120ms later with 18pt finger drift at (318, 405), plus 12pt micro-jitter (> 8pt touchSlop, < 14pt boosted slop)
        ctrl.onFirstDown(pos: CGPoint(x: 318, y: 405), nowMs: 270)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 328, y: 411)], nowMs: 290)
        XCTAssertEqual(ctrl.mode, .pending)
        XCTAssertFalse(ctrl.leftButtonDown)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 320))
        // Second click hits the exact anchored coordinate (300, 400) for a clean Windows double-click
        XCTAssertEqual(host.events, ["rippleL", "to(300,400)", "L:down", "L:up", "relMod"])
        host.events.removeAll()

        // Tap 3 lands 350ms later (within 400ms window) and still keeps the same anchor
        ctrl.onFirstDown(pos: CGPoint(x: 315, y: 408), nowMs: 670)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 710))
        XCTAssertEqual(host.events, ["rippleL", "to(300,400)", "L:down", "L:up", "relMod"])
    }

    func testDirectDoubleTapThenSwipePansFromSecondDown() {
        let host = FakeDirectHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController(touchSlop: 8, densityScale: 1)

        // Tap 1 at (300, 400)
        ctrl.onFirstDown(pos: CGPoint(x: 300, y: 400), nowMs: 100)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 140))
        host.events.removeAll()

        // Tap 2 lands at (315, 405) within double-tap window/radius, then drags past boosted slop (14pt) to (360, 420)
        ctrl.onFirstDown(pos: CGPoint(x: 315, y: 405), nowMs: 240)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 360, y: 420)], nowMs: 270)
        XCTAssertEqual(ctrl.mode, .pan)
        XCTAssertFalse(ctrl.leftButtonDown)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 310))
        XCTAssertEqual(host.pans, [CGPoint(x: 45, y: 15)])
        XCTAssertTrue(host.events.isEmpty)
    }

    func testWheelCarryThresholdAndDirectionReversal() {
        let carry = WheelCarry()
        XCTAssertEqual(carry.add(11.75), 0)
        XCTAssertEqual(carry.add(0.5), 12)
        XCTAssertEqual(carry.add(-12), 0)
        XCTAssertEqual(carry.add(-0.5), -12)
    }

    func testTwoFingerScrollFlingEmitsOnFastLiftAndSupportsStaggeredLift() {
        let host = FakeDirectHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController(touchSlop: 8, densityScale: 1)

        ctrl.onFirstDown(pos: CGPoint(x: 200, y: 400), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 200, y: 400), CGPoint(x: 300, y: 400)], nowMs: 110)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 200, y: 360), CGPoint(x: 300, y: 360)], nowMs: 130)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 200, y: 300), CGPoint(x: 300, y: 300)], nowMs: 150)
        // Finger 2 lifts first at 165ms, Finger 1 lifts 75ms later at 240ms (> 55ms from last move, < 120ms staggered window)
        XCTAssertFalse(ctrl.onPointerUpdate(pressed: [CGPoint(x: 200, y: 300)], nowMs: 165))
        XCTAssertEqual(ctrl.mode, .done)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 240))
        XCTAssertEqual(host.flings.count, 1)
        XCTAssertLessThan(host.flings[0].y, -1.0)
    }

    func testScrollDecayIntegratesVelocityUntilStopThreshold() {
        var motion = GestureDecay(velocity: -2000, stopSpeed: 40)
        let carry = WheelCarry()
        var total = 0, ticks = 0
        while let delta = motion.step(seconds: 0.016) {
            total += carry.add(delta)
            ticks += 1
            XCTAssertLessThan(ticks, 200)
        }
        XCTAssertEqual(ticks, 31)
        XCTAssertLessThanOrEqual(abs(total + 245), 12)
        XCTAssertNil(motion.step(seconds: 0.016))
    }

    func testSecondFingerAfterActiveOneFingerMoveOrDragDoesNotFireTwoFingerRightClick() {
        let host = FakeDirectHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController(touchSlop: 8, densityScale: 1)

        ctrl.onFirstDown(pos: CGPoint(x: 200, y: 400), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 260, y: 400)], nowMs: 300)
        XCTAssertEqual(ctrl.mode, .pan)
        // Second finger brushes the screen at 500ms and both lift at 560ms without scrolling
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 260, y: 400), CGPoint(x: 320, y: 400)], nowMs: 500)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 560))
        XCTAssertEqual(host.events.filter { $0.hasPrefix("R:") }.count, 0)
    }

    func testThirdFingerDuringActivePinchOrScrollDoesNotToggleKeyboard() {
        let host = FakeDirectHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController(touchSlop: 8, densityScale: 1)

        ctrl.onFirstDown(pos: CGPoint(x: 200, y: 400), nowMs: 100)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 200, y: 400), CGPoint(x: 300, y: 400)], nowMs: 110)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 200, y: 340), CGPoint(x: 300, y: 340)], nowMs: 140)
        XCTAssertEqual(ctrl.mode, .twoScroll)
        // Accidental 3rd finger touches mid-scroll and all lift quickly
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 200, y: 340), CGPoint(x: 300, y: 340), CGPoint(x: 400, y: 340)], nowMs: 160)
        XCTAssertEqual(ctrl.mode, .done)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 200))
        XCTAssertEqual(host.keyboardToggleCount, 0)
    }

    func testTrackpadTapHapticFiresOnceOnConfirmedTapAndNotOnCancelOrDrag() throws {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        // Confirmed single tap fires tap haptic once on flush.
        ctrl.onFirstDown(pos: CGPoint(x: 500, y: 500), nowMs: 100)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 140))
        XCTAssertEqual(host.tapHapticCount, 0)
        let token = try XCTUnwrap(host.scheduledToken)
        ctrl.onPendingTapTimeout(token: token)
        XCTAssertEqual(host.tapHapticCount, 1)

        // Cancelled pending tap does not fire tap haptic.
        ctrl.onFirstDown(pos: CGPoint(x: 500, y: 500), nowMs: 500)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 540))
        ctrl.cancelPendingTap()
        XCTAssertEqual(host.tapHapticCount, 1)

        // Double-tap-and-drag consumes pending tap without firing single-tap haptic.
        ctrl.onFirstDown(pos: CGPoint(x: 500, y: 500), nowMs: 900)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 940))
        ctrl.onFirstDown(pos: CGPoint(x: 504, y: 502), nowMs: 1020)
        XCTAssertEqual(ctrl.mode, .tapDragArmed)
        XCTAssertEqual(host.tapHapticCount, 1)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 540, y: 502)], nowMs: 1060)
        XCTAssertEqual(ctrl.mode, .dragging)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 1120))
        XCTAssertFalse(ctrl.leftButtonDown)
        XCTAssertEqual(host.tapDragHapticCount, 1)
        XCTAssertEqual(host.tapHapticCount, 1)
    }

    func testTrackpadSuppressedTapDoesNotRippleScheduleClickOrVibrate() throws {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()
        let pos = CGPoint(x: 500, y: 500)

        ctrl.onFirstDown(pos: pos, nowMs: 100, suppressTap: true)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 140))
        XCTAssertEqual(ctrl.mode, .done)
        XCTAssertFalse(ctrl.hasPendingTap())
        XCTAssertNil(host.scheduledToken)
        ctrl.flushPendingTap()
        XCTAssertTrue(host.events.isEmpty)
        XCTAssertEqual(host.tapHapticCount, 0)

        ctrl.onFirstDown(pos: pos, nowMs: 200)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 240))
        ctrl.onPendingTapTimeout(token: try XCTUnwrap(host.scheduledToken))
        XCTAssertEqual(host.events, ["rippleL", "move(0.50,0.50)", "L:down", "L:up", "relMod"])
        XCTAssertEqual(host.tapHapticCount, 1)
    }

    func testDirectSuppressedTapDoesNotClickRippleVibrateOrAnchorNextTap() {
        let host = FakeDirectHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        ctrl.onFirstDown(pos: CGPoint(x: 195, y: 540), nowMs: 100, suppressTap: true)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 140))
        XCTAssertEqual(ctrl.mode, .done)
        XCTAssertTrue(host.events.isEmpty)
        XCTAssertEqual(host.tapHapticCount, 0)

        ctrl.onFirstDown(pos: CGPoint(x: 195, y: 520), nowMs: 200)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 240))
        XCTAssertEqual(host.events, ["rippleL", "to(195,520)", "L:down", "L:up", "relMod"])
        XCTAssertEqual(host.tapHapticCount, 1)
    }

    func testTouchIDsNotIndicesSurviveReorderAndRejectReplacementChord() {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController(touchSlop: 8)
        func p(_ id: Int, _ x: Int, _ y: Int = 0) -> GestureContact {
            GestureContact(id: id, pos: CGPoint(x: x, y: y))
        }
        ctrl.onFirstDown(pos: .zero, nowMs: 0, id: 7)
        ctrl.update([p(7, 0), p(41, 60)], nowMs: 5)
        ctrl.update([p(41, 60, 25), p(7, 0, 25)], nowMs: 30)
        XCTAssertEqual(ctrl.mode, .twoScroll)
        XCTAssertEqual(host.wheels.count, 1)
        XCTAssertFalse(host.wheels[0].horizontal)
        ctrl.update([], nowMs: 180)
        ctrl.onFirstDown(pos: .zero, nowMs: 400, id: 7)
        ctrl.update([p(7, 0), p(41, 60), p(20, 100)], nowMs: 410)
        ctrl.update([p(7, 0), p(41, 60), p(11, 100)], nowMs: 420)
        ctrl.update([], nowMs: 450)
        XCTAssertEqual(host.keyboardToggleCount, 0)
        XCTAssertFalse(host.events.contains("R:down"))
    }

    func testEarlySmallScrollCanBecomePinchThenHandoffConsumesDeadZone() {
        let host = FakeDirectHost()
        defer { withExtendedLifetime(host) {} }
        host.zoom = 2
        let ctrl = host.newController(touchSlop: 8)
        func p(_ id: Int, _ x: Int, _ y: Int) -> GestureContact {
            GestureContact(id: id, pos: CGPoint(x: x, y: y))
        }
        ctrl.onFirstDown(pos: .zero, nowMs: 0, id: 7)
        ctrl.update([p(7, 0, 0), p(41, 60, 0)], nowMs: 10)
        ctrl.update([p(7, 0, 8), p(41, 60, 8)], nowMs: 70)
        XCTAssertEqual(ctrl.mode, .twoScroll)
        XCTAssertEqual(host.wheels.map { $0.delta }, [24])
        ctrl.update([p(41, 75, 0), p(7, -15, 0)], nowMs: 90)
        XCTAssertEqual(ctrl.mode, .twoPinch)
        XCTAssertEqual(host.pinchPanCount, 0, "conversion frame only rebases")
        ctrl.update([p(7, -19, 0), p(41, 79, 0)], nowMs: 100)
        XCTAssertEqual(host.pinchPanCount, 1)
        ctrl.update([p(41, 79, 0)], nowMs: 110)
        ctrl.update([p(41, 88, 0)], nowMs: 120)
        XCTAssertEqual(ctrl.mode, .pan)
        XCTAssertTrue(host.pans.isEmpty)
        ctrl.update([p(41, 92, 3)], nowMs: 130)
        XCTAssertEqual(host.pans, [CGPoint(x: 4, y: 3)])
        ctrl.update([p(41, 92, 3), p(50, 130, 3)], nowMs: 140)
        XCTAssertEqual(ctrl.mode, .twoPinch)
        ctrl.update([], nowMs: 160)
        XCTAssertEqual(host.pinchEnds, 1)
        XCTAssertEqual(host.wheels.count, 1)
    }

    func testStickyWheelAxisRequires28PointsOfCrossTravel() {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController(touchSlop: 8)
        func pair(_ x: Int, _ y: Int) -> [CGPoint] {
            [CGPoint(x: x, y: y), CGPoint(x: x + 100, y: y)]
        }
        ctrl.onFirstDown(pos: .zero, nowMs: 0)
        ctrl.onPointerUpdate(pressed: pair(0, 0), nowMs: 1)
        ctrl.onPointerUpdate(pressed: pair(0, 20), nowMs: 21)
        ctrl.onPointerUpdate(pressed: pair(20, 20), nowMs: 41)
        XCTAssertEqual(host.wheels.map { $0.horizontal }, [false])
        ctrl.onPointerUpdate(pressed: pair(28, 20), nowMs: 61)
        XCTAssertEqual(host.wheels.map { $0.horizontal }, [false, true])
        XCTAssertLessThan(host.wheels[1].delta, 0)
    }

    func testLetterboxNewFingerKeepsEntireDirectSequenceLocal() {
        let host = FakeDirectHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController(touchSlop: 8)
        ctrl.onFirstDown(pos: .zero, nowMs: 0, onVideo: false)
        XCTAssertNil(ctrl.longPressRemainingMs(nowMs: 0))
        ctrl.onLongPressTimeout()
        XCTAssertEqual(ctrl.mode, .pending)
        ctrl.update([], nowMs: 400)
        XCTAssertTrue(host.events.isEmpty)
        ctrl.onFirstDown(pos: .zero, nowMs: 500)
        ctrl.update([GestureContact(id: 0, pos: .zero), GestureContact(id: 1, pos: CGPoint(x: 40, y: 0))],
                    nowMs: 510, onVideo: false)
        ctrl.update([GestureContact(id: 0, pos: CGPoint(x: 0, y: 20)), GestureContact(id: 1, pos: CGPoint(x: 40, y: 20))], nowMs: 540)
        ctrl.update([], nowMs: 560)
        XCTAssertTrue(host.wheels.isEmpty)
        XCTAssertTrue(host.events.isEmpty)
        XCTAssertEqual(host.pinchPanCount, 1)
    }

    func testFinalLiftTravelCancelsDeferredClickAndSecondTapExpansion() {
        let host = FakeTrackpadHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController(touchSlop: 8)
        ctrl.onFirstDown(pos: .zero, nowMs: 20)
        ctrl.onLift(GestureContact(id: 0, pos: CGPoint(x: 9, y: 0)))
        ctrl.update([], nowMs: 60)
        XCTAssertFalse(ctrl.hasPendingTap())
        ctrl.onFirstDown(pos: .zero, nowMs: 100)
        ctrl.update([], nowMs: 120)
        ctrl.onFirstDown(pos: .zero, nowMs: 300)
        XCTAssertEqual(ctrl.mode, .tapDragArmed)
        ctrl.onLift(GestureContact(id: 0, pos: CGPoint(x: 19, y: 0)))
        ctrl.update([], nowMs: 330)
        XCTAssertEqual(host.events, ["move(0.50,0.50)", "L:down", "L:up", "relMod"])
    }

    func testNativeTapRequiresShortSingleContactTravelInScreenPoints() {
        let candidate = NativeTapCandidate(id: 7, origin: .zero, downMs: 10, imeEpoch: 4)
        XCTAssertTrue(candidate.acceptsLift(CGPoint(x: 8, y: 0), ms: 309, slop: 8))
        XCTAssertFalse(candidate.acceptsLift(.zero, ms: 310, slop: 8))
        XCTAssertFalse(candidate.acceptsLift(.zero, ms: 9, slop: 8))
        XCTAssertFalse(candidate.staysWithinSlop(CGPoint(x: 6, y: 6), slop: 8))
        XCTAssertFalse(candidate.acceptsLift(CGPoint(x: 6, y: 6), ms: 20, slop: 8))
    }

    func testNativeWireQuantizationAndHoldBoundary() throws {
        var frame = NativeTouchFrame<Int>()
        func point(_ units: CGFloat) -> CGPoint {
            NativeTouchFrame<Int>.wirePoint(CGPoint(x: units / 65535, y: 0))
        }
        let down = point(100.9)
        XCTAssertEqual((down.x * 65535).rounded(), 100)
        _ = frame.update([(3, down)], phase: .down)
        XCTAssertEqual(try XCTUnwrap(frame.update([(3, point(280.9))], phase: .move)).first?.point, down)
        XCTAssertNil(frame.finalMove([(3, point(280.9))]))
        let move = try XCTUnwrap(frame.finalMove([(3, point(281.1))]))
        XCTAssertFalse(frame.holding)
        XCTAssertEqual(move.first?.point, point(281.1))
        XCTAssertEqual(frame.update([(3, point(281.1))], phase: .up)?.first?.phase, .up)
    }

    func testMappingAdmitsVideoEdgesAndPinchKeepsAnchorAcrossImeLift() {
        let size = CGSize(width: 200, height: 200), stream = CGSize(width: 200, height: 100)
        func map(_ y: CGFloat, clamp: Bool) -> CGPoint? {
            ViewMapping.screenToStream(CGPoint(x: 200, y: y), container: size, stream: stream,
                                       scale: 1, pan: .zero, clamp: clamp)
        }
        XCTAssertNil(map(151, clamp: false))
        XCTAssertEqual(map(150, clamp: false), CGPoint(x: 1, y: 1))
        XCTAssertEqual(map(151, clamp: true), CGPoint(x: 1, y: 1))
        let anchor = CGPoint(x: 100, y: 100)
        let pan = ViewMapping.pinchPan(currentPan: .zero, scale: 2, newScale: 2,
            centroid: anchor, prevCentroid: anchor, container: size, stream: size, previousLift: -10, lift: -25)
        XCTAssertEqual(pan, CGPoint(x: 0, y: 15))
    }

    func testDirectTapHapticFiresOnceOnConfirmedTapAndNotOnDragOrHold() {
        let host = FakeDirectHost()
        defer { withExtendedLifetime(host) {} }
        let ctrl = host.newController()

        // Confirmed tap fires once.
        ctrl.onFirstDown(pos: CGPoint(x: 300, y: 400), nowMs: 100)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 140))
        XCTAssertEqual(host.tapHapticCount, 1)

        // Drag does not fire tap haptic.
        ctrl.onFirstDown(pos: CGPoint(x: 300, y: 400), nowMs: 600)
        ctrl.onPointerUpdate(pressed: [CGPoint(x: 350, y: 400)], nowMs: 630)
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 660))
        XCTAssertEqual(host.tapHapticCount, 1)

        // Long-press hold does not fire tap haptic.
        ctrl.onFirstDown(pos: CGPoint(x: 300, y: 400), nowMs: 1000)
        ctrl.onLongPressTimeout()
        XCTAssertTrue(ctrl.onPointerUpdate(pressed: [], nowMs: 1400))
        XCTAssertEqual(host.tapHapticCount, 1)
    }
}
