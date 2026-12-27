import AVFoundation
import CoreMedia
import OSLog
import UIKit
import VideoToolbox

/// Hardware decode and display of the host's H.264 / HEVC stream. AVSampleBufferDisplayLayer
/// runs VideoToolbox internally; every frame is marked "display immediately" so nothing is
/// buffered for smooth playback, which keeps latency at one decode.
final class VideoPipeline {
    private static let log = Logger(subsystem: "com.rc.ios", category: "VideoPipeline")
    private(set) var displayLayer = VideoPipeline.makeDisplayLayer()

    /// Asks the host for a new keyframe (set by the bridge).
    var requestKeyframe: () -> Void = {}
    /// Main queue: the first picture of a session is on screen.
    var onFirstFrame: () -> Void = {}
    /// Main queue: the picture size in pixels changed.
    var onSizeChange: (CGSize) -> Void = { _ in }
    /// Main queue: the renderer instance changed after a terminal decode failure.
    var onRendererReplaced: (AVSampleBufferDisplayLayer) -> Void = { _ in }
    /// Main queue: the stream keeps failing to decode (message for the user).
    var onDecodeError: (String) -> Void = { _ in }
    /// Main queue: HEVC decoding failed on this session; ask the host to fall back to H.264.
    var onHevcFallbackNeeded: (UInt64) -> Void = { _ in }

    /// Checks whether this device supports hardware HEVC decoding via VideoToolbox.
    static func supportsHevcDecoding() -> Bool {
        VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC)
    }

    /// The UIKit view currently owning `displayLayer` (main queue only). Only this view may
    /// attach or position the layer, preventing fading-out views from stealing it during transitions.
    private(set) weak var currentHost: UIView?

    /// Limit queued input across parsing and the main queue. Leave one extra slot for a
    /// recovery keyframe rather than accumulating latency during a stall.
    private static let maxInFlight = 4

    private let queue = DispatchQueue(label: "rc.video", qos: .userInteractive)
    // Decoder state (used only on `queue`).
    private var format: CMVideoFormatDescription?
    private var formatHevc = false
    private var formatSets: [Data] = []
    private var decodeRecovery = VideoRecoveryGate()
    private var decodeGeneration: UInt64 = 0
    private var decodeSessionEpoch: UInt64 = 0
    // Shared by callback, decoder and main queues.
    private let inFlightLock = NSLock()
    private var activeSessionToken: UInt64 = 0
    private var sessionResetEpoch: UInt64 = 0
    // Refuse input while the session token has switched but the main-queue reset is pending.
    private var sessionResetPending = false
    private var inFlight = 0
    private var lastSubmissionDropped = false
    // Layer state (used only on the main queue, along with `displayLayer` itself).
    private var observers: [NSObjectProtocol] = []
    private var mainGeneration: UInt64 = 0
    private var mainWaitingForKey = true
    private var mainFirstFrameReported = false
    private var mainFirstFramePending = false
    private var mainPresentationEpoch: UInt64 = 0
    private var mainKeyEpoch: UInt64 = 0
    private var mainBackpressureEpoch: UInt64 = .max
    private var mainLastSize = CGSize.zero
    private var mainDecodeFailures = 0
    private var decodeErrorShown = false
    private var mainSessionToken: UInt64 = 0
    private var mainLastHevc: Bool?
    private var hevcFallbackReported = false

    init() {
        observeDisplayLayer()
    }

    private static func makeDisplayLayer() -> AVSampleBufferDisplayLayer {
        let layer = AVSampleBufferDisplayLayer()
        layer.videoGravity = .resize
        layer.backgroundColor = UIColor.black.cgColor
        return layer
    }

    private var rendererStatus: AVQueuedSampleBufferRenderingStatus {
        if #available(iOS 17.0, *) {
            return displayLayer.sampleBufferRenderer.status
        }
        return displayLayer.status
    }

    private var hasPresentationTarget: Bool {
        displayLayer.superlayer != nil && currentHost?.window != nil && !displayLayer.bounds.isEmpty
    }

    private func logRendererIssue(_ site: String, notification: Notification? = nil) {
        let rendererError: Error?
        if #available(iOS 17.0, *) {
            rendererError = displayLayer.sampleBufferRenderer.error
        } else {
            rendererError = displayLayer.error
        }
        let error = notification?.userInfo?.values.compactMap { $0 as? NSError }.first ?? (rendererError as NSError?)
        let detail = error.map { "\($0.domain):\($0.code)" } ?? "none"
        let bounds = NSCoder.string(for: displayLayer.bounds)
        let codec = self.mainLastHevc.map { $0 ? "HEVC" : "H264" } ?? "none"
        Self.log.error("\(site, privacy: .public) codec=\(codec, privacy: .public) status=\(self.rendererStatus.rawValue) superlayer=\(self.displayLayer.superlayer != nil) window=\(self.currentHost?.window != nil) bounds=\(bounds, privacy: .public) error=\(detail, privacy: .public)")
    }

    private var requiresFlushToResumeDecoding: Bool {
        if #available(iOS 17.0, *) {
            return displayLayer.sampleBufferRenderer.requiresFlushToResumeDecoding
        }
        return displayLayer.requiresFlushToResumeDecoding
    }

    private var isReadyForMoreMediaData: Bool {
        if #available(iOS 17.0, *) {
            return displayLayer.sampleBufferRenderer.isReadyForMoreMediaData
        }
        return displayLayer.isReadyForMoreMediaData
    }

    private func enqueueSample(_ sample: CMSampleBuffer) {
        if #available(iOS 17.0, *) {
            displayLayer.sampleBufferRenderer.enqueue(sample)
        } else {
            displayLayer.enqueue(sample)
        }
    }

    private func flushRenderer(removeImage: Bool) {
        if #available(iOS 17.0, *) {
            displayLayer.sampleBufferRenderer.flush(removingDisplayedImage: removeImage, completionHandler: nil)
        } else if removeImage {
            displayLayer.flushAndRemoveImage()
        } else {
            displayLayer.flush()
        }
    }

    private func observeDisplayLayer() {
        let center = NotificationCenter.default
        if #available(iOS 17.0, *) {
            let renderer = displayLayer.sampleBufferRenderer
            observers.append(center.addObserver(
                forName: AVSampleBufferVideoRenderer.didFailToDecodeNotification, object: renderer, queue: .main
            ) { [weak self] notification in
                guard let self, notification.object as AnyObject? === self.displayLayer.sampleBufferRenderer else { return }
                self.logRendererIssue("decode notification", notification: notification)
                self.restartFromKeyframe(countFailure: true)
            })
            observers.append(center.addObserver(
                forName: AVSampleBufferVideoRenderer.requiresFlushToResumeDecodingDidChangeNotification,
                object: renderer, queue: .main
            ) { [weak self] notification in
                guard let self, notification.object as AnyObject? === self.displayLayer.sampleBufferRenderer,
                      self.requiresFlushToResumeDecoding else { return }
                self.restartFromKeyframe(countFailure: false)
            })
        } else {
            observers.append(center.addObserver(
                forName: .AVSampleBufferDisplayLayerFailedToDecode, object: displayLayer, queue: .main
            ) { [weak self] notification in
                guard let self, notification.object as AnyObject? === self.displayLayer else { return }
                self.logRendererIssue("decode notification", notification: notification)
                self.restartFromKeyframe(countFailure: true)
            })
            observers.append(center.addObserver(
                forName: .AVSampleBufferDisplayLayerRequiresFlushToResumeDecodingDidChange,
                object: displayLayer, queue: .main
            ) { [weak self] notification in
                guard let self, notification.object as AnyObject? === self.displayLayer,
                      self.requiresFlushToResumeDecoding else { return }
                self.restartFromKeyframe(countFailure: false)
            })
        }
        if #available(iOS 17.4, *) {
            observers.append(center.addObserver(
                forName: .AVSampleBufferDisplayLayerReadyForDisplayDidChange,
                object: displayLayer, queue: .main
            ) { [weak self] notification in
                guard let self, notification.object as AnyObject? === self.displayLayer,
                      self.displayLayer.isReadyForDisplay else { return }
                self.reportFirstFrame()
            })
        }
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    /// Hands `displayLayer` ownership to `host` on the main queue.
    func claimHost(_ host: UIView) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard currentHost !== host else { return }
        currentHost = host
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if displayLayer.superlayer !== host.layer {
            host.layer.insertSublayer(displayLayer, at: 0)
        }
        CATransaction.commit()
        host.setNeedsLayout()
    }

    /// Releases `displayLayer` only if `host` is still the active owner.
    func releaseHost(_ host: UIView) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard currentHost === host else { return }
        currentHost = nil
        if displayLayer.superlayer === host.layer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            displayLayer.removeFromSuperlayer()
            CATransaction.commit()
        }
    }

    func isHost(_ host: UIView) -> Bool {
        currentHost === host
    }

    private func onMain(_ body: @escaping () -> Void) {
        if Thread.isMainThread {
            body()
        } else {
            DispatchQueue.main.async(execute: body)
        }
    }

    /// New session: forget the old stream's format and wait for a keyframe.
    func reset(sessionToken: UInt64, replaceRenderer: Bool = false, awaitingStreamInfo: Bool = false) {
        inFlightLock.lock()
        activeSessionToken = sessionToken
        sessionResetEpoch &+= 1
        let sessionEpoch = sessionResetEpoch
        sessionResetPending = true
        inFlightLock.unlock()

        onMain {
            guard self.isCurrentSession(sessionEpoch) else { return }
            self.mainGeneration &+= 1
            let gen = self.mainGeneration
            self.mainFirstFrameReported = false
            self.mainKeyEpoch = 0
            self.mainBackpressureEpoch = .max
            self.mainLastSize = .zero
            self.mainDecodeFailures = 0
            self.decodeErrorShown = false
            self.mainSessionToken = sessionToken
            self.mainLastHevc = nil
            self.hevcFallbackReported = false
            if replaceRenderer {
                // isReadyForDisplay may still describe the old image during an asynchronous flush.
                self.invalidateFirstFrameCheck()
                self.replaceDisplayLayer()
                self.mainWaitingForKey = true
            } else {
                self.flushForRecovery()
            }
            self.postDecodeReset(sessionEpoch: sessionEpoch) {
                self.decodeGeneration = gen
                self.decodeSessionEpoch = sessionEpoch
                self.format = nil
                self.formatSets = []
                self.formatHevc = false
                self.decodeRecovery = VideoRecoveryGate(awaitingStreamInfo: awaitingStreamInfo)
            }
        }
    }

    /// Arms recovery even if stream metadata arrives but its initial IDR does not.
    func noteStreamInfo() {
        onMain { [weak self] in
            guard let self else { return }
            let generation = self.mainGeneration
            self.queue.async { [weak self] in
                guard let self, self.decodeGeneration == generation,
                      self.isCurrentSession(self.decodeSessionEpoch),
                      self.decodeRecovery.noteStreamInfo() else { return }
                self.requestKeyframe()
            }
        }
    }

    /// Resume the same stream after backgrounding, or forget the old stream on redial.
    func recover(redialToken: UInt64? = nil, requestImmediately: Bool = true) {
        if let redialToken {
            // Redials reuse the bridge token, but must invalidate queued frames and layer readiness.
            reset(sessionToken: redialToken, replaceRenderer: true, awaitingStreamInfo: true)
            return
        }
        onMain {
            self.mainGeneration &+= 1
            let gen = self.mainGeneration
            self.mainFirstFrameReported = false
            self.mainKeyEpoch = 0
            self.mainBackpressureEpoch = .max
            self.mainDecodeFailures = 0
            self.decodeErrorShown = false
            self.flushForRecovery()
            self.postDecodeReset {
                self.decodeGeneration = gen
                // Same-stream recovery must never re-arm awaitingStreamInfo: an Info callback
                // may have already arrived before a foreground transition.
                self.decodeRecovery = VideoRecoveryGate(awaitingStreamInfo: false)
                if requestImmediately { self.waitForKeyframe() }
            }
        }
    }

    private func postDecodeReset(sessionEpoch: UInt64? = nil, _ reset: @escaping () -> Void) {
        inFlightLock.lock()
        defer { inFlightLock.unlock() }
        if let sessionEpoch {
            guard sessionEpoch == sessionResetEpoch else { return }
            sessionResetPending = false
        }
        lastSubmissionDropped = false
        queue.async { reset() }
    }

    private func isCurrentSession(_ epoch: UInt64) -> Bool {
        inFlightLock.lock()
        defer { inFlightLock.unlock() }
        return epoch == sessionResetEpoch
    }

    func submit(hevc: Bool, key: Bool, width: Int, height: Int, data: Data, sessionToken: UInt64 = 0) {
        inFlightLock.lock()
        defer { inFlightLock.unlock() }
        guard sessionToken == activeSessionToken, !sessionResetPending else { return }
        let sessionEpoch = sessionResetEpoch
        let limit = Self.maxInFlight + (key ? 1 : 0)
        if inFlight >= limit {
            // Post the break in input order. Collapse consecutive rejections, not rejections on
            // either side of an accepted keyframe (that keyframe can itself be used up).
            if !lastSubmissionDropped {
                lastSubmissionDropped = true
                queue.async { [weak self] in
                    guard let self, self.isCurrentSession(sessionEpoch) else { return }
                    self.waitForKeyframe()
                }
            }
            return
        }
        lastSubmissionDropped = false
        inFlight += 1
        queue.async { self.decode(hevc: hevc, key: key, width: width, height: height, data: data, sessionEpoch: sessionEpoch) }
    }

    private func decode(hevc: Bool, key: Bool, width: Int, height: Int, data: Data, sessionEpoch: UInt64) {
        var handedToMain = false
        defer { if !handedToMain { finishSample() } }
        guard isCurrentSession(sessionEpoch), !decodeRecovery.awaitingStreamInfo else { return }
        if key {
            // The requested IDR arrived. If parsing rejects it, request its replacement immediately.
            decodeRecovery.receiveKeyframe()
        } else if decodeRecovery.waitingForKeyframe {
            waitForKeyframe()
            return
        }

        let ranges = AnnexB.nalRanges(data)
        var sets = [Data]()
        var sampleRanges = [Range<Int>]()
        for r in ranges {
            let first = data.startIndex + r.lowerBound
            let type = AnnexB.nalType(data[first], hevc: hevc)
            if AnnexB.isParameterSet(type, hevc: hevc) {
                sets.append(data.subdata(in: first..<(data.startIndex + r.upperBound)))
            } else if !AnnexB.isDelimiter(type, hevc: hevc) {
                sampleRanges.append(r)
            }
        }
        if !sets.isEmpty {
            guard let sets = AnnexB.orderedParameterSets(sets, hevc: hevc) else {
                noteFormatFailure(hevc: hevc, width: width, height: height)
                waitForKeyframe()
                return
            }
            if sets != formatSets || hevc != formatHevc || format == nil {
                updateFormat(sets, hevc: hevc, width: width, height: height)
            }
        }
        guard let format, formatHevc == hevc, !sampleRanges.isEmpty,
              let sample = Self.makeSample(data, ranges: sampleRanges, format: format, key: key) else {
            waitForKeyframe()
            return
        }

        let dims = CMVideoFormatDescriptionGetDimensions(format)
        let size = width > 0 && height > 0
            ? CGSize(width: width, height: height)
            : CGSize(width: Int(dims.width), height: Int(dims.height))
        let gen = decodeGeneration
        let epoch = decodeRecovery.keyEpoch
        handedToMain = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            defer { self.finishSample() }
            self.enqueueOnMain(sample: sample, hevc: hevc, key: key, size: size, generation: gen, epoch: epoch)
        }
    }

    private func updateFormat(_ sets: [Data], hevc: Bool, width: Int, height: Int) {
        if let f = Self.makeFormat(sets, hevc: hevc) {
            format = f
            formatSets = sets
            formatHevc = hevc
            decodeRecovery.formatFailures = 0
        } else {
            noteFormatFailure(hevc: hevc, width: width, height: height)
        }
    }

    private func noteFormatFailure(hevc: Bool, width: Int, height: Int) {
        // Neither incomplete nor invalid parameter sets may reuse the previous format.
        format = nil
        formatSets = []
        guard decodeRecovery.noteFormatFailure() else { return }
        let message = Self.decodeErrorText(hevc: hevc, width: width, height: height)
        let gen = decodeGeneration
        DispatchQueue.main.async { [weak self] in
            guard let self, self.mainGeneration == gen else { return }
            if hevc && self.reportHevcFallbackIfNeeded() {
                return
            }
            self.reportDecodeError(message)
        }
    }

    /// Enqueues onto `displayLayer` strictly on the main queue so layer rendering never races
    /// with UIKit / CoreAnimation layer tree moves between hub and fullscreen.
    private func enqueueOnMain(sample: CMSampleBuffer, hevc: Bool, key: Bool, size: CGSize, generation: UInt64, epoch: UInt64) {
        guard generation == mainGeneration else { return }
        let codecChanged = mainLastHevc != nil && mainLastHevc != hevc
        mainLastHevc = hevc
        if codecChanged {
            invalidateFirstFrameCheck()
            flushRenderer(removeImage: !mainFirstFrameReported)
        }
        if rendererStatus == .failed || requiresFlushToResumeDecoding {
            if rendererStatus == .failed { logRendererIssue("failed before enqueue") }
            recoverLayerForKeyframe(removeImage: !mainFirstFrameReported)
        }
        if !key && mainWaitingForKey {
            notifyDecoderOfLoss(generation: generation, epoch: epoch)
            return
        }
        if !isReadyForMoreMediaData {
            // The renderer's own queue can fill independently of the Swift queue.
            // Count at most one failure per keyframe epoch before first picture so repeated
            // backpressure cannot reset the readiness probe forever without replacing the layer.
            if !mainFirstFrameReported && hasPresentationTarget && mainBackpressureEpoch != mainKeyEpoch {
                mainBackpressureEpoch = mainKeyEpoch
                noteMainDecodeFailure()
            }
            recoverLayerForKeyframe(removeImage: !mainFirstFrameReported)
            if !key {
                notifyDecoderOfLoss(generation: generation, epoch: epoch)
                return
            }
        }
        if key { mainKeyEpoch = epoch }
        enqueueSample(sample)
        if rendererStatus == .failed {
            logRendererIssue("failed after enqueue")
            noteMainDecodeFailure()
            recoverLayerForKeyframe(removeImage: !mainFirstFrameReported)
            notifyDecoderOfLoss(generation: generation, epoch: epoch)
            return
        }
        mainWaitingForKey = false

        if size != mainLastSize {
            mainLastSize = size
            onSizeChange(size)
        }
        checkFirstFrame()
    }

    /// Called after enqueue and by both hosts after layout. A detached or zero-sized
    /// layer may still have a queued sample; only a visible stall counts as a failure.
    func checkFirstFrame() {
        guard !mainWaitingForKey, !mainFirstFrameReported, !mainFirstFramePending else { return }
        let delay: TimeInterval
        if #available(iOS 17.4, *) {
            if displayLayer.isReadyForDisplay {
                mainFirstFramePending = true
                let presentation = mainPresentationEpoch
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.mainFirstFramePending, self.mainPresentationEpoch == presentation else { return }
                    self.reportFirstFrame()
                }
                return
            }
            delay = 1.5
        } else {
            delay = 0.1
        }
        guard hasPresentationTarget else { return }
        mainFirstFramePending = true
        let presentation = mainPresentationEpoch
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.mainFirstFramePending, self.mainPresentationEpoch == presentation else { return }
            self.mainFirstFramePending = false
            if #available(iOS 17.4, *) {
                if self.displayLayer.isReadyForDisplay { self.reportFirstFrame(); return }
                guard self.hasPresentationTarget else { return }
                self.logRendererIssue("display readiness timeout")
            } else {
                if self.rendererStatus == .rendering && !self.requiresFlushToResumeDecoding { self.reportFirstFrame(); return }
                guard self.hasPresentationTarget else { return }
                self.logRendererIssue("legacy renderer status timeout")
            }
            self.restartFromKeyframe(countFailure: true)
        }
    }

    private func reportFirstFrame() {
        guard !mainWaitingForKey, !mainFirstFrameReported else { return }
        mainFirstFramePending = false
        mainFirstFrameReported = true
        mainDecodeFailures = 0
        onFirstFrame()
    }

    private func invalidateFirstFrameCheck() {
        mainPresentationEpoch &+= 1
        mainFirstFramePending = false
    }

    private func flushForRecovery() {
        recoverLayerForKeyframe(removeImage: true)
    }

    private func recoverLayerForKeyframe(removeImage: Bool) {
        invalidateFirstFrameCheck()
        // A silent pre-picture stall can survive a flush even without a .failed status.
        if VideoRecoveryGate.shouldReplaceLayer(
            terminal: rendererStatus == .failed && !requiresFlushToResumeDecoding,
            firstFrameReported: mainFirstFrameReported, failures: mainDecodeFailures
        ) {
            replaceDisplayLayer()
        } else {
            flushRenderer(removeImage: removeImage)
        }
        mainWaitingForKey = true
    }

    private func replaceDisplayLayer() {
        dispatchPrecondition(condition: .onQueue(.main))
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        let oldLayer = displayLayer
        let newLayer = Self.makeDisplayLayer()
        newLayer.frame = oldLayer.frame
        newLayer.cornerRadius = oldLayer.cornerRadius
        displayLayer = newLayer
        observeDisplayLayer()
        onRendererReplaced(newLayer)
        if let host = currentHost {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            host.layer.insertSublayer(newLayer, at: 0)
            oldLayer.removeFromSuperlayer()
            CATransaction.commit()
            host.setNeedsLayout()
        } else {
            oldLayer.removeFromSuperlayer()
        }
        mainFirstFrameReported = false
    }

    /// Main queue dropped or lost a frame. Ignore the report if a newer keyframe is in flight.
    private func notifyDecoderOfLoss(generation: UInt64, epoch: UInt64) {
        queue.async { [weak self] in
            guard let self, self.decodeGeneration == generation else { return }
            self.waitForKeyframe(after: epoch)
        }
    }

    private func restartFromKeyframe(countFailure: Bool) {
        if countFailure { noteMainDecodeFailure() }
        recoverLayerForKeyframe(removeImage: !mainFirstFrameReported)
        notifyDecoderOfLoss(generation: mainGeneration, epoch: mainKeyEpoch)
    }

    private func noteMainDecodeFailure() {
        mainDecodeFailures += 1
        if mainLastHevc == true && mainDecodeFailures >= VideoRecoveryGate.failuresBeforeNotice {
            if reportHevcFallbackIfNeeded() { return }
        }
        if mainDecodeFailures == VideoRecoveryGate.failuresBeforeNotice {
            reportDecodeError("视频解码失败，正在重试。如果画面一直出不来，请在画质里降低分辨率")
        }
    }

    @discardableResult
    private func reportHevcFallbackIfNeeded() -> Bool {
        guard !hevcFallbackReported else { return false }
        hevcFallbackReported = true
        mainDecodeFailures = 0
        decodeErrorShown = false
        invalidateFirstFrameCheck()
        flushRenderer(removeImage: !mainFirstFrameReported)
        mainWaitingForKey = true
        onHevcFallbackNeeded(mainSessionToken)
        return true
    }

    private func reportDecodeError(_ message: String) {
        guard !decodeErrorShown else { return }
        decodeErrorShown = true
        onDecodeError(message)
    }

    private static func decodeErrorText(hevc: Bool, width: Int, height: Int) -> String {
        let codec = hevc ? "HEVC" : "H.264"
        let dims = width > 0 && height > 0 ? " \(width)x\(height)" : ""
        return "本机无法解码这路视频（\(codec)\(dims)），请在画质里降低分辨率后重试"
    }

    private func finishSample() {
        inFlightLock.lock()
        inFlight -= 1
        inFlightLock.unlock()
    }

    private func waitForKeyframe(after epoch: UInt64? = nil) {
        guard isCurrentSession(decodeSessionEpoch) else { return }
        if decodeRecovery.loseFrame(after: epoch) {
            requestKeyframe()
        }
    }

    private static func makeFormat(_ sets: [Data], hevc: Bool) -> CMVideoFormatDescription? {
        // VideoToolbox needs stable pointers to every set for the duration of the call.
        let buffers = sets.map { d -> UnsafeMutableBufferPointer<UInt8> in
            let b = UnsafeMutableBufferPointer<UInt8>.allocate(capacity: d.count)
            _ = b.initialize(from: d)
            return b
        }
        defer { buffers.forEach { $0.deallocate() } }
        let pointers = buffers.map { UnsafePointer($0.baseAddress!) }
        let sizes = buffers.map { $0.count }
        var out: CMFormatDescription?
        let status: OSStatus
        if hevc {
            status = CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                allocator: kCFAllocatorDefault,
                parameterSetCount: pointers.count,
                parameterSetPointers: pointers,
                parameterSetSizes: sizes,
                nalUnitHeaderLength: 4,
                extensions: nil,
                formatDescriptionOut: &out
            )
        } else {
            status = CMVideoFormatDescriptionCreateFromH264ParameterSets(
                allocator: kCFAllocatorDefault,
                parameterSetCount: pointers.count,
                parameterSetPointers: pointers,
                parameterSetSizes: sizes,
                nalUnitHeaderLength: 4,
                formatDescriptionOut: &out
            )
        }
        guard status == noErr else {
            log.error("CMVideoFormatDescriptionCreateFromParameterSets codec=\(hevc ? "HEVC" : "H264", privacy: .public) OSStatus=\(status)")
            return nil
        }
        return out
    }

    private static func makeSample(_ data: Data, ranges: [Range<Int>], format: CMVideoFormatDescription, key: Bool) -> CMSampleBuffer? {
        var size = 0
        for r in ranges {
            guard UInt32(exactly: r.count) != nil, size <= Int.max - 4 - r.count else { return nil }
            size += 4 + r.count
        }
        var block: CMBlockBuffer?
        let blockStatus = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: size,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: size,
            flags: kCMBlockBufferAssureMemoryNowFlag,
            blockBufferOut: &block
        )
        guard blockStatus == kCMBlockBufferNoErr, let block else {
            log.error("CMBlockBufferCreateWithMemoryBlock OSStatus=\(blockStatus)")
            return nil
        }
        let copied = data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> OSStatus in
            // makeSample is called only with at least one nonempty NAL range in data.
            let base = raw.baseAddress!
            var offset = 0
            for r in ranges {
                var length = UInt32(r.count).bigEndian
                let header = withUnsafeBytes(of: &length) {
                    CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: offset, dataLength: 4)
                }
                guard header == noErr else { return header }
                let payload = CMBlockBufferReplaceDataBytes(with: base.advanced(by: r.lowerBound), blockBuffer: block,
                                                            offsetIntoDestination: offset + 4, dataLength: r.count)
                guard payload == noErr else { return payload }
                offset += 4 + r.count
            }
            return noErr
        }
        guard copied == noErr else {
            log.error("CMBlockBufferReplaceDataBytes OSStatus=\(copied)")
            return nil
        }

        var sample: CMSampleBuffer?
        let sampleStatus = CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: block,
            formatDescription: format,
            sampleCount: 1,
            sampleTimingEntryCount: 0,
            sampleTimingArray: nil,
            sampleSizeEntryCount: 1,
            sampleSizeArray: &size,
            sampleBufferOut: &sample
        )
        guard sampleStatus == noErr, let sample else {
            log.error("CMSampleBufferCreateReady OSStatus=\(sampleStatus)")
            return nil
        }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
            if !key {
                CFDictionarySetValue(
                    dict,
                    Unmanaged.passUnretained(kCMSampleAttachmentKey_NotSync).toOpaque(),
                    Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
                )
            }
        }
        return sample
    }
}

/// A host cursor image ready for a CALayer.
struct CursorGlyph {
    let image: CGImage
    let width: Int
    let height: Int
    /// Size the host draws the cursor at, in host pixels (the bitmap is smaller on high-DPI monitors).
    let displayWidth: Int
    let displayHeight: Int
    /// Hot spot in bitmap pixels.
    let hotX: Int
    let hotY: Int

    /// `rgba` is premultiplied RGBA8888 from the engine; copied here. A display size of 0 means
    /// the bitmap size.
    static func make(
        width: Int,
        height: Int,
        displayWidth: Int,
        displayHeight: Int,
        hotX: Int,
        hotY: Int,
        rgba: UnsafePointer<UInt8>?,
        len: Int
    ) -> CursorGlyph? {
        guard width > 0, height > 0, let rgba, len >= width * height * 4 else { return nil }
        let data = Data(bytes: rgba, count: width * height * 4) as CFData
        guard let provider = CGDataProvider(data: data),
              let image = CGImage(
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: width * 4,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: true,
                  intent: .defaultIntent
              ) else { return nil }
        return CursorGlyph(
            image: image,
            width: width,
            height: height,
            displayWidth: displayWidth > 0 ? displayWidth : width,
            displayHeight: displayHeight > 0 ? displayHeight : height,
            hotX: min(max(hotX, 0), width - 1),
            hotY: min(max(hotY, 0), height - 1)
        )
    }
}
