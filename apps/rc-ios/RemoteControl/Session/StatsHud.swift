import SwiftUI

/// Small live-stats chip: frame rate, round-trip time, bitrate, and connection path.
/// Uses monospaced digits with fixed minimum field widths so changing digit counts never jitter the row.
struct StatsHud: View {
    @ObservedObject var telemetry: SessionTelemetry
    let isEnglish: Bool
    private var stats: LiveStats { telemetry.stats }

    var body: some View {
        let path = stats.pathLabel(isEnglish: isEnglish)
        HStack(spacing: 5) {
            Text("\(stats.fps) fps")
                .frame(minWidth: 44, alignment: .trailing)

            separator

            Text("\(stats.rttMs) ms")
                .frame(minWidth: 46, alignment: .trailing)

            if stats.kbps > 0 {
                separator
                Text(bitrateText)
                    .frame(minWidth: 58, alignment: .trailing)
            }

            if !path.isEmpty {
                separator
                Text(path)
            }

            if telemetry.isVpnDegraded {
                separator
                Text("VPN")
            }
        }
        .font(.system(size: 11.5, weight: .medium).monospacedDigit())
        .lineLimit(1)
        .foregroundStyle(telemetry.isVpnDegraded ? Color(red: 1.0, green: 214.0 / 255.0, blue: 10.0 / 255.0) : Color.white.opacity(0.92))
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(
            Color(red: 14.0 / 255.0, green: 16.0 / 255.0, blue: 20.0 / 255.0).opacity(0.62),
            in: Capsule()
        )
        .overlay {
            Capsule()
                .strokeBorder(Color.white.opacity(0.17), lineWidth: 0.5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenSummary)
    }

    private var separator: some View {
        Text("·")
            .foregroundStyle(Color.white.opacity(0.45))
    }

    private var bitrateText: String {
        if stats.kbps >= 1000 {
            return String(format: "%.1f Mbps", Double(stats.kbps) / 1000.0)
        }
        return "\(stats.kbps) kbps"
    }

    private var spokenSummary: String {
        var parts = isEnglish
            ? ["\(stats.fps) frames per second", "\(stats.rttMs) milliseconds"]
            : ["帧率 \(stats.fps)", "延迟 \(stats.rttMs) 毫秒"]
        if stats.kbps > 0 {
            parts.append(isEnglish ? "bitrate \(bitrateText)" : "码率 \(bitrateText)")
        }
        let path = stats.pathLabel(isEnglish: isEnglish)
        if !path.isEmpty { parts.append(path) }
        if telemetry.isVpnDegraded { parts.append(isEnglish ? "VPN active" : "已开启 VPN") }
        return parts.joined(separator: isEnglish ? ", " : "，")
    }
}
