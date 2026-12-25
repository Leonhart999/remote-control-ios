import SwiftUI

/// A small content-layer chip on a device card (path, latency, remembered). Solid fill, no glass.
struct DeviceChip: View {
    let text: String
    let systemImage: String
    var iconColor: Color = .secondary
    /// Spoken instead of `text` when the visible text is terse (for example "32 ms").
    var accessibilityText: String?
    /// Optional fixed minimum width for the text label (e.g. RTT) so digit changes never shift adjacent chips.
    var minWidth: CGFloat? = nil

    var body: some View {
        Label {
            Text(text)
                .monospacedDigit()
                .frame(minWidth: minWidth, alignment: .leading)
        } icon: {
            Image(systemName: systemImage)
                .imageScale(.small)
                .foregroundStyle(iconColor)
                .accessibilityHidden(true)
        }
        .font(.footnote)
        .foregroundStyle(.primary)
        .lineLimit(1)
        .padding(.horizontal, Theme.Spacing.s)
        .padding(.vertical, Theme.Spacing.xxs)
        .background(Color.primary.opacity(0.06), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText ?? text)
    }
}
