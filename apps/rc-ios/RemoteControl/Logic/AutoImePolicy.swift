import Foundation

/// Pure state tracker for remote Auto-IME tap probes (`Msg::ImeTapUp` / `Msg::ImeProbe`
/// paired with `on_ime_target`). Zero is reserved for resetting state on takeover.
struct AutoImePolicy: Equatable {
    static let replyTimeoutMs: Int64 = 1000

    enum Action: Equatable {
        case none
        case openKeyboard
        case closeKeyboard
    }

    private(set) var interaction: UInt64 = 1
    private(set) var lastSentSeq: UInt32 = 0
    private(set) var activeField: UInt32 = 0
    private(set) var dismissedField: UInt32 = 0
    private var pendingSeq: UInt32?
    private var pendingSentMs: Int64?

    mutating func invalidate() {
        interaction &+= 1
        pendingSeq = nil
        pendingSentMs = nil
    }

    mutating func nextSequence(nowMs: Int64? = nil) -> UInt32 {
        lastSentSeq = lastSentSeq == UInt32.max ? 1 : lastSentSeq + 1
        pendingSeq = lastSentSeq
        pendingSentMs = nowMs
        return lastSentSeq
    }

    /// User hid the IME or started using the keyboard bar. It is no longer ours.
    mutating func markManualDismiss() {
        invalidate()
        if activeField != 0 {
            dismissedField = activeField
        }
        activeField = 0
    }

    mutating func reset(clearDismissed: Bool = true) {
        invalidate()
        if clearDismissed {
            dismissedField = 0
        }
        activeField = 0
    }

    /// Evaluates an `on_ime_target(seq, field)` reply from the host.
    /// - `(0, 0)` clears tracked field state without forcing UI open.
    /// - Stale or expired replies (`seq != lastSentSeq`, already consumed, or outside `replyTimeoutMs`) are ignored.
    /// - Nonzero `field` (unless matching `dismissedField`) requests opening the system keyboard; `0` requests closing an auto-opened one.
    mutating func onTarget(seq: UInt32, field: UInt32, enabled: Bool, nowMs: Int64? = nil) -> Action {
        if seq == 0 && field == 0 {
            invalidate()
            dismissedField = 0
            activeField = 0
            return .none
        }
        guard enabled, seq != 0, seq == lastSentSeq else { return .none }
        if let pending = pendingSeq {
            guard pending == seq else { return .none }
            let sentMs = pendingSentMs
            pendingSeq = nil
            pendingSentMs = nil
            if let nowMs, let sentMs {
                let elapsed = nowMs - sentMs
                guard elapsed >= 0 && elapsed <= Self.replyTimeoutMs else { return .none }
            }
        }
        let wasActive = activeField != 0
        if field == 0 {
            dismissedField = 0
            activeField = 0
            return wasActive ? .closeKeyboard : .none
        }
        if field == dismissedField {
            return .none
        }
        dismissedField = 0
        activeField = field
        return .openKeyboard
    }
}
