import SwiftUI

/// Apple iOS 26 Dark Liquid Glass in-bar full-capsule volume slider (`SLIM-G6-A`).
/// No circular thumb; pure-white rounded capsule fill with dual-layer inverted-color text/icon contrast.
/// Tap the left icon area to toggle mute; drag anywhere along the bar to scrub volume smoothly.
struct SessionVolumeSlider: View {
    let title: String
    let volume: Int
    let active: Bool
    var systemImage: String = "speaker.wave.2.fill"
    var mutedSystemImage: String = "speaker.slash.fill"
    var height: CGFloat = 34
    var mutedLabel: String? = nil
    let onMute: () -> Void
    let onEdit: (String, Int?) -> Void

    @State private var dragValue: Double?
    @State private var isDragging = false

    private var displayedVolume: Int {
        Int((dragValue ?? Double(volume)).rounded())
    }

    private var isEffectivelyActive: Bool {
        if let dragValue {
            return dragValue > 0
        }
        return active && volume > 0
    }

    private var fraction: CGFloat {
        guard isEffectivelyActive else { return 0 }
        return CGFloat(min(max(dragValue ?? Double(volume), 0), 100)) / 100.0
    }

    private var valueText: String {
        if !isEffectivelyActive {
            return mutedLabel ?? "0%"
        }
        return "\(displayedVolume)%"
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let fillWidth: CGFloat = fraction > 0
                ? min(width, max(height * 0.72, width * fraction))
                : 0

            ZStack(alignment: .leading) {
                // Dark recessed capsule track
                Capsule()
                    .fill(Theme.ControlCenter.trackFill)
                    .overlay {
                        Capsule()
                            .strokeBorder(
                                Color.white.opacity(isDragging ? 0.22 : 0.13),
                                lineWidth: 0.5
                            )
                    }

                // Base layer: light content on dark track
                sliderContent(
                    foreground: Theme.ControlCenter.textPrimary.opacity(0.92),
                    accentMuted: !isEffectivelyActive
                )

                // Fill layer: pure-white rounded capsule with dark ink (#141519) inverted contrast
                sliderContent(
                    foreground: Theme.ControlCenter.inkDark,
                    accentMuted: false
                )
                .background(Theme.ControlCenter.activeFill)
                .mask(alignment: .leading) {
                    Capsule()
                        .frame(width: fillWidth, height: height)
                }
                .opacity(fillWidth > 0 ? 1 : 0)
                .animation(isDragging ? nil : Theme.Motion.quick, value: fillWidth)
                .allowsHitTesting(false)

                // Dedicated mute hit zone on the leading icon
                HStack(spacing: 0) {
                    Color.clear
                        .frame(width: 40, height: height)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            guard !isDragging else { return }
                            onMute()
                        }
                    Spacer(minLength: 0)
                }
            }
            .clipShape(Capsule())
            .scaleEffect(x: isDragging ? 1.01 : 1.0, y: isDragging ? 1.07 : 1.0)
            .animation(Theme.Motion.quick, value: isDragging)
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { value in
                        if !isDragging {
                            isDragging = true
                        }
                        let pct = min(max(value.location.x / width, 0), 1) * 100.0
                        dragValue = pct
                        onEdit("preview", Int(pct.rounded()))
                    }
                    .onEnded { value in
                        let pct = min(max(value.location.x / width, 0), 1) * 100.0
                        let finalVol = Int(pct.rounded())
                        dragValue = nil
                        isDragging = false
                        onEdit("preview", finalVol)
                        onEdit("finish", nil)
                    }
            )
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(valueText))
        .accessibilityAdjustableAction { direction in
            let current = isEffectivelyActive ? displayedVolume : 0
            switch direction {
            case .increment:
                onEdit("preview", min(100, current + 5))
            case .decrement:
                onEdit("preview", max(0, current - 5))
            @unknown default:
                return
            }
            onEdit("finish", nil)
        }
        .onAppear { onEdit("begin", nil) }
        .onDisappear { onEdit("dispose", nil) }
    }

    private func sliderContent(foreground: Color, accentMuted: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: isEffectivelyActive ? systemImage : mutedSystemImage)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(accentMuted ? Theme.ControlCenter.mutedTint : foreground)
                .frame(width: 16, height: 16)

            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(foreground)
                .lineLimit(1)

            Spacer(minLength: 6)

            Text(valueText)
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(accentMuted ? Theme.ControlCenter.mutedTint : foreground)
                .lineLimit(1)
        }
        .padding(.leading, 12)
        .padding(.trailing, 13)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct MultiplierCapsuleSlider: View {
    let title: String
    let pct: Int
    var minPct: Int = 50
    var maxPct: Int = 500
    var step: Int = 10
    var height: CGFloat = 34
    var hapticLevel: HapticLevel = .light
    let onCommit: (Int) -> Void

    @State private var dragFraction: CGFloat?
    @State private var isDragging = false
    @State private var lastSnappedPct: Int?

    private var shownPct: Int {
        if let dragFraction {
            return snappedPct(for: dragFraction)
        }
        return min(max(pct, minPct), maxPct)
    }

    private var fraction: CGFloat {
        if let dragFraction {
            return min(max(dragFraction, 0), 1)
        }
        let span = CGFloat(max(maxPct - minPct, 1))
        return min(max(CGFloat(pct - minPct) / span, 0), 1)
    }

    private var valueText: String {
        if shownPct % 10 == 0 {
            return String(format: "%.1fx", Double(shownPct) / 100.0)
        }
        return String(format: "%.2fx", Double(shownPct) / 100.0)
    }

    private func snappedPct(for frac: CGFloat) -> Int {
        let clamped = min(max(frac, 0), 1)
        let raw = Double(minPct) + Double(clamped) * Double(maxPct - minPct)
        let snapped = Int((raw / Double(step)).rounded()) * step
        return min(max(snapped, minPct), maxPct)
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let fillWidth = width * fraction

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.ControlCenter.trackFill)
                    .overlay {
                        Capsule()
                            .strokeBorder(
                                Color.white.opacity(isDragging ? 0.22 : 0.13),
                                lineWidth: 0.5
                            )
                    }

                rowContent(foreground: Theme.ControlCenter.textPrimary.opacity(0.92))

                rowContent(foreground: Theme.ControlCenter.inkDark)
                    .background(Theme.ControlCenter.activeFill)
                    .mask(alignment: .leading) {
                        Capsule()
                            .frame(width: fillWidth, height: height)
                    }
                    .opacity(fillWidth > 0.5 ? 1 : 0)
                    .animation(isDragging ? nil : Theme.Motion.quick, value: fillWidth)
                    .allowsHitTesting(false)
            }
            .clipShape(Capsule())
            .scaleEffect(x: isDragging ? 1.01 : 1.0, y: isDragging ? 1.07 : 1.0)
            .animation(Theme.Motion.quick, value: isDragging)
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let frac = min(max(value.location.x / width, 0), 1)
                        if !isDragging {
                            isDragging = true
                            playFeedbackHaptic(level: hapticLevel, style: .light)
                        }
                        dragFraction = frac
                        let next = snappedPct(for: frac)
                        if lastSnappedPct != next {
                            lastSnappedPct = next
                            playFeedbackHaptic(level: hapticLevel, style: .light)
                        }
                    }
                    .onEnded { value in
                        let frac = min(max(value.location.x / width, 0), 1)
                        let finalPct = snappedPct(for: frac)
                        dragFraction = nil
                        isDragging = false
                        lastSnappedPct = nil
                        onCommit(finalPct)
                    }
            )
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(valueText))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                onCommit(min(maxPct, shownPct + step))
            case .decrement:
                onCommit(max(minPct, shownPct - step))
            @unknown default:
                return
            }
        }
    }

    private func rowContent(foreground: Color) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(foreground)
                .lineLimit(1)

            Spacer(minLength: 6)

            Text(valueText)
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(foreground)
                .lineLimit(1)
        }
        .padding(.horizontal, 13)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
