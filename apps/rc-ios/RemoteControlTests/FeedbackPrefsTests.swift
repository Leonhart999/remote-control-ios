import Foundation
import XCTest

final class FeedbackPrefsTests: XCTestCase {
    func testDefaultsMatchExpectedValues() {
        let prefs = FeedbackPrefs()
        XCTAssertTrue(prefs.isDefault)
        XCTAssertTrue(prefs.trackpadRipple)
        XCTAssertTrue(prefs.trackpadHoldRing)
        XCTAssertEqual(prefs.trackpadHaptic, .light)
        XCTAssertTrue(prefs.directRipple)
        XCTAssertTrue(prefs.directHoldRing)
        XCTAssertEqual(prefs.nativeTouchHaptic, .light)
        XCTAssertFalse(prefs.hasHoldCueWarning())
        XCTAssertEqual(prefs.directHaptic, .light)
        XCTAssertEqual(prefs.keyboardWheelHaptic, .light)
        XCTAssertEqual(prefs.uiHaptic, .light)
        XCTAssertTrue(prefs.showScrollWheel)
        XCTAssertTrue(prefs.showPanWheel)
        XCTAssertTrue(prefs.threeFingerAutoIme)
        XCTAssertTrue(prefs.tapTextAutoIme)
    }

    func testHapticLevelCyclesLinearly() {
        XCTAssertEqual(HapticLevel.off.next(), .light)
        XCTAssertEqual(HapticLevel.light.next(), .medium)
        XCTAssertEqual(HapticLevel.medium.next(), .strong)
        XCTAssertEqual(HapticLevel.strong.next(), .off)
    }

    func testCodableRoundTripAndIsDefault() throws {
        var prefs = FeedbackPrefs()
        prefs.trackpadRipple = false
        prefs.trackpadHaptic = .strong
        prefs.directHaptic = .off
        prefs.keyboardWheelHaptic = .medium
        prefs.uiHaptic = .strong
        prefs.showScrollWheel = false
        prefs.showPanWheel = false
        prefs.threeFingerAutoIme = false
        prefs.trackpadHoldRing = false
        prefs.directHoldRing = false
        prefs.nativeTouchHaptic = .strong
        prefs.tapTextAutoIme = false
        XCTAssertFalse(prefs.isDefault)

        let data = try JSONEncoder().encode(prefs)
        let decoded = try JSONDecoder().decode(FeedbackPrefs.self, from: data)
        XCTAssertEqual(decoded, prefs)
        XCTAssertFalse(decoded.isDefault)
    }

    func testWarningRequiresBothHoldCuesOffInTheSameMode() {
        var prefs = FeedbackPrefs(trackpadHoldRing: false, directHaptic: .off)
        XCTAssertFalse(prefs.hasHoldCueWarning())
        prefs.trackpadHaptic = .off
        XCTAssertTrue(prefs.hasHoldCueWarning())
        prefs.trackpadHoldRing = true
        XCTAssertFalse(prefs.hasHoldCueWarning())
        prefs.directHoldRing = false
        XCTAssertTrue(prefs.hasHoldCueWarning())
    }

    func testLegacyExplicitFalseThreeFingerSettingSurvivesNewDefaults() throws {
        let prefs = try JSONDecoder().decode(FeedbackPrefs.self, from: Data(#"{"threeFingerAutoIme":false}"#.utf8))
        XCTAssertFalse(prefs.threeFingerAutoIme)
        XCTAssertTrue(prefs.trackpadHoldRing)
        XCTAssertTrue(prefs.directHoldRing)
        XCTAssertEqual(prefs.nativeTouchHaptic, .light)
    }

    func testDeviceOverridesFallBackToGlobalWithoutLeakingAcrossComputers() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let global = StreamPreferences(defaults: defaults, deviceID: nil)
        let a = StreamPreferences(defaults: defaults, deviceID: "A")
        let b = StreamPreferences(defaults: defaults, deviceID: "B")
        XCTAssertFalse(global.quality.yuv444)
        XCTAssertFalse(global.relayOnly)
        defaults.set(60, forKey: "quality_fps")
        global.saveRelayOnly(true)
        XCTAssertEqual(a.quality.fpsPreset, 60)
        XCTAssertTrue(a.relayOnly)
        let custom = QualityPrefs(fpsPreset: 90, yuv444: true)
        a.save(custom)
        a.saveRelayOnly(false)
        XCTAssertEqual(a.quality, custom)
        XCTAssertEqual(a.quality.hostRequest.fps, 90)
        XCTAssertTrue(a.quality.hostRequest.yuv444)
        XCTAssertFalse(a.relayOnly)
        XCTAssertEqual(b.quality.fpsPreset, 60)
        XCTAssertFalse(b.quality.yuv444)
        XCTAssertTrue(b.relayOnly)
        XCTAssertFalse(QualityPrefs.hubPreview.yuv444)
    }

    func testDecodeEmptyJsonFallsBackToDefaults() throws {
        let decoded = try JSONDecoder().decode(FeedbackPrefs.self, from: Data("{}".utf8))
        XCTAssertEqual(decoded, .defaults)
        XCTAssertTrue(decoded.isDefault)
    }
}
