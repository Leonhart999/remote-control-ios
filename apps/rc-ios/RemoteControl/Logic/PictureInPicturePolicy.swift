import Foundation

enum PictureInPicturePhase {
    case idle, starting, active, stopping
}

/// The engine's three-minute timeout starts when the host is actually told to pause,
/// not when a user who is still watching a live PiP window leaves the app.
struct PictureInPictureBackgroundPolicy {
    private(set) var enteredAt: Date?
    private(set) var pausedAt: Date?
    private(set) var restoring = false

    /// Returns true exactly once per trip to the background when the engine must pause.
    mutating func background(at now: Date, phase: PictureInPicturePhase) -> Bool {
        if enteredAt == nil { enteredAt = now }
        restoring = false
        guard pausedAt == nil, phase != .active else { return false }
        pausedAt = now
        return true
    }

    mutating func beginRestore() {
        guard enteredAt != nil else { return }
        restoring = true
    }

    mutating func reconcile(at now: Date, phase: PictureInPicturePhase) -> Bool {
        guard enteredAt != nil, pausedAt == nil, !restoring, phase == .idle else { return false }
        pausedAt = now
        return true
    }

    mutating func foreground(at now: Date) -> TimeInterval? {
        defer { enteredAt = nil; pausedAt = nil; restoring = false }
        return pausedAt.map { now.timeIntervalSince($0) }
    }
}
