import Combine
import QuartzCore

enum ModifierState: Equatable {
    case off
    /// One-shot armed locally (zero wire packets until wrapped around the next key).
    case armed
    /// Held down on the wire until tapped again or cleared.
    case locked
}

/// Sends modifier transitions shared by the key bar, on-screen PC keyboard, and hardware keyboard.
/// Core tap/arm/lock/hold-chord state is driven by Rust's `modifier_setup` / `modifier_action` RPCs;
/// UI state (`states`) is read directly from Rust's `states:{ctrl,alt,shift,meta}` responses.
final class KeyModifiers: ObservableObject {
    @Published private var states: [Int: ModifierState] = [:]
    @Published private var touchHeldCounts: [Int: Int] = [:]
    private var touchChordUsed: Set<Int> = []
    private var hardwareHeld: Set<Int> = []
    private var wireDownModifiers: Set<Int> = []
    private var pressedModifiers: Set<Int> = []
    private var configuredToken: UInt64 = 0
    private var configuredMacHost = false
    private var localGeneration: Int64 = 0

    weak var model: AppModel?
    /// Sends a held-back trackpad tap before changing a key bar modifier.
    var beforeChange: () -> Void = {}

    func state(_ scan: Int) -> ModifierState { states[Self.canonicalScan(scan)] ?? .off }
    func isTouchHeld(_ scan: Int) -> Bool { (touchHeldCounts[scan] ?? 0) > 0 }
    var anyActive: Bool {
        !pressedModifiers.isEmpty || !touchHeldCounts.isEmpty || states.values.contains { $0 != .off }
    }
    var shiftActive: Bool {
        state(Scan.shift) != .off
            || pressedModifiers.contains(Scan.shift)
            || pressedModifiers.contains(Scan.rightShift)
            || isTouchHeld(Scan.shift)
            || isTouchHeld(Scan.rightShift)
    }
    func isHeld(_ scan: Int) -> Bool {
        wireDownModifiers.contains(scan) || isTouchHeld(scan) || hardwareHeld.contains(scan)
    }

    private var isMacHost: Bool { model?.hostMac == true }
    private var sessionToken: UInt64 { model?.sessionGeneration ?? 0 }

    private static func rustKey(_ scan: Int) -> String? {
        switch scan {
        case Scan.ctrl, 0xE01D: return "ctrl"
        case Scan.alt, 0xE038: return "alt"
        case Scan.shift, Scan.rightShift: return "shift"
        case Scan.win, 0xE05C: return "meta"
        default: return nil
        }
    }

    private static func scanForRustKey(_ key: String) -> Int? {
        switch key {
        case "ctrl": return Scan.ctrl
        case "alt": return Scan.alt
        case "shift": return Scan.shift
        case "meta": return Scan.win
        default: return nil
        }
    }

    private static func canonicalScan(_ scan: Int) -> Int {
        rustKey(scan).flatMap(scanForRustKey) ?? scan
    }

    private static func stateFromRust(_ raw: String) -> ModifierState {
        switch raw {
        case "armed": return .armed
        case "locked": return .locked
        default: return .off
        }
    }

    private func ensureConfigured() {
        let token = sessionToken
        guard token != 0 else { return }
        let mac = isMacHost
        guard configuredToken != token || configuredMacHost != mac else { return }
        guard let reply = RcBridge.shared.modifierSetup(
            sessionToken: token,
            lockWindowMs: UInt64(MobileUiTokens.gestureModifierLockWindowMs),
            metaTapsStart: !mac
        ) else { return }
        configuredToken = token
        configuredMacHost = mac
        applyRustReply(reply)
    }

    @discardableResult
    func modifierDown(_ scan: Int) -> Int64 {
        guard model?.canSendSessionInput == true, let key = Self.rustKey(scan) else {
            return localGeneration &- 1
        }
        beforeChange()
        ensureConfigured()
        pressedModifiers.insert(scan)
        let reply = RcBridge.shared.modifierPress(sessionToken: sessionToken, key: key)
        applyRustReply(reply)
        if let gesture = reply?.gesture {
            return Int64(bitPattern: gesture)
        }
        return localGeneration
    }

    func modifierUp(_ scan: Int, canceled: Bool = false, gesture: Int64? = nil) {
        pressedModifiers.remove(scan)
        guard let key = Self.rustKey(scan), sessionToken != 0 else { return }
        ensureConfigured()
        let g = UInt64(bitPattern: gesture ?? localGeneration)
        let reply = RcBridge.shared.modifierRelease(
            sessionToken: sessionToken,
            key: key,
            gesture: g,
            cancelled: canceled
        )
        applyRustReply(reply, beforeEdges: true)
    }

    func toggle(_ scan: Int) {
        guard model?.canSendSessionInput == true else { return }
        let g = modifierDown(scan)
        modifierUp(scan, canceled: false, gesture: g)
    }

    /// Locks a modifier down at once (accessibility action), without the timed double tap.
    func lock(_ scan: Int) {
        guard state(scan) != .locked, model?.canSendSessionInput == true, let key = Self.rustKey(scan) else { return }
        beforeChange()
        ensureConfigured()
        applyRustReply(RcBridge.shared.modifierLock(sessionToken: sessionToken, key: key))
    }

    func beginTouchModifier(_ scan: Int) {
        guard model?.canSendSessionInput == true else { return }
        beforeChange()
        let wasHeld = isHeld(scan)
        touchHeldCounts[scan, default: 0] += 1
        if !wasHeld { model?.sendKey(scan, down: true) }
    }

    func markTouchModifiersUsed() {
        for scan in touchHeldCounts.keys { touchChordUsed.insert(scan) }
    }

    func endTouchModifier(_ scan: Int, cancelled: Bool) {
        guard let count = touchHeldCounts[scan], count > 0 else { return }
        let wasHeld = isHeld(scan)
        if count > 1 {
            touchHeldCounts[scan] = count - 1
            return
        }
        touchHeldCounts.removeValue(forKey: scan)
        let usedAsChord = touchChordUsed.remove(scan) != nil
        if !cancelled && !usedAsChord {
            toggle(scan)
        }
        if wasHeld && !isHeld(scan) {
            model?.sendKey(scan, down: false)
        }
    }

    func releaseTouchModifiers() {
        guard !touchHeldCounts.isEmpty else { return }
        let scans = touchHeldCounts.keys.sorted()
        touchHeldCounts.removeAll()
        touchChordUsed.removeAll()
        for scan in scans where !isHeld(scan) {
            model?.sendKey(scan, down: false)
        }
    }

    func promoteHeldModifiersForChord() {
        guard model?.canSendSessionInput == true, sessionToken != 0 else { return }
        ensureConfigured()
        applyRustReply(RcBridge.shared.modifierBeginChord(sessionToken: sessionToken, consumeOneShots: false))
    }

    func latchArmedForHold() {
        promoteHeldModifiersForChord()
    }

    /// Atomically fires a single key wrapped in any armed modifiers, preserving locked and hold-chord modifiers.
    func fireKey(_ scan: Int) {
        guard let model, model.canSendSessionInput else { return }
        beforeChange()
        ensureConfigured()
        applyRustReply(RcBridge.shared.modifierBeginChord(sessionToken: sessionToken, consumeOneShots: true))
        model.tapKey(scan)
        applyRustReply(RcBridge.shared.modifierEndChord(sessionToken: sessionToken))
    }

    /// Fires a shortcut chord wrapped in any armed modifiers, borrowing only modifiers not already held on the wire.
    func fireChord(_ mods: [Int], scan: Int) {
        guard let model, model.canSendSessionInput else { return }
        beforeChange()
        ensureConfigured()
        applyRustReply(RcBridge.shared.modifierBeginChord(sessionToken: sessionToken, consumeOneShots: true))
        let borrowed = mods.filter { !isHeld($0) }
        if borrowed.isEmpty {
            model.tapKey(scan)
        } else {
            model.chord(borrowed, scan)
        }
        applyRustReply(RcBridge.shared.modifierEndChord(sessionToken: sessionToken))
    }

    /// Fires ASCII text as chord keys while modifiers are active, wrapping any armed modifiers.
    func fireModifierChordText(_ text: String) {
        guard let model, model.canSendSessionInput, !text.isEmpty else { return }
        beforeChange()
        ensureConfigured()
        applyRustReply(RcBridge.shared.modifierBeginChord(sessionToken: sessionToken, consumeOneShots: true))
        for ch in text {
            let s = Scan.forChar(ch)
            if s != 0 { model.tapKey(s) } else { model.sendText(String(ch)) }
        }
        applyRustReply(RcBridge.shared.modifierEndChord(sessionToken: sessionToken))
    }

    /// Disarm unused one-shots without releasing held or locked modifiers.
    func releaseArmed() {
        guard anyActive else { return }
        markTouchModifiersUsed()
        if sessionToken != 0 {
            ensureConfigured()
            applyRustReply(RcBridge.shared.modifierReleaseArmed(sessionToken: sessionToken))
        }
    }

    func releaseAll() {
        guard anyActive else { return }
        if sessionToken != 0 {
            ensureConfigured()
            applyRustReply(RcBridge.shared.modifierReleaseAll(sessionToken: sessionToken))
        } else {
            states.removeAll()
        }
        pressedModifiers.removeAll()
        let touchScans = touchHeldCounts.keys.sorted()
        touchHeldCounts.removeAll()
        touchChordUsed.removeAll()
        for scan in touchScans where !isHeld(scan) {
            model?.sendKey(scan, down: false)
        }
    }

    func setHardwareModifier(_ scan: Int, down: Bool) {
        let wasHeld = isHeld(scan)
        if down { hardwareHeld.insert(scan) } else { hardwareHeld.remove(scan) }
        if wasHeld != isHeld(scan) { model?.sendKey(scan, down: down) }
    }

    func releaseHardwareModifiers(_ scans: Set<Int>) {
        for scan in hardwareHeld.intersection(scans).sorted() {
            setHardwareModifier(scan, down: false)
        }
    }

    /// The computer already released everything (`rc_release_all`): just clear the state.
    func forget() {
        localGeneration &+= 1
        configuredToken = 0
        wireDownModifiers.removeAll()
        touchHeldCounts.removeAll()
        touchChordUsed.removeAll()
        hardwareHeld.removeAll()
        pressedModifiers.removeAll()
        states.removeAll()
    }

    private func applyRustReply(_ reply: RcBridge.ModifierReply?, beforeEdges: Bool = false) {
        guard let reply else { return }
        if beforeEdges && !reply.edges.isEmpty {
            beforeChange()
        }
        applyRustEdges(reply.edges)
        if let rawStates = reply.states {
            var next: [Int: ModifierState] = [:]
            for (key, value) in rawStates {
                guard let scan = Self.scanForRustKey(key) else { continue }
                next[scan] = Self.stateFromRust(value)
            }
            states = next
        }
    }

    private func applyRustEdges(_ edges: [(String, Bool)]) {
        for (key, down) in edges {
            guard let scan = Self.scanForRustKey(key) else { continue }
            if down { wireDownModifiers.insert(scan) } else { wireDownModifiers.remove(scan) }
            // Rust may send the down directly for a pointer chord. Only other owners mask its edge.
            if !isTouchHeld(scan) && !hardwareHeld.contains(scan) {
                model?.sendKey(scan, down: down)
            }
        }
    }
}
