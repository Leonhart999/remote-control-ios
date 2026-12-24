import Foundation

enum ModifierState: Equatable {
    case off
    /// Held down for the next key only.
    case armed
    /// Held down until tapped again.
    case locked
}

/// Sticky Ctrl / Alt / Shift / Win on the key bar, as on Android (FullscreenScreen.kt
/// toggleStickyModifier): one tap presses the modifier on the computer and arms it, the next key
/// releases it; a second tap within 380 ms locks it down until it is tapped again.
/// Methods return the key events to send, in order (`down` false = release).
struct ModifierLatch {
    struct KeyEvent: Equatable {
        var scan: Int
        var down: Bool
    }

    static let lockWindowMs: Int64 = 380

    private(set) var states: [Int: ModifierState] = [:]
    private var lastTapMs: [Int: Int64] = [:]

    func state(_ scan: Int) -> ModifierState { states[scan] ?? .off }

    var anyActive: Bool { states.values.contains { $0 != .off } }

    /// Either Shift (only the Mac keyboard has a right one).
    var shiftActive: Bool { state(Scan.shift) != .off || state(Scan.rightShift) != .off }

    /// Scan codes of the modifiers held now, in a stable order.
    var activeScans: [Int] {
        states.filter { $0.value != .off }.map(\.key).sorted()
    }

    /// A shortcut such as 复制 (Ctrl+C) presses its own modifier only when that modifier is not
    /// already held; otherwise the shortcut's release would lift a held Ctrl under the latch.
    func shortcutNeedsModifier(_ scan: Int) -> Bool { state(scan) == .off }

    /// What was just typed into the draft: the new text minus the old one when the old text is
    /// its prefix, else nil (an edit in the middle, a deletion, a paste that replaced text).
    static func appended(old: String, new: String) -> String? {
        guard new.count > old.count, new.hasPrefix(old) else { return nil }
        return String(new.dropFirst(old.count))
    }

    mutating func toggle(_ scan: Int, nowMs: Int64) -> [KeyEvent] {
        let prev = state(scan)
        let prevTap = lastTapMs[scan] ?? 0
        lastTapMs[scan] = nowMs
        switch prev {
        case .off:
            states[scan] = .armed
            return [KeyEvent(scan: scan, down: true)]
        case .armed:
            if nowMs - prevTap <= Self.lockWindowMs {
                states[scan] = .locked
                return []
            }
            states[scan] = .off
            return [KeyEvent(scan: scan, down: false)]
        case .locked:
            states[scan] = .off
            return [KeyEvent(scan: scan, down: false)]
        }
    }

    /// Locks a modifier down in one step (the accessibility action 锁定, where a double tap
    /// within `lockWindowMs` is not possible). Presses it first when it was up.
    mutating func lock(_ scan: Int) -> [KeyEvent] {
        let prev = state(scan)
        states[scan] = .locked
        lastTapMs[scan] = nil
        return prev == .off ? [KeyEvent(scan: scan, down: true)] : []
    }

    /// After a key went out: armed modifiers come up, locked ones stay down.
    mutating func releaseArmed() -> [KeyEvent] {
        let armed = states.filter { $0.value == .armed }.map(\.key).sorted()
        for scan in armed { states[scan] = .off }
        return armed.map { KeyEvent(scan: $0, down: false) }
    }

    /// Everything comes up (key bar closed, session left).
    mutating func releaseAll() -> [KeyEvent] {
        let held = activeScans
        for scan in held { states[scan] = .off }
        return held.map { KeyEvent(scan: $0, down: false) }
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
        latch.state(scan) != .off || isTouchHeld(scan) || hardwareHeld.contains(scan)
    }

    mutating func toggle(_ scan: Int, nowMs: Int64) -> [ModifierLatch.KeyEvent] {
        let events = latch.toggle(scan, nowMs: nowMs)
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

    mutating func releaseArmed() -> [ModifierLatch.KeyEvent] {
        markTouchModifiersUsed()
        let events = latch.releaseArmed()
        return unshared(events)
    }

    /// Closing the key bar releases its latches and touch holds, not keys still held on the hardware keyboard.
    mutating func releaseAll() -> [ModifierLatch.KeyEvent] {
        let heldBefore = Set(latch.activeScans).union(touchHeldCounts.keys)
        _ = latch.releaseAll()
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
    mutating func forget() {
        self = Self()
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
