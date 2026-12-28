import Foundation

enum RendererRecovery: Equatable { case flush, replace, fallback }

/// Only decodeQueue mutates this value. A format is committed with its parameter sets,
/// never reused across codecs or after CoreMedia rejects a changed description.
struct VideoSessionState<Format> {
    var codec: Bool?
    var allowHevc = true
    var awaitingStreamInfo = false
    private(set) var waitingForKeyframe = true
    private var requested = false
    private(set) var format: Format?
    private var sets: [UInt8: [Data]] = [:]
    private(set) var formatFailures = 0
    var decodeFailures = 0
    private(set) var hasPicture = false
    private(set) var enqueued = false

    init(codec: Bool? = nil, allowHevc: Bool = true, awaitingStreamInfo: Bool = false) {
        self.codec = codec
        self.allowHevc = allowHevc
        self.awaitingStreamInfo = awaitingStreamInfo
    }

    mutating func loseFrame(key: Bool = false) -> Bool {
        waitingForKeyframe = true
        if key { requested = false }
        guard !awaitingStreamInfo, !requested else { return false }
        requested = true
        return true
    }

    mutating func backpressure(key: Bool) -> (flush: Bool, request: Bool) {
        let flush = hasPicture && !waitingForKeyframe
        return (flush, loseFrame(key: key))
    }

    mutating func noteStreamInfo() -> Bool {
        awaitingStreamInfo = false
        return waitingForKeyframe && loseFrame()
    }

    func accepts(hevc: Bool) -> Bool { !awaitingStreamInfo && (!hevc || allowHevc) }

    mutating func rendererRecovery(terminal: Bool) -> RendererRecovery {
        if !terminal && hasPicture { return .flush }
        if terminal { decodeFailures += 1 }
        return codec == true && decodeFailures == 3 ? .fallback : .replace
    }

    func resumed() -> Self {
        var next = Self(codec: codec, allowHevc: allowHevc)
        next.format = format
        next.sets = sets
        return next
    }

    mutating func didEnqueue() {
        waitingForKeyframe = false
        requested = false
        enqueued = true
    }

    mutating func didDisplay() {
        hasPicture = true
        decodeFailures = 0
    }

    mutating func updateFormat(_ incoming: [UInt8: [Data]], hevc: Bool,
                               make: ([Data], Bool) -> Format?) -> Bool {
        if format != nil && incoming.allSatisfy({ type, nals in
            let current = sets[type] ?? []
            return nals.allSatisfy { current.contains($0) }
        }) { return true }
        for (type, nals) in incoming where !nals.isEmpty {
            sets[type] = nals
        }
        let types: [UInt8] = hevc ? [32, 33, 34] : [7, 8]
        let hasAll = types.allSatisfy { !(sets[$0] ?? []).isEmpty }
        let ordered = hasAll ? types.flatMap { sets[$0] ?? [] } : []
        format = hasAll ? make(ordered, hevc) : nil
        if format != nil { formatFailures = 0; return true }
        formatFailures += 1
        return false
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
