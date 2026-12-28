import AVFoundation
import UIKit
import VideoToolbox
import XCTest

final class MediaPipelineFixesTests: XCTestCase {
    // FFmpeg 8.0.1, color=white:s=64x64:r=1, two frames, yuv420p.
    // libx264/libx265 ultrafast, zerolatency, keyint=24:bframes=0:repeat-headers=1.
    // Omit encoder-info SEI; prepend the original PPS to the real P slice, as QSV does.
    private func fixture(_ hevc: Bool) -> (idr: Data, repeatPPS: Data) {
        let frames = hevc
            ? ("AAAAAUABDAH//wFgAAADAJAAAAMAAAMAHroCQAAAAAFCAQEBYAAAAwCQAAADAAADAB6gIIEFlukpMLwFoCAAAAMAIAAAAwAhAAAAAUQBwHGBEgAAAAEoAa3g0RZv0jNzI4uA",
               "AAAAAUQBwHGBEgAAAAECAdAJeIC3+qRR")
            : ("AAAAAWdCwAraEJsBEAAAAwAQAAADACjxImoAAAABaM4PyAAAAAFliIQ6JigACPZJycnXXXXXXXXXXXXg",
               "AAAAAWjOD8gAAAABQZogF6CM")
        return (Data(base64Encoded: frames.0)!, Data(base64Encoded: frames.1)!)
    }

    func testWarmRepeatPPSDoesNotRebuildFormatOrCountAsFailure() throws {
        for hevc in [false, true] {
            let (key, delta) = fixture(hevc)
            let full = try XCTUnwrap(AnnexB.accessUnit(key, hevc: hevc))
            let partial = try XCTUnwrap(AnnexB.accessUnit(delta, hevc: hevc))
            XCTAssertEqual(partial.sets.count, 1)
            var state = VideoSessionState<CMVideoFormatDescription>(codec: hevc)
            XCTAssertTrue(state.updateFormat(full.sets, hevc: hevc, make: VideoSample.format))
            let format = try XCTUnwrap(state.format)
            for _ in 0..<4 {
                XCTAssertTrue(state.updateFormat(partial.sets, hevc: hevc) { _, _ in
                    XCTFail("identical PPS rebuilt the format"); return nil
                })
                XCTAssertTrue(state.format === format)
                XCTAssertEqual(state.formatFailures, 0)
                XCTAssertTrue(state.allowHevc)
            }
        }
    }

    func testColdZeroSetsIncompleteSetsAndFailedFormatCreationCountIndependently() throws {
        let full = try XCTUnwrap(AnnexB.accessUnit(fixture(true).idr, hevc: true))
        var state = VideoSessionState<CMVideoFormatDescription>(codec: true)
        let candidates: [[UInt8: [Data]]] = [[:], [34: full.sets[34]!], full.sets]
        for (index, sets) in candidates.enumerated() {
            XCTAssertFalse(state.updateFormat(sets, hevc: true) { _, _ in
                XCTAssertEqual(index, 2, "only complete sets may reach CoreMedia")
                return nil // explicit format-constructor failure
            })
            XCTAssertEqual(state.formatFailures, index + 1)
        }
        XCTAssertTrue(state.updateFormat(full.sets, hevc: true, make: VideoSample.format))
        XCTAssertEqual(state.formatFailures, 0)
        XCTAssertEqual(state.resumed().decodeFailures, 0)
    }

    func testBackpressureNeverConsumesCodecFailureBudgetOrBlanksAPendingFirstPicture() {
        for shown in [false, true] {
            var s = VideoSessionState<Int>(codec: true)
            s.didEnqueue()
            if shown { s.didDisplay() }
            for i in 0..<3 {
                let drop = s.backpressure(key: false)
                XCTAssertEqual(drop.flush, shown && i == 0)
                XCTAssertEqual(drop.request, i == 0)
                XCTAssertTrue(s.waitingForKeyframe)
                XCTAssertEqual(s.formatFailures, 0)
                XCTAssertEqual(s.decodeFailures, 0)
                XCTAssertTrue(s.allowHevc)
            }
            XCTAssertTrue(s.backpressure(key: true).request, "a rejected IDR needs a replacement")
        }
    }

    func testTransientFlushKeepsDisplayedPictureAndOnlyGenuineFailuresEscalate() {
        var state = VideoSessionState<Int>(codec: true)
        XCTAssertEqual(state.rendererRecovery(terminal: false), .replace)
        XCTAssertEqual(state.decodeFailures, 0)
        XCTAssertEqual(state.rendererRecovery(terminal: true), .replace)
        state.didEnqueue()
        state.didDisplay()
        XCTAssertEqual(state.decodeFailures, 0)
        XCTAssertEqual(state.rendererRecovery(terminal: false), .flush)
        XCTAssertTrue(state.hasPicture)
        XCTAssertEqual(state.rendererRecovery(terminal: true), .replace)
        XCTAssertEqual(state.rendererRecovery(terminal: true), .replace)
        XCTAssertEqual(state.rendererRecovery(terminal: true), .fallback)
        let replacement = VideoSessionState<Int>(codec: false, allowHevc: false)
        XCTAssertEqual(replacement.decodeFailures, 0)
        XCTAssertFalse(replacement.accepts(hevc: true))
        XCTAssertTrue(replacement.accepts(hevc: false))
    }

    func testRedialDefersRequestsUntilStreamInfoAndSameStreamResumePreservesFormat() throws {
        var s = VideoSessionState<CMVideoFormatDescription>(awaitingStreamInfo: true)
        XCTAssertFalse(s.loseFrame(key: true))
        XCTAssertFalse(s.loseFrame())
        XCTAssertTrue(s.noteStreamInfo())
        XCTAssertFalse(s.noteStreamInfo())
        let unit = try XCTUnwrap(AnnexB.accessUnit(fixture(true).idr, hevc: true))
        XCTAssertTrue(s.updateFormat(unit.sets, hevc: true, make: VideoSample.format))
        s.didEnqueue()
        XCTAssertFalse(s.noteStreamInfo())
        let resumed = s.resumed()
        XCTAssertTrue(resumed.waitingForKeyframe)
        XCTAssertFalse(resumed.awaitingStreamInfo)
        XCTAssertTrue(resumed.format === s.format)
    }

    @MainActor
    func testThirdColdHEVCKeyReplacesLayerRejectsLateHEVCAndPresentsH264() throws {
        let p = VideoPipeline(), token: UInt64 = 71
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 64, height: 64))
        window.rootViewController = UIViewController()
        window.isHidden = false
        defer { window.isHidden = true }
        let view = try XCTUnwrap(window.rootViewController?.view)
        p.claimHost(view)
        p.reset(sessionToken: token)
        let before = p.displayLayer
        before.frame = view.bounds
        let fallback = expectation(description: "third cold HEVC IDR requested H.264")
        let first = expectation(description: "H.264 IDR ready on the new layer")
        var replacements = 0
        p.onRendererReplaced = { _ in replacements += 1 }
        p.onHevcFallbackNeeded = { received in XCTAssertEqual(received, token); fallback.fulfill() }
        p.onFirstFrame = { first.fulfill() }
        let (key, repeatPPS) = fixture(true)
        let au = try XCTUnwrap(AnnexB.accessUnit(key, hevc: true))
        let vcl = Data([0, 0, 0, 1]) + key.subdata(in: try XCTUnwrap(au.samples.first))
        let pps = try XCTUnwrap(AnnexB.accessUnit(repeatPPS, hevc: true)?.sets[34]?.first)
        let partial = Data([0, 0, 0, 1]) + pps + vcl
        let retries = expectation(description: "first two failures request replacement IDRs")
        retries.expectedFulfillmentCount = 2
        p.requestKeyframe = { retries.fulfill() }
        for bytes in [vcl, partial] {
            p.submit(hevc: true, key: true, width: 64, height: 64, data: bytes, sessionToken: token)
        }
        wait(for: [retries], timeout: 3)
        XCTAssertTrue(before === p.displayLayer)
        XCTAssertEqual(replacements, 0)
        p.requestKeyframe = {}
        p.submit(hevc: true, key: true, width: 64, height: 64, data: vcl, sessionToken: token)
        wait(for: [fallback], timeout: 3)
        XCTAssertFalse(before === p.displayLayer)
        let replacement = p.displayLayer
        p.submit(hevc: true, key: true, width: 64, height: 64, data: key, sessionToken: token)
        p.submit(hevc: false, key: true, width: 64, height: 64, data: fixture(false).idr, sessionToken: token)
        wait(for: [first], timeout: 5)
        XCTAssertTrue(p.displayLayer === replacement)
        XCTAssertEqual(replacements, 1)
    }

    func testH264FixtureDecodesIDRAndRepeatPPSToWhitePixels() throws { try decodePixels(false) }
    func testHEVCFixtureDecodesIDRAndRepeatPPSToWhitePixels() throws { try decodePixels(true) }

    func testMultiPpsQsvKeyframePreservesAllPpsAndDecodes() throws {
        let (key, delta) = fixture(false)
        let orig = try XCTUnwrap(AnnexB.accessUnit(key, hevc: false))
        let sps = try XCTUnwrap(orig.sets[7]?.first)
        let pps0 = try XCTUnwrap(orig.sets[8]?.first)
        let pps1 = Data([0x68, 0x53, 0x83, 0xf2]) // same PPS with pic_parameter_set_id = 1
        let idr = key.subdata(in: try XCTUnwrap(orig.samples.first))
        let multiPpsKey = Data([0, 0, 0, 1]) + sps + Data([0, 0, 0, 1]) + pps0 + Data([0, 0, 0, 1]) + pps1 + Data([0, 0, 0, 1]) + idr

        let unit = try XCTUnwrap(AnnexB.accessUnit(multiPpsKey, hevc: false))
        XCTAssertEqual(unit.sets[8], [pps0, pps1])
        var state = VideoSessionState<CMVideoFormatDescription>(codec: false)
        XCTAssertTrue(state.updateFormat(unit.sets, hevc: false, make: VideoSample.format))
        let format = try XCTUnwrap(state.format)
        let deltaUnit = try XCTUnwrap(AnnexB.accessUnit(delta, hevc: false))
        XCTAssertTrue(state.updateFormat(deltaUnit.sets, hevc: false) { _, _ in
            XCTFail("subset warm repeat PPS rebuilt the format"); return nil
        })
        XCTAssertTrue(state.format === format)

        var decoder: VTDecompressionSession?
        let attributes = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        XCTAssertEqual(VTDecompressionSessionCreate(allocator: kCFAllocatorDefault, formatDescription: format,
            decoderSpecification: nil, imageBufferAttributes: attributes as CFDictionary,
            outputCallback: nil, decompressionSessionOut: &decoder), noErr)
        let session = try XCTUnwrap(decoder)
        defer { VTDecompressionSessionInvalidate(session) }
        let sample = try XCTUnwrap(VideoSample.make(multiPpsKey, ranges: unit.samples, format: format, key: true))
        let decoded = expectation(description: "multi-PPS H.264 IDR decoded")
        XCTAssertEqual(VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [], infoFlagsOut: nil) { status, _, image, _, _ in
            XCTAssertEqual(status, noErr)
            XCTAssertNotNil(image)
            decoded.fulfill()
        }, noErr)
        wait(for: [decoded], timeout: 5)
    }

    private func decodePixels(_ hevc: Bool) throws {
        let (key, delta) = fixture(hevc)
        let keyUnit = try XCTUnwrap(AnnexB.accessUnit(key, hevc: hevc))
        var state = VideoSessionState<CMVideoFormatDescription>()
        XCTAssertTrue(state.updateFormat(keyUnit.sets, hevc: hevc, make: VideoSample.format))
        let format = try XCTUnwrap(state.format)
        XCTAssertEqual(CMVideoFormatDescriptionGetDimensions(format).width, 64)
        var decoder: VTDecompressionSession?
        let attributes = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        let created = VTDecompressionSessionCreate(allocator: kCFAllocatorDefault, formatDescription: format,
            decoderSpecification: nil, imageBufferAttributes: attributes as CFDictionary,
            outputCallback: nil, decompressionSessionOut: &decoder)
        if hevc && created == kVTCouldNotFindVideoDecoderErr { throw XCTSkip("No HEVC decoder on this runner") }
        XCTAssertEqual(created, noErr)
        let session = try XCTUnwrap(decoder)
        defer { VTDecompressionSessionInvalidate(session) }
        for (index, bytes) in [key, delta].enumerated() {
            let unit = try XCTUnwrap(AnnexB.accessUnit(bytes, hevc: hevc))
            XCTAssertTrue(state.updateFormat(unit.sets, hevc: hevc, make: VideoSample.format))
            let sample = try XCTUnwrap(VideoSample.make(bytes, ranges: unit.samples, format: format, key: index == 0))
            let block = try XCTUnwrap(CMSampleBufferGetDataBuffer(sample))
            let r = try XCTUnwrap(unit.samples.first)
            let expected = Data([0, 0, 0, UInt8(r.count)]) + bytes.subdata(in: r)
            var copied = Data(count: CMBlockBufferGetDataLength(block))
            let length = copied.count
            XCTAssertEqual(copied.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: $0.baseAddress!)
            }, noErr)
            XCTAssertEqual(copied, expected)
            let frame = expectation(description: "decoded frame \(index)")
            let result = VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [],
                infoFlagsOut: nil, outputHandler: { status, _, image, _, _ in
                    defer { frame.fulfill() }
                    XCTAssertEqual(status, noErr)
                    guard let image else { XCTFail("missing decoded pixels"); return }
                    XCTAssertEqual(CVPixelBufferGetWidth(image), 64)
                    XCTAssertEqual(CVPixelBufferGetHeight(image), 64)
                    XCTAssertEqual(CVPixelBufferGetPixelFormatType(image), kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
                    guard CVPixelBufferLockBaseAddress(image, .readOnly) == kCVReturnSuccess else {
                        XCTFail("cannot read decoded pixels"); return
                    }
                    defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
                    guard let base = CVPixelBufferGetBaseAddressOfPlane(image, 0) else { XCTFail("missing luma"); return }
                    let y = base.assumingMemoryBound(to: UInt8.self)
                    let stride = CVPixelBufferGetBytesPerRowOfPlane(image, 0)
                    for offset in [0, 32 * stride + 32, 63 * stride + 63] {
                        XCTAssertEqual(Int(y[offset]), 235, accuracy: 2)
                    }
                })
            XCTAssertEqual(result, noErr)
            wait(for: [frame], timeout: 3)
        }
    }
}
