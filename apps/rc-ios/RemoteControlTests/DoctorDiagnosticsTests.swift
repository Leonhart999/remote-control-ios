import Foundation
import XCTest

final class DoctorDiagnosticsTests: XCTestCase {
    func testNetEnvEncodesVpnDefaultRouteWhenPresentAndOmitsWhenNil() throws {
        let proxyVpn = NetEnvInfo(
            transport: "wifi",
            hasVpn: true,
            vpnDefaultRoute: true,
            hasInternet: true,
            localV4: ["192.168.1.10"],
            localV6: [],
            deviceModel: "iPad13,4",
            osVersion: "18.2",
            appVersion: "0.7.0"
        )
        let proxyData = try JSONEncoder().encode(proxyVpn)
        let proxyObj = try XCTUnwrap(JSONSerialization.jsonObject(with: proxyData) as? [String: Any])
        XCTAssertEqual(proxyObj["has_vpn"] as? Bool, true)
        XCTAssertEqual(proxyObj["vpn_default_route"] as? Bool, true)

        let virtualLan = NetEnvInfo(
            transport: "wifi",
            hasVpn: true,
            vpnDefaultRoute: false,
            hasInternet: true,
            localV4: ["192.168.1.10"],
            localV6: [],
            deviceModel: "iPad13,4",
            osVersion: "18.2",
            appVersion: "0.7.0"
        )
        let lanData = try JSONEncoder().encode(virtualLan)
        let lanObj = try XCTUnwrap(JSONSerialization.jsonObject(with: lanData) as? [String: Any])
        XCTAssertEqual(lanObj["has_vpn"] as? Bool, true)
        XCTAssertEqual(lanObj["vpn_default_route"] as? Bool, false)

        let noVpn = NetEnvInfo(
            transport: "wifi",
            hasVpn: false,
            hasInternet: true,
            localV4: ["192.168.1.10"],
            localV6: [],
            deviceModel: "iPad13,4",
            osVersion: "18.2",
            appVersion: "0.7.0"
        )
        let noVpnData = try JSONEncoder().encode(noVpn)
        let noVpnObj = try XCTUnwrap(JSONSerialization.jsonObject(with: noVpnData) as? [String: Any])
        XCTAssertNil(noVpnObj["vpn_default_route"])
    }

    func testVpnRouteClassifierDistinguishesProxyAndVirtualLan() {
        XCTAssertNil(VpnRouteClassifier.inferDefaultRoute(
            hasVpn: false,
            usesOtherInterface: true,
            activeInterfaceNames: ["utun3"]
        ))
        XCTAssertNil(VpnRouteClassifier.inferDefaultRoute(
            hasVpn: true,
            usesOtherInterface: nil,
            activeInterfaceNames: []
        ))
        XCTAssertEqual(
            VpnRouteClassifier.inferDefaultRoute(
                hasVpn: true,
                usesOtherInterface: true,
                activeInterfaceNames: ["utun4", "en0"]
            ),
            true
        )
        XCTAssertEqual(
            VpnRouteClassifier.inferDefaultRoute(
                hasVpn: true,
                usesOtherInterface: false,
                activeInterfaceNames: ["ipsec0"]
            ),
            true
        )
        XCTAssertEqual(
            VpnRouteClassifier.inferDefaultRoute(
                hasVpn: true,
                usesOtherInterface: false,
                activeInterfaceNames: ["en0"]
            ),
            false
        )
        XCTAssertTrue(VpnRouteClassifier.isTunnelInterfaceName("utun3"))
        XCTAssertTrue(VpnRouteClassifier.isTunnelInterfaceName("ipsec0"))
        XCTAssertFalse(VpnRouteClassifier.isTunnelInterfaceName("en0"))
    }

    func testDecodesDoctorReportWithEmbeddedAiContext() throws {
        let plain = """
        Remote Control iPadOS 网络检测报告 (v0.7.0)
        设备: iPad13,4 · iPadOS 18.2
        结论: 可用，但有注意项（耗时 2100 ms）
        ---
        [注意] 当前网络: Wi-Fi · 代理/VPN
            检测到代理 Fake-IP（relay.example -> 198.18.0.5）

        --- AI 诊断上下文（直接复制发给 AI 即可精准定位） ---
        app=Remote Control Android v0.7.0 (controller; iroh QUIC P2P)
        network=transport:wifi has_internet:true vpn:true vpn_default_route:Some(true) local_v4:[192.168.1.5] local_v6:[]
        dns=fake_ip:relay.example->198.18.0.5
        """
        let payload: [String: Any] = [
            "ok": true,
            "level": "warn",
            "summary": "可用，但有注意项",
            "elapsed_ms": 2100,
            "checks": [
                [
                    "id": "network",
                    "level": "warn",
                    "title": "当前网络",
                    "value": "Wi-Fi · 代理/VPN",
                    "detail": "检测到代理 Fake-IP；最简单零规则解法：在 Clash / v2rayNG / NekoBox 的「分应用代理」里把本应用设为绕过代理",
                ],
                [
                    "id": "dns-sinkhole",
                    "level": "error",
                    "title": "DNS 解析",
                    "value": "疑似被拦截",
                    "detail": "中转域名被解析到无效地址",
                ],
            ],
            "plain_text": plain,
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let report = try JSONDecoder().decode(NetworkCheckReport.self, from: data)
        XCTAssertTrue(report.ok)
        XCTAssertEqual(report.level, .warn)
        XCTAssertEqual(report.checks.count, 2)
        XCTAssertEqual(report.checks[1].id, "dns-sinkhole")
        XCTAssertEqual(report.aiContext, "")
        XCTAssertTrue(report.hasAiContext)
        XCTAssertEqual(report.copyableReportText, plain)

        let adapted = DoctorReportAdapter.adaptReport(report, platform: "iPadOS", isPad: true)
        XCTAssertTrue(adapted.plainText.contains("app=Remote Control iPadOS v0.7.0"))
        XCTAssertFalse(adapted.plainText.contains("app=Remote Control Android"))
        XCTAssertTrue(adapted.checks[0].detail.contains("DIRECT"))
        XCTAssertFalse(adapted.checks[0].detail.contains("v2rayNG"))
    }

    func testDecodesSeparateAiContextFieldAndFallsBackWhenAbsent() throws {
        let withSeparateAi = #"""
        {
          "ok": true,
          "level": "ok",
          "summary": "网络畅通",
          "elapsed_ms": 950,
          "checks": [
            {"id": "network", "level": "ok", "title": "当前网络", "value": "Wi-Fi", "detail": ""}
          ],
          "plain_text": "Remote Control iOS 网络检测报告 (v0.7.0)\n结论: 网络畅通",
          "ai_context": "--- AI 诊断上下文 ---\napp=Remote Control Android v0.7.0\nnetwork=transport:wifi"
        }
        """#
        let decoded = try JSONDecoder().decode(NetworkCheckReport.self, from: Data(withSeparateAi.utf8))
        XCTAssertTrue(decoded.hasAiContext)
        XCTAssertTrue(decoded.copyableReportText.contains("Remote Control iOS 网络检测报告"))
        XCTAssertTrue(decoded.copyableReportText.contains("--- AI 诊断上下文 ---"))

        let adapted = DoctorReportAdapter.adaptReport(decoded, platform: "iOS", isPad: false)
        XCTAssertTrue(adapted.aiContext.contains("app=Remote Control iOS v0.7.0"))
        XCTAssertTrue(adapted.copyableReportText.contains("app=Remote Control iOS v0.7.0"))

        // Backward compatibility when optional fields (including ai_context and plain_text) are absent.
        let minimalJson = #"""
        {"ok": false}
        """#
        let fallback = try JSONDecoder().decode(NetworkCheckReport.self, from: Data(minimalJson.utf8))
        XCTAssertFalse(fallback.ok)
        XCTAssertEqual(fallback.level, .error)
        XCTAssertEqual(fallback.summary, "")
        XCTAssertEqual(fallback.elapsedMs, 0)
        XCTAssertTrue(fallback.checks.isEmpty)
        XCTAssertEqual(fallback.plainText, "")
        XCTAssertEqual(fallback.aiContext, "")
        XCTAssertFalse(fallback.hasAiContext)
        XCTAssertEqual(fallback.copyableReportText, "")
    }
}
