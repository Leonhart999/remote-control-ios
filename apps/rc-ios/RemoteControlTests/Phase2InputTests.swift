import CoreGraphics
import XCTest

final class Phase2InputTests: XCTestCase {
    func testEditorBindsTheRequestedModeAndKeepsGenerationsSessionScoped() throws {
        var intents: [String] = []
        func transition(_ token: UInt64, _ intent: String) -> UInt64? {
            intents.append(intent)
            return token == 3 ? nil : 42
        }
        let draft = try XCTUnwrap(ImeEditor(token: 1, direct: false, transition: transition))
        XCTAssertEqual(draft.generation, 42)
        let direct = try XCTUnwrap(ImeEditor(token: 2, direct: true, transition: transition))
        XCTAssertNotEqual(draft, direct)
        XCTAssertNil(ImeEditor(token: 0, direct: true, transition: transition))
        XCTAssertNil(ImeEditor(token: 3, direct: false, transition: transition))
        XCTAssertEqual(intents, ["focus_draft", "open_direct", "focus_draft"])
    }

    func testZoomedTouchMapsToRenderedFrameAndClampsOutside() throws {
        let size = CGSize(width: 100, height: 100), stream = CGSize(width: 200, height: 100)
        let pan = CGPoint(x: 10, y: 0)
        let frame = try XCTUnwrap(ViewMapping.videoFrame(container: size, stream: stream, scale: 1, pan: .zero))
        XCTAssertFalse(frame.contains(CGPoint.zero))
        XCTAssertEqual(ViewMapping.screenToStream(CGPoint(x: 60, y: 50), container: size, stream: stream, scale: 2, pan: pan), CGPoint(x: 0.5, y: 0.5))
        XCTAssertEqual(ViewMapping.screenToStream(CGPoint(x: 200, y: -20), container: size, stream: stream, scale: 2, pan: pan), CGPoint(x: 1, y: 0))
    }

    func testGamepadDriverGate() {
        XCTAssertTrue(GamepadDriver.missing.canInstall)
        XCTAssertTrue(GamepadDriver.failed.canInstall)
        XCTAssertFalse(GamepadDriver.installing.canInstall)
        XCTAssertFalse(GamepadDriver.installed.canInstall)
        XCTAssertFalse(GamepadDriver.unknown.canInstall)
    }
}
