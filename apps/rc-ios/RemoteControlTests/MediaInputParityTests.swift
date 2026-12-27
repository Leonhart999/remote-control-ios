import XCTest

final class MediaInputParityTests: XCTestCase {
    func testVideoRequestsImmediatelyAgainAfterRecoveryKeyframeIsUsedUp() {
        var recovery = VideoRecoveryGate()
        XCTAssertTrue(recovery.loseFrame())
        XCTAssertFalse(recovery.loseFrame())
        recovery.receiveKeyframe()
        XCTAssertFalse(recovery.waitingForKeyframe)
        XCTAssertTrue(recovery.loseFrame(after: recovery.keyEpoch))
        XCTAssertTrue(recovery.waitingForKeyframe)
    }

    func testStaleRendererLossDoesNotInvalidateNewerKeyframe() {
        var recovery = VideoRecoveryGate()
        recovery.receiveKeyframe()
        let oldEpoch = recovery.keyEpoch
        recovery.receiveKeyframe()
        XCTAssertFalse(recovery.loseFrame(after: oldEpoch))
        XCTAssertFalse(recovery.waitingForKeyframe)
    }
}
