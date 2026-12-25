import SwiftUI
import UIKit

/// One running window on the hub: a full-bleed 16:10.8 rounded thumbnail (or an app-tinted radial
/// backdrop while minimized or loading), bottom progressive scrim, floating frosted name pill,
/// 3pt outer selection halo, centered-above-middle fullscreen cue, and dock-float pop bounce.
struct WindowCard: View {
    let window: RunningWindowItem
    let icon: UIImage?
    let thumb: UIImage?
    let selected: Bool
    var pinned: Bool = false
    var pulseToken: Int = 0
    var compact: Bool = false
    var isEnglish: Bool = false
    var hapticLevel: HapticLevel = .light
    let action: () -> Void

    @State private var popScale: CGFloat = 1.0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let radius: CGFloat = 16

    private struct PopTrigger: Equatable {
        let pinned: Bool
        let pulseToken: Int
    }

    var body: some View {
        let isDark = colorScheme == .dark
        Button {
            playFeedbackHaptic(level: hapticLevel, style: .light)
            action()
        } label: {
            GeometryReader { geo in
                ZStack(alignment: .bottomLeading) {
                    backdrop(isDark: isDark)

                    // Bottom 42% progressive scrim matching Android `.card .scrimb`
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.58),
                            .init(color: Color.black.opacity(0.58), location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .allowsHitTesting(false)

                    // Centered-above-middle glass cue pill (`offset(y: -12% of height)`)
                    if selected && !window.minimized {
                        fullscreenCuePill
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                            .offset(y: -geo.size.height * 0.12)
                            .allowsHitTesting(false)
                            .transition(
                                reduceMotion
                                    ? .opacity
                                    : .scale(scale: 0.82).combined(with: .opacity)
                            )
                    }

                    // Bottom-left frosted name pill (exact 22pt height, 13pt icon)
                    namePill
                        .padding(6)
                }
            }
            .aspectRatio(16 / 10.8, contentMode: .fit)
            .overlay(alignment: .topTrailing) {
                if window.minimized {
                    Text(isEnglish ? "Minimized" : "已最小化")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.52), in: Capsule())
                        .padding(7)
                }
            }
            .background(isDark ? Color(red: 21.0 / 255.0, green: 22.0 / 255.0, blue: 27.0 / 255.0) : Color(red: 233.0 / 255.0, green: 235.0 / 255.0, blue: 239.0 / 255.0))
            .clipShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                    .strokeBorder(borderColor(isDark: isDark), lineWidth: selected ? 2 : 0.75)
            }
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: Self.radius + 3, style: .continuous)
                        .fill(accentTint(isDark: isDark))
                        .padding(-3)
                        .allowsHitTesting(false)
                }
            }
            .shadow(
                color: selected
                    ? Color.black.opacity(isDark ? 0.45 : 0.22)
                    : Color.black.opacity(isDark ? 0.36 : 0.14),
                radius: selected ? 11 : 7,
                y: selected ? 4 : 2
            )
            .scaleEffect(popScale)
            .contentShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
            .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.62), value: selected)
        }
        .buttonStyle(PressScaleStyle(pressedScale: 0.96))
        .task(id: PopTrigger(pinned: pinned, pulseToken: pulseToken)) {
            guard pinned && pulseToken > 0 && !reduceMotion else {
                if popScale != 1.0 {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.72)) {
                        popScale = 1.0
                    }
                }
                return
            }
            var snap = Transaction()
            snap.disablesAnimations = true
            withTransaction(snap) { popScale = 0.96 }
            withAnimation(.spring(response: 0.22, dampingFraction: 0.52)) {
                popScale = 1.035
            }
            try? await Task.sleep(nanoseconds: 135_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.30, dampingFraction: 0.72)) {
                popScale = 1.0
            }
        }
        .accessibilityLabel(accessibilityName)
        .accessibilityValue(window.minimized ? (isEnglish ? "Minimized" : "已最小化") : "")
        .accessibilityHint(
            selected
                ? (isEnglish ? "Tap again to enter fullscreen" : "再轻点一次全屏进入")
                : (isEnglish ? "Bring to front in desktop preview" : "切到前台，在桌面预览里查看")
        )
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private func backdrop(isDark: Bool) -> some View {
        if let thumb {
            Color.clear
                .overlay(alignment: .top) {
                    Image(uiImage: thumb)
                        .resizable()
                        .scaledToFill()
                        .opacity(window.minimized ? 0.6 : 1)
                        .accessibilityIgnoresInvertColors()
                }
                .clipped()
                .accessibilityHidden(true)
        } else {
            let v = AppVisual.of(window.appKey)
            let fallbackIconSize: CGFloat = compact ? 30 : 36
            ZStack {
                (isDark
                    ? Color(red: 21.0 / 255.0, green: 22.0 / 255.0, blue: 27.0 / 255.0)
                    : Color(red: 236.0 / 255.0, green: 238.0 / 255.0, blue: 243.0 / 255.0))
                RadialGradient(
                    colors: [v.top.opacity(isDark ? 0.28 : 0.16), .clear],
                    center: UnitPoint(x: 0.5, y: 0.38),
                    startRadius: 0,
                    endRadius: 160
                )
                if let icon {
                    Image(uiImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: fallbackIconSize, height: fallbackIconSize)
                        .opacity(0.9)
                        .padding(.bottom, 14)
                        .accessibilityIgnoresInvertColors()
                        .accessibilityHidden(true)
                } else {
                    AppIconTile(appKey: window.appKey, icon: nil, size: fallbackIconSize, radius: 10)
                        .padding(.bottom, 14)
                }
            }
        }
    }

    private var fullscreenCuePill: some View {
        HStack(spacing: 5) {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 12.5, weight: .semibold))
            Text(isEnglish ? "Tap for fullscreen" : "轻点全屏")
                .font(.system(size: 11.5, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 11)
        .frame(height: 28)
        .background(
            Color(red: 20.0 / 255.0, green: 22.0 / 255.0, blue: 28.0 / 255.0).opacity(0.72),
            in: Capsule()
        )
        .overlay {
            Capsule().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.75)
        }
        .shadow(color: Color.black.opacity(0.42), radius: 8, y: 2)
    }

    private var namePill: some View {
        HStack(spacing: 4) {
            AppIconTile(appKey: window.appKey, icon: icon, size: 13, radius: 3.5)
            pillText
                .font(.system(size: 10.5))
                .lineLimit(1)
        }
        .padding(.leading, 5)
        .padding(.trailing, 8)
        .frame(height: 22)
        .background(
            Color(red: 22.0 / 255.0, green: 24.0 / 255.0, blue: 30.0 / 255.0).opacity(0.66),
            in: Capsule()
        )
        .overlay {
            Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
        }
    }

    private var subtitle: String {
        RunningWindowItem.cleanSubtitle(title: window.title, appName: window.appName)
    }

    private var pillText: Text {
        let app = styledText(Text(window.displayApp).fontWeight(.semibold), color: .white)
        guard !subtitle.isEmpty else { return app }
        let rest = styledText(Text(" · \(subtitle)"), color: .white.opacity(0.72))
        return Text("\(app)\(rest)")
    }

    private func styledText(_ text: Text, color: Color) -> Text {
        if #available(iOS 17.0, *) {
            return text.foregroundStyle(color)
        }
        return text.foregroundColor(color)
    }

    private var accessibilityName: String {
        subtitle.isEmpty ? window.displayApp : "\(window.displayApp), \(subtitle)"
    }

    private func accentTint(isDark: Bool) -> Color {
        Color.accentColor.opacity(isDark ? 0.24 : 0.16)
    }

    private func borderColor(isDark: Bool) -> Color {
        if selected { return Color.accentColor }
        return isDark ? Color.white.opacity(0.122) : Color.black.opacity(0.078)
    }
}

/// Spring press-in bounce for cards, circular nav buttons, and dock tiles.
struct PressScaleStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.965
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? pressedScale : 1)
            .animation(
                reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.64),
                value: configuration.isPressed
            )
    }
}

/// Apps with open windows, counted, in the order their first window appears.
struct DockApp: Identifiable, Equatable {
    let appKey: String
    let appName: String
    let count: Int
    var id: String { appKey }

    static func groups(_ windows: [RunningWindowItem]) -> [DockApp] {
        var order: [String] = []
        var names: [String: String] = [:]
        var counts: [String: Int] = [:]
        for w in windows {
            if counts[w.appKey] == nil {
                order.append(w.appKey)
                names[w.appKey] = w.displayApp
            }
            counts[w.appKey, default: 0] += 1
        }
        return order.map { DockApp(appKey: $0, appName: names[$0] ?? $0, count: counts[$0] ?? 1) }
    }
}

/// Dynamic Dock sizing metrics ported 1:1 from Android's `computeDockMetrics`.
struct DockMetrics: Equatable {
    let tile: CGFloat
    let gap: CGFloat
    let needsScroll: Bool
}

/// Floating macOS 26 Tahoe Air Liquid Glass dock at the bottom of the hub: Launchpad "All" tile
/// plus one vivid icon tile per app, dynamic tile/gap sizing, sliding Liquid Lens highlight, and
/// elastic rubbery press + 3-phase macOS bounce + neighbor wave.
struct HubDock: View {
    let apps: [DockApp]
    let icons: [String: UIImage]
    let pinned: String?
    var availWidth: CGFloat = 0
    var isEnglish: Bool = false
    var hapticLevel: HapticLevel = .light
    let onSelectAll: () -> Void
    let onTap: (String) -> Void

    @State private var waveIndex: Int = -1
    @State private var waveToken: Int = 0
    @Namespace private var lensNamespace
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func computeDockMetrics(availW: CGFloat, totalIcons: Int) -> DockMetrics {
        let baseTile = MobileUiTokens.Dock.tileSize
        let baseGap = MobileUiTokens.Dock.gap
        let padH = MobileUiTokens.Dock.padH
        let icons = max(totalIcons, 1)
        let appCount = max(icons - 1, 0)
        // Rendered width: 2*padH + "All" tile + (when apps exist: divider + appsRow with 4pt inner padding)
        let appsWidth: CGFloat = appCount == 0
            ? 0
            : (1 + MobileUiTokens.Dock.dividerMargin * 2)
                + CGFloat(appCount) * baseTile
                + CGFloat(max(appCount - 1, 0)) * baseGap
                + 4
        let fullNeed = padH * 2 + baseTile + appsWidth
        return DockMetrics(tile: baseTile, gap: baseGap, needsScroll: availW > 0 && fullNeed > availW)
    }

    var body: some View {
        let isDark = colorScheme == .dark
        let totalIcons = 1 + apps.count
        let metrics = Self.computeDockMetrics(availW: availWidth, totalIcons: totalIcons)
        let tileSize = metrics.tile
        let gap = metrics.gap
        let needsScroll = metrics.needsScroll

        let dockRadius = MobileUiTokens.Dock.radius
        let padH = MobileUiTokens.Dock.padH
        let padV = MobileUiTokens.Dock.padV
        let iconSize = MobileUiTokens.Dock.tileSize
        let iconCornerRadius = MobileUiTokens.Dock.iconRadius
        let iconGlyphSize = MobileUiTokens.Dock.glyphSize
        let lensCornerRadius = MobileUiTokens.Dock.iconRadius
        let sepHeight = MobileUiTokens.Dock.dividerHeight
        let sepColor = isDark
            ? Color.white.opacity(56.0 / 255.0)
            : Color(red: 15.0 / 255.0, green: 23.0 / 255.0, blue: 42.0 / 255.0).opacity(41.0 / 255.0)

        let allSelected = pinned == nil
        let appsRowWidth = apps.isEmpty
            ? 0
            : CGFloat(apps.count) * tileSize + CGFloat(max(apps.count - 1, 0)) * gap + 4

        HStack(alignment: .center, spacing: 0) {
            DockItemTile(
                slotSize: tileSize,
                iconSize: iconSize,
                iconCornerRadius: iconCornerRadius,
                iconGlyphSize: iconGlyphSize,
                lensCornerRadius: lensCornerRadius,
                label: isEnglish ? "All windows" : "全部窗口",
                appKey: nil,
                icon: nil,
                isAllButton: true,
                selected: allSelected,
                anyAppPinned: pinned != nil,
                itemIndex: 0,
                waveIndex: waveIndex,
                waveToken: waveToken,
                hapticLevel: hapticLevel,
                lensNamespace: lensNamespace,
                action: {
                    waveIndex = 0
                    waveToken += 1
                    onSelectAll()
                }
            )

            if !apps.isEmpty {
                Rectangle()
                    .fill(sepColor)
                    .frame(width: 1, height: sepHeight)
                    .padding(.horizontal, MobileUiTokens.Dock.dividerMargin)
                    .accessibilityHidden(true)

                if needsScroll || availWidth <= 0 {
                    ScrollView(.horizontal) {
                        appsRow(
                            tileSize: tileSize,
                            iconSize: iconSize,
                            iconCornerRadius: iconCornerRadius,
                            iconGlyphSize: iconGlyphSize,
                            lensCornerRadius: lensCornerRadius,
                            gap: gap
                        )
                    }
                    .scrollIndicators(.hidden)
                    .mask {
                        HStack(spacing: 0) {
                            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                                .frame(width: needsScroll ? 14 : 4)
                            Color.black
                            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: needsScroll ? 14 : 4)
                        }
                    }
                    .frame(maxWidth: appsRowWidth)
                    .frame(height: tileSize)
                } else {
                    appsRow(
                        tileSize: tileSize,
                        iconSize: iconSize,
                        iconCornerRadius: iconCornerRadius,
                        iconGlyphSize: iconGlyphSize,
                        lensCornerRadius: lensCornerRadius,
                        gap: gap
                    )
                    .frame(height: tileSize)
                }
            }
        }
        .padding(.horizontal, padH)
        .padding(.vertical, padV)
        .frame(height: MobileUiTokens.Dock.trayHeight)
        .background {
            TahoeAirDockTray(cornerRadius: dockRadius, isDark: isDark)
        }
        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.76), value: pinned)
    }

    @ViewBuilder
    private func appsRow(
        tileSize: CGFloat,
        iconSize: CGFloat,
        iconCornerRadius: CGFloat,
        iconGlyphSize: CGFloat,
        lensCornerRadius: CGFloat,
        gap: CGFloat
    ) -> some View {
        HStack(alignment: .center, spacing: gap) {
            ForEach(Array(apps.enumerated()), id: \.element.id) { idx, app in
                let itemIdx = idx + 1
                let appSelected = pinned == app.appKey
                DockItemTile(
                    slotSize: tileSize,
                    iconSize: iconSize,
                    iconCornerRadius: iconCornerRadius,
                    iconGlyphSize: iconGlyphSize,
                    lensCornerRadius: lensCornerRadius,
                    label: app.appName,
                    appKey: app.appKey,
                    icon: icons[app.appKey],
                    isAllButton: false,
                    selected: appSelected,
                    anyAppPinned: pinned != nil,
                    itemIndex: itemIdx,
                    waveIndex: waveIndex,
                    waveToken: waveToken,
                    hapticLevel: hapticLevel,
                    lensNamespace: lensNamespace,
                    action: {
                        waveIndex = itemIdx
                        waveToken += 1
                        onTap(app.appKey)
                    }
                )
                .accessibilityValue(
                    app.count > 1
                        ? (isEnglish ? "\(app.count) windows" : "\(app.count) 个窗口")
                        : ""
                )
                .accessibilityHint(
                    appSelected
                        ? (isEnglish ? "Tap again to restore original order" : "再轻点一次恢复原来的顺序")
                        : (isEnglish ? "Move this app's windows to the front" : "把这个应用的窗口排到最前")
                )
            }
        }
        .padding(.horizontal, 2)
    }
}

/// Multi-layer Tahoe Air Liquid Glass tray matching Android's `TahoeAirDockTray`: frosted backdrop,
/// vertical translucent gradient fill, top/bottom specular sheen, 1pt inner meniscus reflection,
/// 1pt diagonal optical rim, and airy drop shadow. Preserves vivid icon colors across iOS 16–26.
private struct TahoeAirDockTray: View {
    let cornerRadius: CGFloat
    let isDark: Bool

    @AppStorage(GlassTranslucency.storageKey) private var translucency = GlassTranslucency.defaultValue
    @AppStorage(GlassBlur.storageKey) private var glassBlur = GlassBlur.defaultValue

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let innerShape = RoundedRectangle(cornerRadius: max(cornerRadius - 1, 0), style: .continuous)
        let minFactor: Double = isDark ? 0.30 : 0.34

        let fillGradient = Self.fillGradient(
            isDark: isDark,
            translucency: translucency,
            minFactor: minFactor
        )
        let shadowColor = isDark
            ? Color.black.opacity(0.40)
            : Color(red: 15.0 / 255.0, green: 23.0 / 255.0, blue: 42.0 / 255.0).opacity(0.15)

        ZStack {
            ContinuousGlassBlur(blur: glassBlur, style: isDark ? .systemUltraThinMaterialDark : .systemUltraThinMaterial)
                .clipShape(shape)
            shape.fill(fillGradient)
            shape.fill(isDark ? Self.darkSheen : Self.lightSheen)
            innerShape
                .strokeBorder(isDark ? Self.darkInnerMeniscus : Self.lightInnerMeniscus, lineWidth: 1)
                .padding(1)
            shape
                .strokeBorder(isDark ? Self.darkRim : Self.lightRim, lineWidth: 1)
        }
        .shadow(color: shadowColor, radius: isDark ? 14 : 12, y: 6)
        .allowsHitTesting(false)
    }

    private static func fillGradient(
        isDark: Bool,
        translucency: Double,
        minFactor: Double
    ) -> LinearGradient {
        func scaled(_ r: Double, _ g: Double, _ b: Double, _ a: Double) -> Color {
            let alpha = GlassTranslucency.scaleOverlayAlpha(a, translucency: translucency, minFactor: minFactor)
            return Color(red: r / 255.0, green: g / 255.0, blue: b / 255.0).opacity(alpha)
        }
        let top: Color
        let mid: Color
        let bot: Color
        if isDark {
            top = scaled(255, 255, 255, 28.0 / 255.0)
            mid = scaled(20, 24, 36, 43.0 / 255.0)
            bot = scaled(13, 16, 26, 61.0 / 255.0)
        } else {
            top = scaled(255, 255, 255, 102.0 / 255.0)
            mid = scaled(244, 247, 252, 69.0 / 255.0)
            bot = scaled(236, 239, 248, 89.0 / 255.0)
        }
        return LinearGradient(
            stops: [
                .init(color: top, location: 0.00),
                .init(color: mid, location: 0.48),
                .init(color: bot, location: 1.00),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    private static let darkRim = LinearGradient(
        stops: [
            .init(color: Color.white.opacity(173.0 / 255.0), location: 0.00),
            .init(color: Color.white.opacity(41.0 / 255.0), location: 0.34),
            .init(color: Color.white.opacity(20.0 / 255.0), location: 0.64),
            .init(color: Color.white.opacity(102.0 / 255.0), location: 1.00),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    private static let lightRim = LinearGradient(
        stops: [
            .init(color: Color.white.opacity(245.0 / 255.0), location: 0.00),
            .init(color: Color(red: 15.0 / 255.0, green: 23.0 / 255.0, blue: 42.0 / 255.0).opacity(20.0 / 255.0), location: 0.34),
            .init(color: Color(red: 15.0 / 255.0, green: 23.0 / 255.0, blue: 42.0 / 255.0).opacity(31.0 / 255.0), location: 0.64),
            .init(color: Color.white.opacity(217.0 / 255.0), location: 1.00),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    private static let darkSheen = LinearGradient(
        stops: [
            .init(color: Color.white.opacity(46.0 / 255.0), location: 0.00),
            .init(color: Color.white.opacity(10.0 / 255.0), location: 0.36),
            .init(color: .clear, location: 0.58),
            .init(color: Color.white.opacity(20.0 / 255.0), location: 1.00),
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    private static let lightSheen = LinearGradient(
        stops: [
            .init(color: Color.white.opacity(128.0 / 255.0), location: 0.00),
            .init(color: Color.white.opacity(20.0 / 255.0), location: 0.36),
            .init(color: .clear, location: 0.58),
            .init(color: Color.white.opacity(20.0 / 255.0), location: 1.00),
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    private static let darkInnerMeniscus = LinearGradient(
        stops: [
            .init(color: Color.white.opacity(112.0 / 255.0), location: 0.00),
            .init(color: .clear, location: 0.20),
            .init(color: .clear, location: 0.80),
            .init(color: Color.white.opacity(36.0 / 255.0), location: 1.00),
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    private static let lightInnerMeniscus = LinearGradient(
        stops: [
            .init(color: Color.white.opacity(235.0 / 255.0), location: 0.00),
            .init(color: .clear, location: 0.20),
            .init(color: .clear, location: 0.80),
            .init(color: Color(red: 15.0 / 255.0, green: 23.0 / 255.0, blue: 42.0 / 255.0).opacity(16.0 / 255.0), location: 1.00),
        ],
        startPoint: .top,
        endPoint: .bottom
    )
}

/// Sliding Liquid Lens droplet framing the active Dock tile, matching Android's `TahoeLens*` stack.
private struct TahoeLiquidLens: View {
    let cornerRadius: CGFloat
    let isDark: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let innerShape = RoundedRectangle(cornerRadius: max(cornerRadius - 1, 0), style: .continuous)
        let contactShadow = isDark
            ? Color.black.opacity(82.0 / 255.0)
            : Color(red: 15.0 / 255.0, green: 23.0 / 255.0, blue: 42.0 / 255.0).opacity(26.0 / 255.0)
        let topSpec = isDark ? Color.white.opacity(204.0 / 255.0) : Color.white

        ZStack {
            shape.fill(isDark ? Self.darkFill : Self.lightFill)
            shape.fill(isDark ? Self.darkAccentGlow : Self.lightAccentGlow)
            shape.strokeBorder(isDark ? Self.darkRim : Self.lightRim, lineWidth: 1)
            innerShape
                .strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: topSpec, location: 0.0),
                            .init(color: .clear, location: 0.24),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.85
                )
                .padding(1)
        }
        .shadow(color: contactShadow, radius: 4, y: 1.5)
        .allowsHitTesting(false)
    }

    private static let darkFill = LinearGradient(
        stops: [
            .init(color: Color.white.opacity(71.0 / 255.0), location: 0.00),
            .init(color: Color.white.opacity(38.0 / 255.0), location: 0.55),
            .init(color: Color.white.opacity(28.0 / 255.0), location: 1.00),
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    private static let darkAccentGlow = LinearGradient(
        colors: [
            Color(red: 77.0 / 255.0, green: 163.0 / 255.0, blue: 255.0 / 255.0).opacity(51.0 / 255.0),
            Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 255.0 / 255.0).opacity(38.0 / 255.0),
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    private static let lightFill = LinearGradient(
        colors: [
            Color.white.opacity(219.0 / 255.0),
            Color.white.opacity(173.0 / 255.0),
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    private static let lightAccentGlow = LinearGradient(
        colors: [
            Color(red: 0.0, green: 122.0 / 255.0, blue: 1.0).opacity(20.0 / 255.0),
            Color(red: 0.0, green: 122.0 / 255.0, blue: 1.0).opacity(31.0 / 255.0),
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    private static let darkRim = LinearGradient(
        stops: [
            .init(color: Color.white.opacity(184.0 / 255.0), location: 0.00),
            .init(color: Color(red: 120.0 / 255.0, green: 188.0 / 255.0, blue: 1.0).opacity(77.0 / 255.0), location: 0.42),
            .init(color: Color.white.opacity(51.0 / 255.0), location: 1.00),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    private static let lightRim = LinearGradient(
        stops: [
            .init(color: .white, location: 0.00),
            .init(color: Color.white.opacity(204.0 / 255.0), location: 0.55),
            .init(color: Color(red: 0.0, green: 122.0 / 255.0, blue: 1.0).opacity(64.0 / 255.0), location: 1.00),
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

/// Colorful 2x2 rounded-square Launchpad grid matching Android's `LaunchpadGridIcon` with vibrant
/// Apple blue active gradient and crisp multi-tone inactive cells.
private struct LaunchpadGridIcon: View {
    let isDark: Bool
    let selected: Bool
    let size: CGFloat

    var body: some View {
        Canvas { context, canvasSize in
            let u = min(canvasSize.width, canvasSize.height) / 24.0
            let sqSize = CGSize(width: 6.5 * u, height: 6.5 * u)
            let cr = 1.7 * u
            let origins: [CGPoint] = [
                CGPoint(x: 4.0 * u, y: 4.0 * u),
                CGPoint(x: 13.5 * u, y: 4.0 * u),
                CGPoint(x: 4.0 * u, y: 13.5 * u),
                CGPoint(x: 13.5 * u, y: 13.5 * u),
            ]

            let cellGradients: [(Color, Color)] = selected
                ? (isDark
                    ? [
                        (Color(red: 92.0 / 255.0, green: 176.0 / 255.0, blue: 1.0), Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 1.0)),
                        (Color(red: 90.0 / 255.0, green: 200.0 / 255.0, blue: 250.0 / 255.0), Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 1.0)),
                        (Color(red: 92.0 / 255.0, green: 176.0 / 255.0, blue: 1.0), Color(red: 0.0 / 255.0, green: 112.0 / 255.0, blue: 230.0 / 255.0)),
                        (Color(red: 110.0 / 255.0, green: 185.0 / 255.0, blue: 1.0), Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 1.0)),
                    ]
                    : [
                        (Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 1.0), Color(red: 0.0 / 255.0, green: 102.0 / 255.0, blue: 214.0 / 255.0)),
                        (Color(red: 50.0 / 255.0, green: 173.0 / 255.0, blue: 230.0 / 255.0), Color(red: 0.0 / 255.0, green: 122.0 / 255.0, blue: 1.0)),
                        (Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 1.0), Color(red: 0.0 / 255.0, green: 102.0 / 255.0, blue: 214.0 / 255.0)),
                        (Color(red: 36.0 / 255.0, green: 148.0 / 255.0, blue: 1.0), Color(red: 0.0 / 255.0, green: 102.0 / 255.0, blue: 214.0 / 255.0)),
                    ])
                : [
                    // Subtle macOS Launchpad 4-quadrant tint (coral, sky, emerald, amber) so the
                    // All-Windows tile stays vibrant and unmistakable even when another app is pinned.
                    (Color(red: 1.0, green: 105.0 / 255.0, blue: 97.0 / 255.0), Color(red: 235.0 / 255.0, green: 69.0 / 255.0, blue: 58.0 / 255.0)),
                    (Color(red: 90.0 / 255.0, green: 200.0 / 255.0, blue: 250.0 / 255.0), Color(red: 10.0 / 255.0, green: 132.0 / 255.0, blue: 1.0)),
                    (Color(red: 52.0 / 255.0, green: 211.0 / 255.0, blue: 118.0 / 255.0), Color(red: 40.0 / 255.0, green: 180.0 / 255.0, blue: 86.0 / 255.0)),
                    (Color(red: 1.0, green: 179.0 / 255.0, blue: 64.0 / 255.0), Color(red: 1.0, green: 149.0 / 255.0, blue: 0.0)),
                ]

            for (idx, origin) in origins.enumerated() {
                let rect = CGRect(origin: origin, size: sqSize)
                let path = Path(roundedRect: rect, cornerRadius: cr, style: .continuous)
                let (top, bot) = cellGradients[idx]
                let shading = GraphicsContext.Shading.linearGradient(
                    Gradient(colors: [top, bot]),
                    startPoint: CGPoint(x: rect.midX, y: rect.minY),
                    endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                )
                context.fill(path, with: shading)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Elastic rubbery press-down squish (`sx: 1.07, sy: 0.82, dy: 1.5`) matching Android `DockItemTile`.
private struct DockTilePressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let squished = configuration.isPressed && !reduceMotion
        configuration.label
            .scaleEffect(x: squished ? 1.07 : 1.0, y: squished ? 0.82 : 1.0)
            .offset(y: squished ? 1.5 : 0)
            .animation(
                reduceMotion
                    ? nil
                    : (configuration.isPressed
                        ? .easeOut(duration: 0.065)
                        : .spring(response: 0.24, dampingFraction: 0.78)),
                value: configuration.isPressed
            )
    }
}

/// One tile in `HubDock`: concentric Liquid Lens, vivid unboxed real app icon (or glossy Apple
/// squircle for Launchpad / fallback), subtle per-app ambient glow, 3-phase bounce & neighbor wave.
private struct DockItemTile: View {
    let slotSize: CGFloat
    let iconSize: CGFloat
    let iconCornerRadius: CGFloat
    let iconGlyphSize: CGFloat
    let lensCornerRadius: CGFloat
    let label: String
    let appKey: String?
    let icon: UIImage?
    let isAllButton: Bool
    let selected: Bool
    let anyAppPinned: Bool
    let itemIndex: Int
    let waveIndex: Int
    let waveToken: Int
    let hapticLevel: HapticLevel
    let lensNamespace: Namespace.ID
    let action: () -> Void

    @State private var jumpY: CGFloat = 0
    @State private var bounceSX: CGFloat = 1
    @State private var bounceSY: CGFloat = 1
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct WaveEvent: Equatable {
        let waveToken: Int
        let waveIndex: Int
    }

    var body: some View {
        let isDark = colorScheme == .dark
        let selectedScale: CGFloat = selected ? 1.05 : (anyAppPinned ? 0.94 : 0.98)
        let tileOpacity: Double = selected ? 1.0 : (anyAppPinned ? 0.78 : 0.96)

        Button {
            playFeedbackHaptic(level: hapticLevel, style: .selection)
            action()
        } label: {
            ZStack(alignment: .center) {
                if selected {
                    TahoeLiquidLens(cornerRadius: lensCornerRadius, isDark: isDark)
                        .frame(width: slotSize, height: slotSize)
                        .matchedGeometryEffect(id: "dockLiquidLens", in: lensNamespace)
                }

                iconFace(isDark: isDark)
                    .frame(width: iconSize, height: iconSize)
                    .scaleEffect(
                        x: bounceSX * selectedScale,
                        y: bounceSY * selectedScale
                    )
                    .offset(y: jumpY)
                    .opacity(tileOpacity)
            }
            .frame(width: slotSize, height: slotSize)
            .contentShape(RoundedRectangle(cornerRadius: lensCornerRadius, style: .continuous))
        }
        .buttonStyle(DockTilePressStyle())
        .task(id: WaveEvent(waveToken: waveToken, waveIndex: waveIndex)) {
            guard waveToken > 0 && !reduceMotion else { return }
            if waveIndex == itemIndex {
                // Phase 1: Lift & magnify inside the slot
                withAnimation(.easeOut(duration: 0.11)) {
                    jumpY = -4.5
                    bounceSX = 1.08
                    bounceSY = 1.12
                }
                try? await Task.sleep(nanoseconds: 110_000_000)
                guard !Task.isCancelled else { return }
                // Phase 2: Soft elastic landing squish
                withAnimation(.easeInOut(duration: 0.09)) {
                    jumpY = 1.0
                    bounceSX = 1.04
                    bounceSY = 0.95
                }
                try? await Task.sleep(nanoseconds: 90_000_000)
                guard !Task.isCancelled else { return }
                // Phase 3: Spring settle back to exact center
                withAnimation(.spring(response: 0.28, dampingFraction: 0.54)) {
                    jumpY = 0
                    bounceSX = 1
                    bounceSY = 1
                }
            } else if waveIndex >= 0 && abs(itemIndex - waveIndex) == 1 {
                // Companion macOS Dock wave for immediate left/right neighbors
                withAnimation(.easeOut(duration: 0.105)) {
                    jumpY = -2.0
                    bounceSX = 1.05
                    bounceSY = 1.05
                }
                try? await Task.sleep(nanoseconds: 105_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.28, dampingFraction: 0.56)) {
                    jumpY = 0
                    bounceSX = 1
                    bounceSY = 1
                }
            }
        }
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private func iconFace(isDark: Bool) -> some View {
        let iconShape = RoundedRectangle(cornerRadius: iconCornerRadius, style: .continuous)
        let contactShadow = isDark
            ? Color.black.opacity(122.0 / 255.0)
            : Color(red: 25.0 / 255.0, green: 36.0 / 255.0, blue: 62.0 / 255.0).opacity(56.0 / 255.0)

        if !isAllButton, let icon {
            let glowColor = appKey.map { AppVisual.of($0).top } ?? .accentColor
            // Real Windows app icons float pure and unboxed, preserving full vibrant color.
            Image(uiImage: icon)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: iconSize, height: iconSize)
                .shadow(
                    color: selected
                        ? glowColor.opacity(isDark ? 0.38 : 0.24)
                        : contactShadow.opacity(0.65),
                    radius: selected ? 7 : 3,
                    y: selected ? 2 : 1.5
                )
                .accessibilityIgnoresInvertColors()
                .accessibilityHidden(true)
        } else if isAllButton {
            let bgColors: [Color] = isDark
                ? [Color(red: 66.0 / 255.0, green: 70.0 / 255.0, blue: 82.0 / 255.0),
                   Color(red: 32.0 / 255.0, green: 34.0 / 255.0, blue: 43.0 / 255.0)]
                : [Color.white,
                   Color(red: 228.0 / 255.0, green: 234.0 / 255.0, blue: 244.0 / 255.0)]
            let rimColor: Color = selected
                ? (isDark
                    ? Color(red: 77.0 / 255.0, green: 163.0 / 255.0, blue: 1.0).opacity(0.40)
                    : Color(red: 0.0, green: 122.0 / 255.0, blue: 1.0).opacity(0.30))
                : (isDark
                    ? Color.white.opacity(48.0 / 255.0)
                    : Color(red: 15.0 / 255.0, green: 23.0 / 255.0, blue: 42.0 / 255.0).opacity(28.0 / 255.0))

            ZStack {
                iconShape
                    .fill(LinearGradient(colors: bgColors, startPoint: .top, endPoint: .bottom))
                LaunchpadGridIcon(isDark: isDark, selected: selected, size: iconGlyphSize)
                iconShape
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(isDark ? 0.16 : 0.72), location: 0.0),
                                .init(color: .clear, location: 0.38),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .allowsHitTesting(false)
                iconShape
                    .strokeBorder(rimColor, lineWidth: 0.55)
            }
            .shadow(color: contactShadow, radius: isDark ? 5 : 4, y: 2)
        } else {
            let v = AppVisual.of(appKey ?? "")
            let rimColor = isDark
                ? Color.white.opacity(46.0 / 255.0)
                : Color(red: 15.0 / 255.0, green: 23.0 / 255.0, blue: 42.0 / 255.0).opacity(31.0 / 255.0)
            ZStack {
                iconShape
                    .fill(LinearGradient(colors: [v.top, v.bottom], startPoint: .top, endPoint: .bottom))
                Image(systemName: v.symbol)
                    .font(.system(size: iconGlyphSize, weight: .semibold))
                    .foregroundStyle(.white)
                iconShape
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(0.20), location: 0.0),
                                .init(color: .clear, location: 0.42),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .allowsHitTesting(false)
                iconShape
                    .strokeBorder(rimColor, lineWidth: 0.55)
            }
            .shadow(
                color: selected ? v.top.opacity(isDark ? 0.42 : 0.28) : contactShadow,
                radius: selected ? 7 : (isDark ? 5 : 4),
                y: 2
            )
            .accessibilityHidden(true)
        }
    }
}
