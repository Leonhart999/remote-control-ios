import AVFoundation
import CoreMedia
import OSLog
import UIKit
import VideoToolbox

/// decodeQueue owns the bitstream, renderer operations and recovery policy. UIKit owns only
/// attachment and layout. The main queue never waits for decodeQueue.
final class VideoPipeline {
    private static let log = Logger(subsystem: "com.rc.ios", category: "VideoPipeline")
    private let decodeQueue = DispatchQueue(label: "rc.video", qos: .userInteractive)
    private let ingest = IngestGate()
    private let host: LayerHostCoordinator
    private var session: DecodeSession

    var displayLayer: AVSampleBufferDisplayLayer { host.session.layer }
    var currentHost: UIView? { host.view }
    var requestKeyframe: () -> Void = {}
    var onFirstFrame: () -> Void = {}
    var onSizeChange: (CGSize) -> Void = { _ in }
    var onRendererReplaced: (AVSampleBufferDisplayLayer) -> Void = { _ in }
    var onDecodeError: (String) -> Void = { _ in }
    var onHevcFallbackNeeded: (UInt64) -> Void = { _ in }

    static func supportsHevcDecoding() -> Bool { VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC) }

    init() {
        let initial = DecodeSession(token: 0)
        session = initial
        host = LayerHostCoordinator(initial)
        observe(initial)
    }

    func claimHost(_ view: UIView) {
        host.claim(view)
        checkFirstFrame()
    }
    func releaseHost(_ view: UIView) {
        if host.release(view) { checkFirstFrame() }
    }
    func isHost(_ view: UIView) -> Bool { host.view === view }

    func reset(sessionToken: UInt64) {
        resetOnMain(token: sessionToken, awaitingInfo: false, resume: false, request: false)
    }

    func recover(redialToken: UInt64? = nil, requestImmediately: Bool = true) {
        resetOnMain(token: redialToken ?? host.session.token, awaitingInfo: redialToken != nil,
                    resume: redialToken == nil, request: requestImmediately && redialToken == nil)
    }

    private func resetOnMain(token: UInt64, awaitingInfo: Bool, resume: Bool, request: Bool) {
        dispatchPrecondition(condition: .onQueue(.main))
        let next = DecodeSession(token: token)
        decodeQueue.async {
            if resume {
                next.state = self.session.state.resumed()
            } else {
                next.state.awaitingStreamInfo = awaitingInfo
                if self.session.token == token { next.state.allowHevc = self.session.state.allowHevc }
            }
            self.session = next
            if request { self.lost(next) }
        }
        install(next)
    }

    private func install(_ next: DecodeSession) {
        host.install(next)
        observe(next)
        onRendererReplaced(next.layer)
    }

    func noteStreamInfo() {
        let s = host.session
        decodeQueue.async {
            guard self.session === s, s.state.noteStreamInfo() else { return }
            self.publish(s, self.requestKeyframe)
        }
    }

    private func publish(_ s: DecodeSession, _ body: @escaping () -> Void) {
        DispatchQueue.main.async { if self.host.session === s { body() } }
    }

    private func lost(_ s: DecodeSession, key: Bool = false) {
        if s.state.loseFrame(key: key) { publish(s, requestKeyframe) }
    }

    func submit(hevc: Bool, key: Bool, width: Int, height: Int, data: Data, sessionToken: UInt64 = 0) {
        ingest.submit(on: decodeQueue, token: sessionToken, hevc: hevc, key: key, loss: { droppedKey in
            let s = self.session
            if s.token == sessionToken && s.state.accepts(hevc: hevc) { self.lost(s, key: droppedKey) }
        }, frame: {
            let s = self.session
            guard s.token == sessionToken, s.state.accepts(hevc: hevc) else { return }
            self.decode(s, hevc: hevc, key: key, width: width, height: height, data: data)
        })
    }

    private func decode(_ initial: DecodeSession, hevc: Bool, key: Bool, width: Int, height: Int, data: Data) {
        var s = initial
        if let codec = s.state.codec, codec != hevc {
            Self.log.info("codec switch hevc=\(hevc)")
            guard let next = replace(s, codec: hevc) else { return }
            s = next
        }
        s.state.codec = hevc
        guard key || !s.state.waitingForKeyframe else { lost(s); return }
        guard let unit = AnnexB.accessUnit(data, hevc: hevc) else {
            Self.log.error("invalid NAL header hevc=\(hevc) key=\(key)")
            lost(s, key: key)
            return
        }
        guard s.state.updateFormat(unit.sets, hevc: hevc, make: VideoSample.format),
              let format = s.state.format else {
            if key && unit.sets.isEmpty { Self.log.info("cold key without parameter sets hevc=\(hevc)") }
            Self.log.error("parameter sets rejected hevc=\(hevc) key=\(key) count=\(unit.sets.count) failures=\(s.state.formatFailures)")
            if s.state.formatFailures == 3 { notice(s, hevc: hevc, width: width, height: height) }
            if session === s { lost(s, key: key) }
            return
        }
        guard !unit.samples.isEmpty,
              let sample = VideoSample.make(data, ranges: unit.samples, format: format, key: key) else {
            lost(s, key: key)
            return
        }
        if s.requiresFlush || s.status == .failed {
            rendererFault(s, terminal: !s.requiresFlush)
            return
        }
        guard s.renderer.isReadyForMoreMediaData else {
            let drop = s.state.backpressure(key: key)
            if drop.flush { s.renderer.flush() }
            if drop.request { publish(s, requestKeyframe) }
            return
        }
        s.renderer.enqueue(sample)
        guard s.status != .failed else { rendererFault(s, terminal: !s.requiresFlush); return }
        let firstSubmission = !s.state.enqueued
        s.state.didEnqueue()
        let dims = CMVideoFormatDescriptionGetDimensions(format)
        let size = width > 0 && height > 0 ? CGSize(width: width, height: height)
            : CGSize(width: Int(dims.width), height: Int(dims.height))
        if size != s.size {
            s.size = size
            publish(s) { self.onSizeChange(size) }
        }
        if firstSubmission { probe(s) }
    }

    /// Atomic from the decoder's perspective: no sample can be enqueued between detaching
    /// the old renderer on main and acquiring the new one. External resets win by identity.
    private func replace(_ old: DecodeSession, codec: Bool?, failures: Int = 0) -> DecodeSession? {
        let next: DecodeSession? = DispatchQueue.main.sync {
            guard host.session === old else { return nil }
            let next = DecodeSession(token: old.token)
            install(next)
            return next
        }
        if let next {
            next.state = VideoSessionState(codec: codec, allowHevc: old.state.allowHevc)
            next.state.decodeFailures = failures
            session = next
        }
        return next
    }

    private func notice(_ s: DecodeSession, hevc: Bool, width: Int, height: Int) {
        if hevc {
            s.state.allowHevc = false
            Self.log.error("HEVC fallback after repeated video failure")
            _ = replace(s, codec: false)
            DispatchQueue.main.async {
                if self.host.session.token == s.token { self.onHevcFallbackNeeded(s.token) }
            }
        } else {
            let dims = width > 0 && height > 0 ? " \(width)x\(height)" : ""
            publish(s) { self.onDecodeError("本机无法解码这路视频（H.264\(dims)），请在画质里降低分辨率后重试") }
        }
    }

    private func rendererFault(_ s: DecodeSession, terminal: Bool) {
        switch s.state.rendererRecovery(terminal: terminal) {
        case .flush:
            s.renderer.flush()
            lost(s, key: true)
        case .fallback:
            notice(s, hevc: true, width: 0, height: 0)
        case .replace:
            guard let next = replace(s, codec: s.state.codec, failures: s.state.decodeFailures) else { return }
            if terminal && next.state.decodeFailures == 3 { notice(next, hevc: false, width: 0, height: 0) }
            lost(next)
        }
    }

    private func observe(_ s: DecodeSession) {
        func watch(_ name: Notification.Name, _ object: AnyObject, _ body: @escaping (DecodeSession) -> Void) {
            s.observers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: nil) { [weak self, weak s] _ in
                self?.decodeQueue.async { [weak self, weak s] in
                    guard let self, let s, self.session === s else { return }
                    body(s)
                }
            })
        }
        let failed: Notification.Name, flush: Notification.Name, source: AnyObject
        if #available(iOS 17.0, *) {
            failed = AVSampleBufferVideoRenderer.didFailToDecodeNotification
            flush = AVSampleBufferVideoRenderer.requiresFlushToResumeDecodingDidChangeNotification
            source = s.layer.sampleBufferRenderer
        } else {
            failed = .AVSampleBufferDisplayLayerFailedToDecode
            flush = .AVSampleBufferDisplayLayerRequiresFlushToResumeDecodingDidChange
            source = s.layer
        }
        watch(failed, source) { [weak self] s in self?.rendererFault(s, terminal: !s.requiresFlush) }
        watch(flush, source) { [weak self] s in if s.requiresFlush { self?.rendererFault(s, terminal: false) } }
        if #available(iOS 17.4, *) {
            watch(.AVSampleBufferDisplayLayerReadyForDisplayDidChange, s.layer) { [weak self] s in self?.probe(s, checkNow: true) }
        }
    }

    func checkFirstFrame() {
        let s = host.session
        decodeQueue.async { if self.session === s { self.probe(s, checkNow: true) } }
    }

    private func probe(_ s: DecodeSession, checkNow: Bool = false) {
        guard s.state.enqueued, !s.state.hasPicture, !s.probePending || checkNow else { return }
        if #available(iOS 17.4, *), s.layer.isReadyForDisplay {
            if DispatchQueue.main.sync(execute: { host.visible(s) }) {
                present(s)
                return
            }
        }
        guard !s.probePending else { return }
        s.probePending = true
        let delay: TimeInterval
        if #available(iOS 17.4, *) { delay = 1.5 } else { delay = 0.1 }
        decodeQueue.asyncAfter(deadline: .now() + delay) { [weak self, weak s] in
            guard let self, let s, self.session === s, !s.state.hasPicture else { return }
            s.probePending = false
            guard DispatchQueue.main.sync(execute: { self.host.visible(s) }) else {
                self.probe(s)
                return
            }
            let ready: Bool
            if #available(iOS 17.4, *) { ready = s.layer.isReadyForDisplay }
            else { ready = s.status == .rendering && !s.requiresFlush }
            if ready { self.present(s) } else { self.rendererFault(s, terminal: !s.requiresFlush) }
        }
    }

    private func present(_ s: DecodeSession) {
        s.state.didDisplay()
        Self.log.info("first frame ready hevc=\(s.state.codec == true)")
        publish(s, onFirstFrame)
    }
}

private final class DecodeSession {
    let token: UInt64
    let layer = AVSampleBufferDisplayLayer()
    var state = VideoSessionState<CMVideoFormatDescription>()
    var size = CGSize.zero
    var probePending = false
    var observers: [NSObjectProtocol] = []

    init(token: UInt64) {
        self.token = token
        layer.videoGravity = .resize
        layer.backgroundColor = UIColor.black.cgColor
    }

    var renderer: AVQueuedSampleBufferRendering {
        if #available(iOS 17.0, *) { return layer.sampleBufferRenderer }
        return layer
    }

    var status: AVQueuedSampleBufferRenderingStatus {
        if #available(iOS 17.0, *) { return layer.sampleBufferRenderer.status }
        return layer.status
    }

    var requiresFlush: Bool {
        if #available(iOS 17.0, *) { return layer.sampleBufferRenderer.requiresFlushToResumeDecoding }
        return layer.requiresFlushToResumeDecoding
    }

    deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }
}

/// Main queue only. Replace in place: overlays keep their original stacking order.
private final class LayerHostCoordinator {
    private struct WeakHost { weak var view: UIView? }

    private(set) var session: DecodeSession
    private(set) weak var view: UIView?
    private var hosts: [WeakHost] = []
    init(_ initial: DecodeSession) { session = initial }

    func visible(_ s: DecodeSession) -> Bool {
        session === s && view?.window != nil && s.layer.superlayer != nil && !s.layer.bounds.isEmpty
    }

    func install(_ next: DecodeSession) {
        let old = session.layer
        session = next
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        next.layer.frame = old.frame
        next.layer.cornerRadius = old.cornerRadius
        next.layer.cornerCurve = old.cornerCurve
        next.layer.masksToBounds = old.masksToBounds
        if let superlayer = old.superlayer {
            superlayer.replaceSublayer(old, with: next.layer)
        } else {
            view?.layer.insertSublayer(next.layer, at: 0)
        }
        CATransaction.commit()
        view?.setNeedsLayout()
    }

    func claim(_ host: UIView) {
        hosts.removeAll { $0.view == nil || $0.view === host }
        hosts.append(WeakHost(view: host))
        guard view !== host || session.layer.superlayer !== host.layer else { return }
        attach(host)
    }

    @discardableResult
    func release(_ host: UIView) -> Bool {
        hosts.removeAll { $0.view == nil || $0.view === host }
        guard view === host else { return false }
        if let fallback = hosts.last(where: { $0.view?.window != nil })?.view ?? hosts.last?.view {
            attach(fallback)
            return true
        }
        view = nil
        session.layer.removeFromSuperlayer()
        return false
    }

    private func attach(_ host: UIView) {
        view = host
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        host.layer.insertSublayer(session.layer, at: 0)
        CATransaction.commit()
        host.setNeedsLayout()
    }
}

/// Queue at most four ordinary frames and reserve a fifth slot for an IDR. Signal loss
/// at its exact FIFO position without retaining bytes for dropped frames.
final class IngestGate {
    private final class Loss {
        let token: UInt64, hevc: Bool
        var key: Bool
        init(_ token: UInt64, _ hevc: Bool, _ key: Bool) { self.token = token; self.hevc = hevc; self.key = key }
    }
    private let lock = NSLock()
    private var count = 0
    private var tail: Loss?

    func submit(on queue: DispatchQueue, token: UInt64, hevc: Bool, key: Bool,
                loss: @escaping (Bool) -> Void, frame: @escaping () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        if count < (key ? 5 : 4) {
            tail = nil
            count += 1
            queue.async {
                frame()
                self.lock.lock()
                self.count -= 1
                self.lock.unlock()
            }
        } else if let tail, tail.token == token, tail.hevc == hevc {
            tail.key = tail.key || key
        } else {
            let mark = Loss(token, hevc, key)
            tail = mark
            queue.async {
                self.lock.lock()
                if self.tail === mark { self.tail = nil }
                let key = mark.key
                self.lock.unlock()
                loss(key)
            }
        }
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
