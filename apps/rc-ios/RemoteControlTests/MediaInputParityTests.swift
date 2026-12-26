import XCTest

final class MediaInputParityTests: XCTestCase {
    func testVideoRequestsImmediatelyAgainAfterRecoveryKeyframeIsUsedUp() {
        var recovery = VideoRecoveryGate()
        XCTAssertTrue(recovery.loseFrame(now: 1))
        XCTAssertFalse(recovery.loseFrame(now: 1.01))
        XCTAssertFalse(recovery.retryIfDue(now: 2.49, interval: 1.5))
        XCTAssertTrue(recovery.retryIfDue(now: 2.5, interval: 1.5))
        recovery.acceptKeyframe()
        XCTAssertFalse(recovery.waitingForKeyframe)
        XCTAssertTrue(recovery.loseFrame(after: recovery.keyEpoch, now: 2.51))
        XCTAssertTrue(recovery.waitingForKeyframe)
    }

    func testStaleRendererLossDoesNotInvalidateNewerKeyframe() {
        var recovery = VideoRecoveryGate()
        recovery.acceptKeyframe()
        let oldEpoch = recovery.keyEpoch
        recovery.acceptKeyframe()
        XCTAssertFalse(recovery.loseFrame(after: oldEpoch, now: 1))
        XCTAssertFalse(recovery.waitingForKeyframe)
        XCTAssertFalse(recovery.retryIfDue(now: 5, interval: 1.5))
    }
}
