import Combine
import QuartzCore

/// Sends modifier transitions shared by the key bar and the hardware keyboard.
final class KeyModifiers: ObservableObject {
    @Published private var ownership = ModifierOwnership()
    weak var model: AppModel?
    /// Sends a held-back trackpad tap before changing a key bar modifier.
    var beforeChange: () -> Void = {}

    func state(_ scan: Int) -> ModifierState { ownership.latch.state(scan) }
    func isTouchHeld(_ scan: Int) -> Bool { ownership.isTouchHeld(scan) }
    var anyActive: Bool { ownership.anyActive }
    var shiftActive: Bool { ownership.shiftActive }
    func isHeld(_ scan: Int) -> Bool { ownership.isHeld(scan) }

    private var nowMs: Int64 { Int64(CACurrentMediaTime() * 1000) }
    private var isMacHost: Bool { model?.hostMac == true }

    @discardableResult
    func modifierDown(_ scan: Int) -> Int64 {
        guard model?.canSendSessionInput == true else { return ownership.latch.gestureGeneration &- 1 }
        beforeChange()
        return ownership.modifierDown(scan, nowMs: nowMs)
    }

    func modifierUp(_ scan: Int, canceled: Bool = false, gesture: Int64? = nil) {
        let events = ownership.modifierUp(
            scan,
            nowMs: nowMs,
            canceled: canceled,
            gesture: gesture,
            macHost: isMacHost
        )
        if !events.isEmpty {
            beforeChange()
            send(events)
        }
    }

    func toggle(_ scan: Int) {
        guard model?.canSendSessionInput == true else { return }
        beforeChange()
        send(ownership.toggle(scan, nowMs: nowMs, macHost: isMacHost))
    }

    /// Locks a modifier down at once (accessibility action), without the timed double tap.
    func lock(_ scan: Int) {
        guard state(scan) != .locked, model?.canSendSessionInput == true else { return }
        beforeChange()
        send(ownership.lock(scan))
    }

    func beginTouchModifier(_ scan: Int) {
        guard model?.canSendSessionInput == true else { return }
        beforeChange()
        send(ownership.beginTouchModifier(scan))
    }

    func markTouchModifiersUsed() {
        ownership.markTouchModifiersUsed()
    }

    func endTouchModifier(_ scan: Int, cancelled: Bool) {
        send(ownership.endTouchModifier(scan, cancelled: cancelled, nowMs: nowMs))
    }

    func releaseTouchModifiers() {
        send(ownership.releaseTouchModifiers())
    }

    /// Promotes any held modifier fingers into active hold-chord state before a companion action.
    func promoteHeldModifiersForChord() {
        guard model?.canSendSessionInput == true else { return }
        let events = ownership.promoteHeldModifiersForChord()
        if !events.isEmpty {
            send(events)
        }
    }

    /// Promotes held modifier fingers and presses armed one-shot modifiers onto the wire for a physical key hold.
    func latchArmedForHold() {
        guard model?.canSendSessionInput == true else { return }
        let events = ownership.latchArmedForHold()
        if !events.isEmpty {
            send(events)
        }
    }

    /// Atomically fires a single key wrapped in any armed modifiers, preserving locked and hold-chord modifiers.
    func fireKey(_ scan: Int) {
        guard let model, model.canSendSessionInput else { return }
        beforeChange()
        let plan = ownership.prepareWrap()
        send(plan.promoteEvents)
        if plan.wrapScans.isEmpty {
            model.tapKey(scan)
        } else {
            model.chord(plan.wrapScans, scan)
        }
    }

    /// Fires a shortcut chord wrapped in any armed modifiers, borrowing only modifiers not already held on the wire.
    func fireChord(_ mods: [Int], scan: Int) {
        guard let model, model.canSendSessionInput else { return }
        beforeChange()
        let plan = ownership.prepareWrap(extraMods: mods)
        send(plan.promoteEvents)
        if plan.wrapScans.isEmpty {
            model.tapKey(scan)
        } else {
            model.chord(plan.wrapScans, scan)
        }
    }

    /// Fires ASCII text as chord keys while modifiers are active, wrapping any armed modifiers.
    func fireModifierChordText(_ text: String) {
        guard let model, model.canSendSessionInput, !text.isEmpty else { return }
        beforeChange()
        let plan = ownership.prepareWrap()
        send(plan.promoteEvents)
        for m in plan.wrapScans { model.sendKey(m, down: true) }
        for ch in text {
            let s = Scan.forChar(ch)
            if s != 0 { model.tapKey(s) } else { model.sendText(String(ch)) }
        }
        for m in plan.wrapScans.reversed() { model.sendKey(m, down: false) }
    }

    /// After a key or click went out: armed modifiers disarm (and release if latched for a hold), locked ones stay.
    func releaseArmed() {
        guard anyActive else { return }
        send(ownership.releaseArmed())
    }

    func releaseAll() {
        guard anyActive else { return }
        send(ownership.releaseAll())
    }

    func setHardwareModifier(_ scan: Int, down: Bool) {
        send(ownership.setHardwareModifier(scan, down: down))
    }

    func releaseHardwareModifiers(_ scans: Set<Int>) {
        send(ownership.releaseHardwareModifiers(scans))
    }

    /// The computer already released everything (`rc_release_all`): just clear the state.
    func forget() {
        ownership.forget()
    }

    private func send(_ events: [ModifierLatch.KeyEvent]) {
        for e in events { model?.sendKey(e.scan, down: e.down) }
    }
}
