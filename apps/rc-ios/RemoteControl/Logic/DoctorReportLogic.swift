import Foundation

/// Pure-logic VPN tunnel interface classification used by `NetworkMonitor` / `NetEnvCollector`
/// to distinguish default-route proxy VPNs from subnet-only virtual LAN VPNs (e.g. EasyTier / Tailscale).
enum VpnRouteClassifier {
    static let tunnelPrefixes = ["tap", "tun", "ppp", "ipsec", "utun"]

    static func isTunnelInterfaceName(_ name: String) -> Bool {
        let lower = name.lowercased()
        return tunnelPrefixes.contains { lower.hasPrefix($0) }
    }

    /// Infers whether an active VPN claims the default route from the default `NWPath`'s
    /// active interface names and whether `.other` (tunnel) is active on the default path.
    /// Returns `nil` when no VPN is active or no path snapshot is available.
    static func inferDefaultRoute(
        hasVpn: Bool,
        usesOtherInterface: Bool?,
        activeInterfaceNames: [String]
    ) -> Bool? {
        guard hasVpn, let usesOther = usesOtherInterface else { return nil }
        if activeInterfaceNames.contains(where: isTunnelInterfaceName) {
            return true
        }
        return usesOther
    }
}

/// Adapts shared Android doctor output (checks, summary, plain text, and AI Diagnostic Context)
/// for iOS / iPadOS devices without depending on UIKit.
enum DoctorReportAdapter {
    static let iosDirectRuleAdvice = "在代理 App 中为电脑地址和中转域名添加直连（DIRECT）规则，或暂时关闭 VPN 后重测"

    static func adaptText(_ text: String, platform: String, isPad: Bool) -> String {
        guard !text.isEmpty else { return text }
        var out = text

        // Replace newer doctor.rs per-app VPN bypass hints (Clash / v2rayNG / NekoBox).
        let newerAndroidPhrases = [
            "最简单零规则解法：在 Clash / v2rayNG / NekoBox 的「分应用代理」里把本应用设为绕过代理",
            "最简单零规则解法：在代理 App 的「分应用代理」里把本应用加入绕过列表",
        ]
        for phrase in newerAndroidPhrases {
            out = out.replacingOccurrences(of: phrase, with: "最简单解法：\(iosDirectRuleAdvice)")
        }

        // Replace legacy Android per-app VPN whitelist hints.
        let legacyAndroidPhrases = [
            "将本应用加入分应用白名单后重试",
            "将本应用加入代理分应用白名单后通常可恢复 IPv4 直连",
            "将本应用加入分应用白名单（绕过代理）",
            "将本应用加入代理分应用白名单",
            "将本应用加入分应用白名单",
        ]
        for phrase in legacyAndroidPhrases {
            out = out.replacingOccurrences(of: phrase, with: iosDirectRuleAdvice)
        }

        // Retitle AI Diagnostic Context `app=` line when Rust `retitle_report` only rewrites lines 0–1.
        let targetPlatform = platform.isEmpty ? "iOS" : platform
        out = out.replacingOccurrences(
            of: "app=Remote Control Android ",
            with: "app=Remote Control \(targetPlatform) "
        )

        if isPad {
            out = out
                .replacingOccurrences(of: "这台手机", with: "这台设备")
                .replacingOccurrences(of: "手机", with: "设备")
        }
        return out
    }

    static func adaptReport(_ report: NetworkCheckReport, platform: String, isPad: Bool) -> NetworkCheckReport {
        var r = report
        r.summary = adaptText(r.summary, platform: platform, isPad: isPad)
        r.plainText = adaptText(r.plainText, platform: platform, isPad: isPad)
        r.aiContext = adaptText(r.aiContext, platform: platform, isPad: isPad)
        r.checks = r.checks.map { item in
            var item = item
            item.title = adaptText(item.title, platform: platform, isPad: isPad)
            item.value = adaptText(item.value, platform: platform, isPad: isPad)
            item.detail = adaptText(item.detail, platform: platform, isPad: isPad)
            return item
        }
        return r
    }
}
