import Foundation

enum ModifierState: Equatable {
    case off
    /// One-shot armed locally (zero wire packets until wrapped around the next key).
    case armed
    /// Held down on the wire until tapped again or cleared.
    case locked
}

/// Unified modifier state machine matching Android's `ModifierStateMachine` (`RemoteKeyboard.kt`):
/// - Short tap (< 380 ms, no companion input):
///   - Ctrl / Alt / Shift (and Mac Control): Off -> Armed (zero wire packets); Armed -> Locked
///     when tapped again within 380 ms (sends KeyDown); Armed -> Off after 380 ms (zero wire
///     packets); Locked -> Off (sends KeyUp).
///   - Win on Windows: Off -> atomic Win tap (Start Menu); Armed / Locked -> Off.
/// - Two-handed hold-to-chord: holding a modifier finger down sends KeyDown once a companion key
///   or pointer action arrives, stays held across repeated chords, and sends KeyUp on lift.
/// - Long hold (>= 380 ms) alone without companion input cancels cleanly without arming or locking.
/// - Gesture generation guard ignores stale touch-up callbacks after global release / reset.
struct ModifierLatch {
    struct KeyEvent: Equatable {
        var scan: Int
        var down: Bool
    }

    struct WrapPlan: Equatable {
        /// Held-finger modifiers promoted to wire-down (remain down until finger lifts).
        var promoteEvents: [KeyEvent]
        /// Armed (and extra chord) modifiers to press before and release in reverse after the action.
        var wrapScans: [Int]
    }

    static let lockWindowMs = Int64(MobileUiTokens.Gesture.modifierLockWindowMs)

    private(set) var states: [Int: ModifierState] = [:]
    private var pressedModifiers: [Int] = []
    private var chordActiveModifiers: Set<Int> = []
    private var wireDownModifiers: [Int] = []
    private var latchedArmedModifiers: [Int] = []
    private var downAtMs: [Int: Int64] = [:]
    private var armedAtMs: [Int: Int64] = [:]
    private(set) var gestureGeneration: Int64 = 0

    func state(_ scan: Int) -> ModifierState { states[scan] ?? .off }

    var anyActive: Bool { !pressedModifiers.isEmpty || states.values.contains { $0 != .off } }

    /// Either Shift (only the Mac keyboard has a right one).
    var shiftActive: Bool {
        state(Scan.shift) != .off
            || state(Scan.rightShift) != .off
            || pressedModifiers.contains(Scan.shift)
            || pressedModifiers.contains(Scan.rightShift)
    }

    /// Scan codes of the modifiers active now, in a stable order.
    var activeScans: [Int] {
        states.filter { $0.value != .off }.map(\.key).sorted()
    }

    /// True while this modifier is currently held down on the wire (locked or active hold-chord).
    func isWireDown(_ scan: Int) -> Bool { wireDownModifiers.contains(scan) }

    /// A shortcut such as 复制 (Ctrl+C) presses its own modifier only when that modifier is not
    /// already held down on the wire; otherwise releasing the chord would lift a locked/held Ctrl.
    func shortcutNeedsModifier(_ scan: Int) -> Bool { !wireDownModifiers.contains(scan) }

    /// What was just typed into the draft: the new text minus the old one when the old text is
    /// its prefix, else nil (an edit in the middle, a deletion, a paste that replaced text).
    static func appended(old: String, new: String) -> String? {
        guard new.count > old.count, new.hasPrefix(old) else { return nil }
        return String(new.dropFirst(old.count))
    }

    private func isStartKey(_ scan: Int, macHost: Bool) -> Bool {
        scan == Scan.win && !macHost
    }

    private mutating func ensureWireDown(_ scan: Int) -> [KeyEvent] {
        guard !wireDownModifiers.contains(scan) else { return [] }
        wireDownModifiers.append(scan)
        return [KeyEvent(scan: scan, down: true)]
    }

    private mutating func ensureWireUp(_ scan: Int) -> [KeyEvent] {
        guard let idx = wireDownModifiers.firstIndex(of: scan) else { return [] }
        wireDownModifiers.remove(at: idx)
        return [KeyEvent(scan: scan, down: false)]
    }

    private mutating func removePressed(_ scan: Int) -> Bool {
        guard let idx = pressedModifiers.firstIndex(of: scan) else { return false }
        pressedModifiers.remove(at: idx)
        return true
    }

    /// Records a modifier finger-down and returns the current gesture generation token.
    /// Sends zero wire packets until either promoted by a companion input or locked.
    mutating func modifierDown(_ scan: Int, nowMs: Int64) -> Int64 {
        if !pressedModifiers.contains(scan) { pressedModifiers.append(scan) }
        chordActiveModifiers.remove(scan)
        downAtMs[scan] = nowMs
        return gestureGeneration
    }

    /// Completes or cancels a modifier touch. Stale callbacks whose `gesture` does not match the
    /// current `gestureGeneration` are ignored without modifying state or sending packets.
    mutating func modifierUp(
        _ scan: Int,
        nowMs: Int64,
        canceled: Bool = false,
        gesture: Int64? = nil,
        macHost: Bool = false
    ) -> [KeyEvent] {
        if let gesture, gesture != gestureGeneration { return [] }
        let wasPressed = removePressed(scan)
        let downAt = downAtMs.removeValue(forKey: scan)
        if chordActiveModifiers.remove(scan) != nil {
            let events = ensureWireUp(scan)
            armedAtMs.removeValue(forKey: scan)
            states[scan] = .off
            return events
        }
        guard wasPressed && !canceled else { return [] }

        let heldMs = downAt.map { max(0, nowMs - $0) } ?? 0
        let isLongHold = heldMs >= Self.lockWindowMs
        let prev = state(scan)

        if isStartKey(scan, macHost: macHost) {
            switch prev {
            case .off:
                if !isLongHold {
                    return [KeyEvent(scan: Scan.win, down: true), KeyEvent(scan: Scan.win, down: false)]
                }
                return []
            case .armed:
                armedAtMs.removeValue(forKey: scan)
                states[scan] = .off
                return []
            case .locked:
                let events = ensureWireUp(scan)
                armedAtMs.removeValue(forKey: scan)
                states[scan] = .off
                return events
            }
        }

        switch prev {
        case .off:
            if !isLongHold {
                states[scan] = .armed
                armedAtMs[scan] = nowMs
            }
            return []
        case .armed:
            let lastArmed = armedAtMs.removeValue(forKey: scan)
            let withinWindow = !isLongHold && lastArmed != nil && (nowMs - lastArmed!) <= Self.lockWindowMs
            if withinWindow {
                states[scan] = .locked
                return ensureWireDown(scan)
            }
            states[scan] = .off
            return []
        case .locked:
            let events = ensureWireUp(scan)
            armedAtMs.removeValue(forKey: scan)
            states[scan] = .off
            return events
        }
    }

    /// Convenience instantaneous tap (down + up at `nowMs`), used by accessibility and tests.
    mutating func toggle(_ scan: Int, nowMs: Int64, macHost: Bool = false) -> [KeyEvent] {
        let gesture = modifierDown(scan, nowMs: nowMs)
        return modifierUp(scan, nowMs: nowMs, canceled: false, gesture: gesture, macHost: macHost)
    }

    /// Locks a modifier down in one step (the accessibility action 锁定, where a double tap
    /// within `lockWindowMs` is not possible). Sends KeyDown when not already wire-down.
    mutating func lock(_ scan: Int) -> [KeyEvent] {
        states[scan] = .locked
        armedAtMs.removeValue(forKey: scan)
        return ensureWireDown(scan)
    }

    /// Promotes any currently held modifier fingers into active hold-chord state and sends their
    /// KeyDown immediately before a companion key or pointer action.
    mutating func promoteHeldModifiersForChord() -> [KeyEvent] {
        var events: [KeyEvent] = []
        for scan in pressedModifiers {
            chordActiveModifiers.insert(scan)
            if states[scan] != .locked {
                states[scan] = .armed
            }
            events += ensureWireDown(scan)
        }
        return events
    }

    /// Promotes held fingers, collects armed + extra chord modifiers not already wire-down (or in
    /// `excluding`), and disarms unheld one-shot armed modifiers.
    mutating func prepareWrap(extraMods: [Int] = [], excluding: Set<Int> = []) -> WrapPlan {
        let promoted = promoteHeldModifiersForChord()
        let armedToWrap = states
            .filter {
                $0.value == .armed
                    && !wireDownModifiers.contains($0.key)
                    && !extraMods.contains($0.key)
                    && !excluding.contains($0.key)
            }
            .map(\.key)
            .sorted()
        var seen = Set(armedToWrap)
        var chordModsToWrap: [Int] = []
        for m in extraMods {
            if !wireDownModifiers.contains(m) && !excluding.contains(m) && seen.insert(m).inserted {
                chordModsToWrap.append(m)
            }
        }
        clearUnheldArmed()
        return WrapPlan(promoteEvents: promoted, wrapScans: armedToWrap + chordModsToWrap)
    }

    /// Atomically wraps a single key tap in armed (and optional extra chord) modifiers,
    /// preserving locked and hold-chord modifiers.
    mutating func wrapWithModifiers(_ scan: Int, extraMods: [Int] = [], excluding: Set<Int> = []) -> [KeyEvent] {
        let plan = prepareWrap(extraMods: extraMods, excluding: excluding)
        var events = plan.promoteEvents
        for m in plan.wrapScans { events.append(KeyEvent(scan: m, down: true)) }
        events.append(KeyEvent(scan: scan, down: true))
        events.append(KeyEvent(scan: scan, down: false))
        for m in plan.wrapScans.reversed() { events.append(KeyEvent(scan: m, down: false)) }
        return events
    }

    /// Promotes held modifier fingers and presses any unheld one-shot armed modifiers down on the
    /// wire so a physical key hold/repeat spans them until `releaseArmed()`.
    mutating func latchArmedForHold() -> [KeyEvent] {
        var events = promoteHeldModifiersForChord()
        let armedToLatch = states
            .filter { $0.value == .armed && !wireDownModifiers.contains($0.key) }
            .map(\.key)
            .sorted()
        for m in armedToLatch {
            events += ensureWireDown(m)
            if !latchedArmedModifiers.contains(m) {
                latchedArmedModifiers.append(m)
            }
        }
        return events
    }

    /// Clears one-shot armed modifiers (releasing any latched onto the wire for a physical key hold).
    mutating func releaseArmed() -> [KeyEvent] {
        var events: [KeyEvent] = []
        if !latchedArmedModifiers.isEmpty {
            for m in latchedArmedModifiers.reversed() {
                if states[m] != .locked && !chordActiveModifiers.contains(m) {
                    events += ensureWireUp(m)
                    armedAtMs.removeValue(forKey: m)
                    states[m] = .off
                }
            }
            latchedArmedModifiers.removeAll()
        }
        clearUnheldArmed()
        return events
    }

    private mutating func clearUnheldArmed() {
        for (scan, st) in states where st == .armed {
            if !chordActiveModifiers.contains(scan) && !wireDownModifiers.contains(scan) {
                armedAtMs.removeValue(forKey: scan)
                states[scan] = .off
            }
        }
    }

    /// Releases every modifier currently held on the wire and resets all UI states to Off.
    mutating func releaseAll() -> [KeyEvent] {
        let events = wireDownModifiers.map { KeyEvent(scan: $0, down: false) }
        resetAfterGlobalRelease()
        return events
    }

    /// The host already released everything (`rc_release_all`): forget locks, arms, and in-flight
    /// fingers without sending KeyUp, advancing `gestureGeneration` to ignore stale touch-ups.
    mutating func resetAfterGlobalRelease() {
        gestureGeneration &+= 1
        wireDownModifiers.removeAll()
        latchedArmedModifiers.removeAll()
        pressedModifiers.removeAll()
        chordActiveModifiers.removeAll()
        downAtMs.removeAll()
        armedAtMs.removeAll()
        for scan in states.keys {
            states[scan] = .off
        }
    }
}

/// A scan code stays down on the host until neither the key bar, an active on-screen modifier
/// touch, nor the hardware keyboard owns it. Only an unowned scan is available for a synchronous
/// shortcut chord to borrow.
struct ModifierOwnership {
    private(set) var latch = ModifierLatch()
    private var touchHeldCounts: [Int: Int] = [:]
    private var touchChordUsed: Set<Int> = []
    private var hardwareHeld: Set<Int> = []

    func isTouchHeld(_ scan: Int) -> Bool { (touchHeldCounts[scan] ?? 0) > 0 }
    var anyActive: Bool { latch.anyActive || !touchHeldCounts.isEmpty }
    var shiftActive: Bool { latch.shiftActive || isTouchHeld(Scan.shift) || isTouchHeld(Scan.rightShift) }

    func isHeld(_ scan: Int) -> Bool {
        latch.isWireDown(scan) || isTouchHeld(scan) || hardwareHeld.contains(scan)
    }

    mutating func modifierDown(_ scan: Int, nowMs: Int64) -> Int64 {
        latch.modifierDown(scan, nowMs: nowMs)
    }

    mutating func modifierUp(
        _ scan: Int,
        nowMs: Int64,
        canceled: Bool = false,
        gesture: Int64? = nil,
        macHost: Bool = false
    ) -> [ModifierLatch.KeyEvent] {
        let events = latch.modifierUp(scan, nowMs: nowMs, canceled: canceled, gesture: gesture, macHost: macHost)
        return unshared(events)
    }

    mutating func toggle(_ scan: Int, nowMs: Int64, macHost: Bool = false) -> [ModifierLatch.KeyEvent] {
        let events = latch.toggle(scan, nowMs: nowMs, macHost: macHost)
        return unshared(events)
    }

    mutating func lock(_ scan: Int) -> [ModifierLatch.KeyEvent] {
        let events = latch.lock(scan)
        return unshared(events)
    }

    mutating func beginTouchModifier(_ scan: Int) -> [ModifierLatch.KeyEvent] {
        let wasHeld = isHeld(scan)
        touchHeldCounts[scan, default: 0] += 1
        return wasHeld ? [] : [.init(scan: scan, down: true)]
    }

    /// Records that a companion ordinary key was pressed while touch-held modifiers were down,
    /// so lifting those modifiers ends the live chord instead of arming them.
    mutating func markTouchModifiersUsed() {
        for scan in touchHeldCounts.keys {
            touchChordUsed.insert(scan)
        }
    }

    mutating func endTouchModifier(_ scan: Int, cancelled: Bool, nowMs: Int64) -> [ModifierLatch.KeyEvent] {
        guard let count = touchHeldCounts[scan], count > 0 else { return [] }
        let wasHeld = isHeld(scan)
        if count > 1 {
            touchHeldCounts[scan] = count - 1
            return []
        }
        touchHeldCounts.removeValue(forKey: scan)
        let usedAsChord = touchChordUsed.remove(scan) != nil
        if !cancelled && !usedAsChord {
            _ = latch.toggle(scan, nowMs: nowMs)
        }
        return wasHeld && !isHeld(scan) ? [.init(scan: scan, down: false)] : []
    }

    mutating func releaseTouchModifiers() -> [ModifierLatch.KeyEvent] {
        guard !touchHeldCounts.isEmpty else { return [] }
        let scans = touchHeldCounts.keys.sorted()
        touchHeldCounts.removeAll()
        touchChordUsed.removeAll()
        return scans
            .filter { !isHeld($0) }
            .map { ModifierLatch.KeyEvent(scan: $0, down: false) }
    }

    mutating func promoteHeldModifiersForChord() -> [ModifierLatch.KeyEvent] {
        let events = latch.promoteHeldModifiersForChord()
        return unshared(events)
    }

    mutating func latchArmedForHold() -> [ModifierLatch.KeyEvent] {
        let events = latch.latchArmedForHold()
        return unshared(events)
    }

    mutating func prepareWrap(extraMods: [Int] = []) -> ModifierLatch.WrapPlan {
        let excluded = hardwareHeld.union(touchHeldCounts.keys)
        let plan = latch.prepareWrap(extraMods: extraMods, excluding: excluded)
        return ModifierLatch.WrapPlan(
            promoteEvents: unshared(plan.promoteEvents),
            wrapScans: plan.wrapScans
        )
    }

    mutating func releaseArmed() -> [ModifierLatch.KeyEvent] {
        markTouchModifiersUsed()
        let events = latch.releaseArmed()
        return unshared(events)
    }

    /// Closing the key bar releases its latches and touch holds, not keys still held on the hardware keyboard.
    mutating func releaseAll() -> [ModifierLatch.KeyEvent] {
        let latchWireDown = latch.releaseAll().map(\.scan)
        let heldBefore = Set(latchWireDown).union(touchHeldCounts.keys)
        touchHeldCounts.removeAll()
        touchChordUsed.removeAll()
        return heldBefore.sorted()
            .filter { !hardwareHeld.contains($0) }
            .map { ModifierLatch.KeyEvent(scan: $0, down: false) }
    }

    mutating func setHardwareModifier(_ scan: Int, down: Bool) -> [ModifierLatch.KeyEvent] {
        let wasHeld = isHeld(scan)
        if down {
            hardwareHeld.insert(scan)
        } else {
            hardwareHeld.remove(scan)
        }
        return wasHeld == isHeld(scan) ? [] : [.init(scan: scan, down: down)]
    }

    mutating func releaseHardwareModifiers(_ scans: Set<Int>) -> [ModifierLatch.KeyEvent] {
        var events: [ModifierLatch.KeyEvent] = []
        for scan in hardwareHeld.intersection(scans).sorted() {
            events += setHardwareModifier(scan, down: false)
        }
        return events
    }

    /// The host has already released everything, so there are no key events to send.
    /// Advances gesture generation so stale touch-up callbacks cannot clobber a newer press.
    mutating func forget() {
        latch.resetAfterGlobalRelease()
        touchHeldCounts.removeAll()
        touchChordUsed.removeAll()
        hardwareHeld.removeAll()
    }

    private func unshared(_ events: [ModifierLatch.KeyEvent]) -> [ModifierLatch.KeyEvent] {
        events.filter { !hardwareHeld.contains($0.scan) && !isTouchHeld($0.scan) }
    }
}

/// Ref-counted hold state for non-modifier keys on the on-screen PC/Mac keyboard.
/// Armed modifiers stay down while any ordinary key is held and release once the last one lifts;
/// CapsLock (0x3A) holds cleanly without consuming armed modifiers.
struct PcKeyboardHold {
    static let capsLockScan = 0x3A

    struct DownResult: Equatable {
        var events: [ModifierLatch.KeyEvent]
        var startedHold: Bool
        var marksModifierChord: Bool
    }

    struct UpResult: Equatable {
        var events: [ModifierLatch.KeyEvent]
        var endedHold: Bool
        var releaseArmedModifiers: Bool
    }

    private(set) var heldCounts: [Int: Int] = [:]
    private var pendingArmedRelease = false

    func isHeld(_ scan: Int) -> Bool { (heldCounts[scan] ?? 0) > 0 }

    var heldScans: Set<Int> { Set(heldCounts.keys) }

    var hasHeldOrdinaryKey: Bool {
        heldCounts.keys.contains { $0 != Self.capsLockScan }
    }

    mutating func keyDown(_ scan: Int) -> DownResult {
        let count = heldCounts[scan, default: 0]
        heldCounts[scan] = count + 1
        let isOrdinary = scan != Self.capsLockScan
        if isOrdinary { pendingArmedRelease = true }
        let started = count == 0
        return DownResult(
            events: started ? [.init(scan: scan, down: true)] : [],
            startedHold: started,
            marksModifierChord: isOrdinary
        )
    }

    func repeatTick(_ scan: Int) -> [ModifierLatch.KeyEvent] {
        isHeld(scan) ? [.init(scan: scan, down: true)] : []
    }

    mutating func keyUp(_ scan: Int) -> UpResult {
        guard let count = heldCounts[scan], count > 0 else {
            return UpResult(events: [], endedHold: false, releaseArmedModifiers: false)
        }
        if count > 1 {
            heldCounts[scan] = count - 1
            return UpResult(events: [], endedHold: false, releaseArmedModifiers: false)
        }
        heldCounts.removeValue(forKey: scan)
        let shouldReleaseArmed = scan != Self.capsLockScan && pendingArmedRelease && !hasHeldOrdinaryKey
        if shouldReleaseArmed { pendingArmedRelease = false }
        return UpResult(
            events: [.init(scan: scan, down: false)],
            endedHold: true,
            releaseArmedModifiers: shouldReleaseArmed
        )
    }

    mutating func releaseAll() -> UpResult {
        let scans = heldCounts.keys.sorted()
        let shouldReleaseArmed = pendingArmedRelease
        heldCounts.removeAll()
        pendingArmedRelease = false
        return UpResult(
            events: scans.map { .init(scan: $0, down: false) },
            endedHold: !scans.isEmpty,
            releaseArmedModifiers: shouldReleaseArmed
        )
    }

    mutating func forget() {
        heldCounts.removeAll()
        pendingArmedRelease = false
    }
}
