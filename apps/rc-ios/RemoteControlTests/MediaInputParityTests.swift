import AVFoundation
import XCTest

final class MediaInputParityTests: XCTestCase {
    func testQueueReservesOneIDRAndSignalsOrderedRecoveryWithoutRetainingDroppedFrames() {
        let queue = DispatchQueue(label: "test.rc.ingest"), gate = IngestGate()
        var events: [String] = []
        func send(_ name: String, _ key: Bool) {
            gate.submit(on: queue, token: 1, hevc: true, key: key, loss: { key in
                events.append(key ? "lost key" : "lost delta")
            }, frame: { events.append(name) })
        }
        queue.suspend()
        for n in 0..<4 { send("delta \(n)", false) }
        send("drop1", false)
        send("drop2", false)
        send("reserved", true)
        send("drop3", false)
        send("drop4", true)
        queue.resume()
        queue.sync {}
        XCTAssertEqual(events, ["delta 0", "delta 1", "delta 2", "delta 3", "lost delta", "reserved", "lost key"])
        send("after recovery", true)
        queue.sync {}
        XCTAssertEqual(events.last, "after recovery")
    }

    func testBadRecoveryKeyRequestsItsOwnReplacement() {
        var s = VideoSessionState<Int>()
        XCTAssertTrue(s.loseFrame())
        XCTAssertFalse(s.loseFrame())
        XCTAssertTrue(s.loseFrame(key: true))
        XCTAssertFalse(s.noteStreamInfo())
        s.didEnqueue()
        XCTAssertFalse(s.waitingForKeyframe)
        XCTAssertTrue(s.loseFrame())
    }

    @MainActor
    func testStaleRendererFailureDoesNotInvalidateSameTokenReplacement() {
        let p = VideoPipeline(), token: UInt64 = 33
        p.reset(sessionToken: token)
        let old = p.displayLayer
        p.recover(redialToken: token)
        let current = p.displayLayer
        XCTAssertFalse(old === current)
        let requested = expectation(description: "new stream info arms only its own session")
        p.requestKeyframe = { requested.fulfill() }
        p.onRendererReplaced = { _ in XCTFail("stale layer replaced the active renderer") }
        if #available(iOS 17.0, *) {
            NotificationCenter.default.post(name: AVSampleBufferVideoRenderer.didFailToDecodeNotification,
                                            object: old.sampleBufferRenderer)
        } else {
            NotificationCenter.default.post(name: .AVSampleBufferDisplayLayerFailedToDecode, object: old)
        }
        p.noteStreamInfo()
        wait(for: [requested], timeout: 2)
        XCTAssertTrue(current === p.displayLayer)
    }
}
