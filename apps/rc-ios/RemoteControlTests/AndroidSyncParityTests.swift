import CoreGraphics
import Foundation
import XCTest

final class AndroidSyncParityTests: XCTestCase {
    func testDeviceItemDecodesFormAndMapsSymbolName() throws {
        let json = """
        {
          "device_id": "self",
          "own_relay_count": 0,
          "own_relays": [],
          "devices": [
            {"id": "d1", "short_id": "d1", "name": "MacBook", "form": "laptop", "status": "online"},
            {"id": "d2", "short_id": "d2", "name": "iPhone", "form": "phone", "status": "online"},
            {"id": "d3", "short_id": "d3", "name": "iPad", "form": "tablet", "status": "online"},
            {"id": "d4", "short_id": "d4", "name": "PC", "status": "online"}
          ]
        }
        """
        let payload = try JSONDecoder().decode(DevicesPayload.self, from: Data(json.utf8))
        XCTAssertEqual(payload.devices.map(\.form), ["laptop", "phone", "tablet", ""])
        XCTAssertEqual(payload.devices.map(\.symbolName), ["laptopcomputer", "iphone", "ipad", "desktopcomputer"])
    }

    func testVirtualDisplayPreferencesDecodesAutoPrivacy() throws {
        let json = """
        {"last_display_id": "v1", "has_auto": true, "auto_mode": false, "custom_w": 2560, "custom_h": 1440, "custom_hz": 120, "auto_privacy": true}
        """
        let pref = try JSONDecoder().decode(VirtualDisplayPreferences.self, from: Data(json.utf8))
        XCTAssertTrue(pref.autoPrivacy)
        XCTAssertFalse(pref.lockOnDisconnect)
        XCTAssertFalse(pref.rememberMonitorDpi)
        XCTAssertTrue(pref.monitorDpi.isEmpty)
        XCTAssertEqual(pref.lastDisplayID, "v1")
        XCTAssertEqual(pref.custom, VirtualDisplaySpec(width: 2560, height: 1440, hz: 120))
    }

    func testVirtualDisplayPreferencesDecodesDpiAndLockOnDisconnect() throws {
        let json = """
        {
          "last_display_id": "display-1",
          "has_auto": true,
          "auto_mode": true,
          "custom_w": 1920,
          "custom_h": 1080,
          "custom_hz": 60,
          "auto_privacy": false,
          "lock_on_disconnect": true,
          "remember_monitor_dpi": true,
          "monitor_dpi": {"display-1": 150, "virtual-2": 125}
        }
        """
        let pref = try JSONDecoder().decode(VirtualDisplayPreferences.self, from: Data(json.utf8))
        XCTAssertTrue(pref.lockOnDisconnect)
        XCTAssertTrue(pref.rememberMonitorDpi)
        XCTAssertEqual(pref.monitorDpi, ["display-1": 150, "virtual-2": 125])
    }

    func testMonitorInfoDecodesDpiFieldsWithAndWithoutDefaults() throws {
        let withDpiJson = """
        {
          "index": 0,
          "name": "Primary",
          "id": "display-1",
          "width": 2560,
          "height": 1440,
          "hz": 120,
          "primary": true,
          "dpi_percent": 150,
          "dpi_min_percent": 100,
          "dpi_max_percent": 225,
          "dpi_steps": [100, 125, 150, 175, 200, 225]
        }
        """
        let withDpi = try JSONDecoder().decode(MonitorInfo.self, from: Data(withDpiJson.utf8))
        XCTAssertEqual(withDpi.dpiPercent, 150)
        XCTAssertEqual(withDpi.dpiMinPercent, 100)
        XCTAssertEqual(withDpi.dpiMaxPercent, 225)
        XCTAssertEqual(withDpi.dpiSteps, [100, 125, 150, 175, 200, 225])
        XCTAssertTrue(withDpi.supportsDpiScaling)
        XCTAssertEqual(withDpi.scaleLabel, "150%")
        XCTAssertEqual(withDpi.detail, "2560×1440 · 120 Hz · 150%")

        let legacyJson = """
        {"index": 1, "id": "display-2", "width": 1920, "height": 1080, "hz": 60}
        """
        let legacy = try JSONDecoder().decode(MonitorInfo.self, from: Data(legacyJson.utf8))
        XCTAssertEqual(legacy.dpiPercent, 0)
        XCTAssertEqual(legacy.dpiMinPercent, 0)
        XCTAssertEqual(legacy.dpiMaxPercent, 0)
        XCTAssertEqual(legacy.dpiSteps, [])
        XCTAssertFalse(legacy.supportsDpiScaling)
        XCTAssertNil(legacy.scaleLabel)
        XCTAssertEqual(legacy.detail, "1920×1080 · 60 Hz")

        let noIdJson = """
        {"index": 0, "dpi_percent": 125, "dpi_min_percent": 100, "dpi_max_percent": 150, "dpi_steps": [100, 125, 150]}
        """
        let noId = try JSONDecoder().decode(MonitorInfo.self, from: Data(noIdJson.utf8))
        XCTAssertFalse(noId.supportsDpiScaling)
    }

    func testHubStageFitMatchesWhenAspectMatchesAndInsetsWhenMismatched() {
        let matched = HubStageFit.compute(fw: 320, fh: 180, pw: 1920, ph: 1080, outerR: 12)
        XCTAssertFalse(matched.hasStage)
        XCTAssertEqual(matched.rect, CGRect(x: 0, y: 0, width: 320, height: 180))
        XCTAssertEqual(matched.innerR, 12)

        let ultrawide = HubStageFit.compute(fw: 320, fh: 180, pw: 2560, ph: 1080, outerR: 12)
        XCTAssertTrue(ultrawide.hasStage)
        XCTAssertGreaterThan(ultrawide.rect.minY, 7)
        XCTAssertGreaterThanOrEqual(ultrawide.innerR, 5)
        XCTAssertLessThanOrEqual(ultrawide.innerR, 10)
    }

    func testDockIconNormalizerBalancesFullBleedAndSparseIcons() {
        let w = 64
        let h = 64
        var fullBleed = [UInt8](repeating: 255, count: w * h * 4)
        let fullMetrics = fullBleed.withUnsafeBufferPointer { buf in
            DockIconNormalizer.analyzeRGBA(width: w, height: h, rgba: buf)
        }
        XCTAssertNotNil(fullMetrics)
        XCTAssertEqual(fullMetrics?.fillRatio ?? 0, 1.0, accuracy: 0.001)
        XCTAssertEqual(fullMetrics?.targetFraction ?? 0, 0.84, accuracy: 0.001)

        var sparse = [UInt8](repeating: 0, count: w * h * 4)
        for i in 0..<w {
            let diag1 = (i * w + i) * 4
            let diag2 = (i * w + (w - 1 - i)) * 4
            sparse[diag1 + 3] = 255
            sparse[diag2 + 3] = 255
        }
        let sparseMetrics = sparse.withUnsafeBufferPointer { buf in
            DockIconNormalizer.analyzeRGBA(width: w, height: h, rgba: buf)
        }
        XCTAssertNotNil(sparseMetrics)
        XCTAssertGreaterThan(sparseMetrics?.targetFraction ?? 0, fullMetrics?.targetFraction ?? 1)
    }

    func testAppLanguageResolution() {
        XCTAssertEqual(AppLanguage.from("zh"), .zh)
        XCTAssertEqual(AppLanguage.from("en"), .en)
        XCTAssertEqual(AppLanguage.from(nil), .system)
        XCTAssertFalse(AppLanguage.zh.resolvedIsEnglish(preferredLanguages: ["en-US"]))
        XCTAssertTrue(AppLanguage.en.resolvedIsEnglish(preferredLanguages: ["zh-Hans-CN"]))
        XCTAssertTrue(AppLanguage.system.resolvedIsEnglish(preferredLanguages: ["en-SG", "zh-Hans"]))
        XCTAssertFalse(AppLanguage.system.resolvedIsEnglish(preferredLanguages: ["zh-Hans-SG", "en-SG"]))
    }
}
