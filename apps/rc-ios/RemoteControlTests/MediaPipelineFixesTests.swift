import Foundation
import XCTest

final class MediaPipelineFixesTests: XCTestCase {
    func testRedialDefersRequestsUntilNewStreamInfo() {
        var recovery = VideoRecoveryGate(awaitingStreamInfo: true)
        XCTAssertTrue(recovery.waitingForKeyframe)
        XCTAssertTrue(recovery.awaitingStreamInfo)
        XCTAssertFalse(recovery.loseFrame())
        XCTAssertTrue(recovery.noteStreamInfo())
        XCTAssertFalse(recovery.awaitingStreamInfo)
        XCTAssertFalse(recovery.noteStreamInfo())
        XCTAssertFalse(recovery.loseFrame())
    }

    func testRepeatedIncompleteParameterSetsCountTowardsNotice() {
        var recovery = VideoRecoveryGate()
        let incomplete = AnnexB.split(Data([0, 0, 1, 0x67, 0x42]), hevc: false)
        XCTAssertFalse(incomplete.parameterSets.isEmpty)
        XCTAssertNil(AnnexB.orderedParameterSets(incomplete.parameterSets, hevc: false))
        XCTAssertFalse(recovery.noteFormatFailure())
        XCTAssertFalse(recovery.noteFormatFailure())
        XCTAssertTrue(recovery.noteFormatFailure())
        XCTAssertFalse(recovery.noteFormatFailure())
        recovery.formatFailures = 0
        XCTAssertFalse(recovery.noteFormatFailure())
    }

    func testSilentRendererStallEscalatesOnlyBeforeFirstPicture() {
        XCTAssertFalse(VideoRecoveryGate.shouldReplaceLayer(terminal: false, firstFrameReported: false, failures: 1))
        XCTAssertTrue(VideoRecoveryGate.shouldReplaceLayer(terminal: false, firstFrameReported: false, failures: 2))
        XCTAssertFalse(VideoRecoveryGate.shouldReplaceLayer(terminal: false, firstFrameReported: true, failures: 2))
        XCTAssertTrue(VideoRecoveryGate.shouldReplaceLayer(terminal: true, firstFrameReported: true, failures: 0))
    }

    func testStreamInfoRequestsOnlyOnceUntilKeyframeArrives() {
        var recovery = VideoRecoveryGate()
        XCTAssertTrue(recovery.noteStreamInfo())
        XCTAssertFalse(recovery.noteStreamInfo())
        recovery.receiveKeyframe()
        XCTAssertFalse(recovery.noteStreamInfo())
        XCTAssertFalse(recovery.waitingForKeyframe)
    }

    func testBadRecoveryKeyframeRequestsItsOwnReplacement() {
        var recovery = VideoRecoveryGate()
        XCTAssertTrue(recovery.loseFrame())
        XCTAssertFalse(recovery.noteStreamInfo())
        recovery.receiveKeyframe()
        XCTAssertTrue(recovery.loseFrame())
        XCTAssertFalse(recovery.loseFrame())
    }
}
