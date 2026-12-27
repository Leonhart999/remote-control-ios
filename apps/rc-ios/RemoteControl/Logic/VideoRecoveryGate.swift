/// Decoder-side recovery state. A keyframe can be accepted by the decoder queue before
/// it reaches the display queue; a display-side drop from an older chain must not undo it.
struct VideoRecoveryGate {
    private(set) var keyEpoch: UInt64 = 0
    private(set) var waitingForKeyframe = true
    private var requestedKeyframe = false
    private(set) var awaitingStreamInfo: Bool
    static let failuresBeforeNotice = 3
    var formatFailures = 0

    init(awaitingStreamInfo: Bool = false) {
        self.awaitingStreamInfo = awaitingStreamInfo
    }

    mutating func noteFormatFailure() -> Bool {
        formatFailures += 1
        return formatFailures == Self.failuresBeforeNotice
    }

    static func shouldReplaceLayer(terminal: Bool, firstFrameReported: Bool, failures: Int) -> Bool {
        terminal || (!firstFrameReported && failures >= 2)
    }

    mutating func receiveKeyframe() {
        keyEpoch &+= 1
        waitingForKeyframe = false
        requestedKeyframe = false
    }

    mutating func noteStreamInfo() -> Bool {
        awaitingStreamInfo = false
        return requestIfWaiting()
    }

    /// Consecutive delta drops share a report, but every rejected IDR consumes a recovery opportunity.
    static func shouldReportQueueDrop(key: Bool, afterDrop: Bool) -> Bool {
        key || !afterDrop
    }

    mutating func loseFrame(after epoch: UInt64? = nil, droppedKeyframe: Bool = false) -> Bool {
        guard !awaitingStreamInfo, epoch == nil || epoch == keyEpoch else { return false }
        waitingForKeyframe = true
        if droppedKeyframe { requestedKeyframe = false }
        return requestIfWaiting()
    }

    private mutating func requestIfWaiting() -> Bool {
        guard waitingForKeyframe, !requestedKeyframe else { return false }
        requestedKeyframe = true
        return true
    }
}

enum CaptureHint {
    static let locked = 3
    static let elevated = 6

    static func isBlocking(_ code: Int, hasFirstFrame: Bool) -> Bool {
        switch code {
        case 0, Self.elevated: return false
        case Self.locked: return !hasFirstFrame
        default: return true
        }
    }
}
