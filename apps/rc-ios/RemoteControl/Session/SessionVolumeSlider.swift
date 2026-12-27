import SwiftUI

/// A standalone Control Center volume bar or a recessed bar on the audio page.
/// Tap the left icon area to toggle mute; drag anywhere along the bar to scrub volume smoothly.
struct SessionVolumeSlider: View {
    let title: String
    let volume: Int
    let active: Bool
    var systemImage: String = "speaker.wave.2.fill"
    var mutedSystemImage: String = "speaker.slash.fill"
    var height: CGFloat = 34
    var standalone: Bool = false
    var mutedLabel: String? = nil
    let onMute: () -> Void
    let onEdit: (String, Int?) -> Void

    @State private var dragValue: Double?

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
        ControlLevelBar(
            title: title,
            valueText: valueText,
            fraction: fraction,
            height: height,
            standalone: standalone,
            icon: isEffectivelyActive ? systemImage : mutedSystemImage,
            onMute: onMute,
            onPreview: { level in
                let pct = level * 100
                dragValue = Double(pct)
                onEdit("preview", Int(pct.rounded()))
            },
            onFinish: { level in
                dragValue = nil
                onEdit("preview", Int((level * 100).rounded()))
                onEdit("finish", nil)
            },
            onReset: { dragValue = nil }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(valueText))
        .accessibilityAction { onMute() }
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
}

struct MultiplierCapsuleSlider: View {
    let title: String
    let pct: Int
    var minPct: Int = 50
    var maxPct: Int = 500
    var step: Int = 10
    var height: CGFloat = 46
    var hapticLevel: HapticLevel = .light
    let onCommit: (Int) -> Void

    @State private var dragFraction: CGFloat?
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
        ControlLevelBar(
            title: title,
            valueText: valueText,
            fraction: fraction,
            height: height,
            onPreview: { level in
                if dragFraction == nil {
                    playFeedbackHaptic(level: hapticLevel, style: .light)
                }
                dragFraction = level
                let next = snappedPct(for: level)
                if lastSnappedPct != next {
                    lastSnappedPct = next
                    playFeedbackHaptic(level: hapticLevel, style: .light)
                }
            },
            onFinish: { level in
                resetDrag()
                onCommit(snappedPct(for: level))
            },
            onReset: resetDrag
        )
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

    private func resetDrag() {
        dragFraction = nil
        lastSnappedPct = nil
    }
}

/// One glass surface per level bar. Bars inside an existing glass card use an inset track.
private struct ControlLevelBar: View {
    let title: String
    let valueText: String
    let fraction: CGFloat
    let height: CGFloat
    var standalone = false
    var icon: String? = nil
    var onMute: (() -> Void)? = nil
    let onPreview: (CGFloat) -> Void
    let onFinish: (CGFloat) -> Void
    let onReset: () -> Void

    @State private var dragAxis: Axis?
    @GestureState private var gestureActive = false
    private var isDragging: Bool { dragAxis == .horizontal }
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder
    private func track<Content: View>(for content: Content) -> some View {
        if reduceTransparency {
            content.background(Color(white: standalone ? 0.22 : 0.13), in: Capsule())
        } else if !standalone {
            content.background(Theme.ControlCenter.trackFill, in: Capsule())
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: Capsule())
        } else {
            content.background(.regularMaterial, in: Capsule())
        }
    }

    var body: some View {
        let stretch = isDragging && !reduceMotion
        let bar = labels
            .foregroundStyle(Theme.ControlCenter.textPrimary.opacity(0.92))
            .overlay {
                // Mask both the white fill and its dark labels at the exact same level.
                labels
                    .foregroundStyle(Theme.ControlCenter.inkDark)
                    .background(Theme.ControlCenter.activeFill)
                    .mask {
                        GeometryReader { geo in
                            Rectangle().frame(width: geo.size.width * fraction)
                        }
                    }
                    .animation(isDragging || reduceMotion ? nil : Theme.Motion.quick, value: fraction)
                    .allowsHitTesting(false)
            }
            .clipShape(Capsule())

        track(for: bar)
            .overlay {
                GeometryReader { geo in
                    let width = max(geo.size.width, 1)
                    hitArea(width: width)
                        .contentShape(Capsule())
                        .simultaneousGesture(drag(width: width))
                }
            }
            .scaleEffect(x: stretch ? 1.01 : 1.0, y: stretch ? 1.07 : 1.0)
            .animation(reduceMotion ? nil : Theme.Motion.quick, value: isDragging)
            .onChange(of: gestureActive) { active in
                if !active {
                    dragAxis = nil
                    onReset()
                }
            }
    }

    private var labels: some View {
        HStack(spacing: standalone ? 10 : 6) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: standalone ? 18 : 16, weight: .semibold))
                    .frame(width: 22, height: 22)
            }

            Text(title)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)

            Text(valueText)
                .monospacedDigit()
                .lineLimit(1)
                .layoutPriority(1)
        }
        .font(standalone ? .subheadline.weight(.semibold) : .footnote.weight(.semibold))
        .minimumScaleFactor(0.8)
        .padding(.leading, standalone ? 16 : 13)
        .padding(.trailing, standalone ? 18 : 13)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, minHeight: max(44, height))
    }

    @ViewBuilder
    private func hitArea(width: CGFloat) -> some View {
        if let onMute {
            HStack(spacing: 0) {
                Color.clear
                    .frame(width: 44)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard !isDragging else { return }
                        onMute()
                    }
                Spacer(minLength: 0)
            }
        } else {
            // Keep tap-to-seek independent of scrolling and the horizontal drag threshold.
            Color.clear
                .contentShape(Capsule())
                .gesture(SpatialTapGesture().onEnded { tap in
                    let level = min(max(tap.location.x / width, 0), 1)
                    onPreview(level)
                    onFinish(level)
                })
        }
    }

    private func drag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 16)
            .updating($gestureActive) { _, active, _ in active = true }
            .onChanged { value in
                // A vertical scroll stays vertical even if a finger later drifts sideways.
                if dragAxis == nil {
                    let delta = value.translation
                    dragAxis = abs(delta.height) >= abs(delta.width) ? .vertical : .horizontal
                }
                guard isDragging else { return }
                onPreview(min(max(value.location.x / width, 0), 1))
            }
            .onEnded { value in
                defer { dragAxis = nil }
                guard isDragging else { return }
                onFinish(min(max(value.location.x / width, 0), 1))
            }
    }
}
