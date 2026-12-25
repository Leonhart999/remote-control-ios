import SwiftUI

/// Shared design tokens, so every screen uses the same spacing, corner radii, colors and timings.
enum Theme {
    enum Spacing {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 6
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 20
        static let xxl: CGFloat = 28
    }

    enum Radius {
        /// Device cards in the content layer.
        static let card: CGFloat = 22
        /// Icon tiles and small content surfaces inside a card.
        static let tile: CGFloat = 13
        /// Floating panels over the remote screen (key bar, status card).
        static let panel: CGFloat = 26
        /// Keys and the draft field inside a panel: panel radius minus the panel padding.
        static let inner: CGFloat = MobileUiTokens.Radii.card
    }

    enum Size {
        /// Apple's minimum tap target.
        static let hit: CGFloat = 44
        static let deviceIcon: CGFloat = 48
        static let wheel: CGFloat = 112
        /// Widest the key bar and status card get on a large iPad.
        static let panelMaxWidth: CGFloat = 760
        /// Minimum width of one device card column.
        static let cardMinWidth: CGFloat = 320
    }

    enum Colors {
        /// Grouped background behind the device cards.
        static let canvas = Color("Canvas")
        /// Solid surface of a device card.
        static let surface = Color("Surface")
        /// Fill for keys and fields placed on a glass or material panel.
        static let onGlassFill = Color.primary.opacity(0.14)
        /// Fill for an armed modifier key or the active scroll-wheel direction.
        static let onGlassActive = Color.accentColor.opacity(0.55)
    }

    enum Motion {
        static let quick = Animation.spring(response: 0.28, dampingFraction: 0.86)
        static let gentle = Animation.spring(response: 0.42, dampingFraction: 0.9)
        static let fade = Animation.easeInOut(duration: 0.22)
        static let subpage = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.24)

        /// Android `IosNavEasing` parity (`CubicBezierEasing(0.32f, 0.72f, 0f, 1f)`).
        static func iosNav(duration: Double) -> Animation {
            .timingCurve(0.32, 0.72, 0, 1, duration: duration)
        }

        // Root layer navigation (Android `MainActivity.kt` ContentTransform parity)
        static let navForwardEnter = iosNav(duration: 0.24).delay(0.04)
        static let navBackEnter = iosNav(duration: 0.22).delay(0.03)
        static let navExit = iosNav(duration: 0.14)
        static let fullscreenEnter = iosNav(duration: 0.18)
        static let fullscreenExit = iosNav(duration: 0.16)

        // Control Center panel, scrim & internal controls (Android `FullscreenControlCenter.kt` parity)
        static let controlCenterScrimIn = Animation.easeOut(duration: 0.18)
        static let controlCenterScrimOut = Animation.easeOut(duration: 0.14)
        static let controlCenterPanelIn = Animation.spring(response: 0.307, dampingFraction: 0.78)
        static let controlCenterPanelOut = Animation.easeOut(duration: 0.14)
        static let controlCenterResize = Animation.spring(response: 0.307, dampingFraction: 0.82)
        static let controlCenterSubpageIn = iosNav(duration: 0.22)
        static let controlCenterSubpageOut = iosNav(duration: 0.18)
        static let segmentedThumb = Animation.spring(response: 0.314, dampingFraction: 0.85)
        static let switchKnob = Animation.spring(response: 0.293, dampingFraction: 0.72)
        static let orbState = Animation.easeInOut(duration: 0.18)

        // Fullscreen session overlays (Android `FullscreenScreen.kt` parity)
        static let keyBarEnter = Animation.timingCurve(0.4, 0.0, 0.2, 1.0, duration: 0.18)
        static let keyBarExit = Animation.timingCurve(0.4, 0.0, 0.2, 1.0, duration: 0.14)
        static let wheelEnter = Animation.spring(response: 0.162, dampingFraction: 1.0)
        static let wheelExit = Animation.easeOut(duration: 0.12)
        static let hintBannerIn = Animation.easeOut(duration: 0.16)
        static let hintBannerOut = Animation.easeOut(duration: 0.13)
        static let bannerIn = Animation.easeOut(duration: 0.18)
        static let bannerOut = Animation.easeOut(duration: 0.15)

        // Tactile press & capsule slider stretch (Android `DesignSystem.kt` parity)
        static let liquidPressDown = Animation.linear(duration: 0.07)
        static let liquidPressRelease = Animation.spring(response: 0.293, dampingFraction: 0.66)
        static let sliderStretch = Animation.spring(response: 0.281, dampingFraction: 0.80)
    }

    /// Apple iOS 26 Dark Liquid Glass tokens for the SLIM-G6-A session control center & capsule.
    /// Pure-white active fills with `#141519` dark ink — zero blue accent.
    enum ControlCenter {
        static let inkDark = Color(red: 20.0 / 255.0, green: 21.0 / 255.0, blue: 25.0 / 255.0)
        static let activeFill = Color.white
        static let sheetTop = Color(red: 24.0 / 255.0, green: 28.0 / 255.0, blue: 38.0 / 255.0).opacity(0.56)
        static let sheetBottom = Color(red: 13.0 / 255.0, green: 17.0 / 255.0, blue: 25.0 / 255.0).opacity(0.64)
        static let sheetGlassTint = Color(red: 18.0 / 255.0, green: 22.0 / 255.0, blue: 31.0 / 255.0).opacity(0.36)
        static let scrim = Color(red: 10.0 / 255.0, green: 14.0 / 255.0, blue: 22.0 / 255.0).opacity(0.06)
        static let cardTop = Color.white.opacity(0.11)
        static let cardBottom = Color.white.opacity(0.075)
        static let controlFill = Color.white.opacity(0.11)
        static let trackFill = Color.black.opacity(0.36)
        static let hairline = Color.white.opacity(0.14)
        static let textPrimary = Color.white.opacity(0.98)
        static let textSecondary = Color.white.opacity(0.76)
        static let textTertiary = Color.white.opacity(0.56)
        static let textOff = Color.white.opacity(0.46)
        static let liveGreen = Color(red: 56.0 / 255.0, green: 216.0 / 255.0, blue: 98.0 / 255.0)
        static let pingGreen = Color(red: 106.0 / 255.0, green: 242.0 / 255.0, blue: 146.0 / 255.0)
        static let danger = Color(red: 255.0 / 255.0, green: 105.0 / 255.0, blue: 97.0 / 255.0)
        static let dangerFill = Color(red: 255.0 / 255.0, green: 69.0 / 255.0, blue: 58.0 / 255.0).opacity(0.16)
        static let warn = Color(red: 255.0 / 255.0, green: 209.0 / 255.0, blue: 102.0 / 255.0)
        static let mutedTint = Color(red: 255.0 / 255.0, green: 166.0 / 255.0, blue: 158.0 / 255.0)

        static let rimGradient = LinearGradient(
            stops: [
                .init(color: Color.white.opacity(0.52), location: 0.0),
                .init(color: Color.white.opacity(0.12), location: 0.38),
                .init(color: Color.white.opacity(0.04), location: 0.62),
                .init(color: Color.white.opacity(0.28), location: 1.0),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        static let rimStrongGradient = LinearGradient(
            stops: [
                .init(color: Color.white.opacity(0.64), location: 0.0),
                .init(color: Color.white.opacity(0.16), location: 0.36),
                .init(color: Color.white.opacity(0.05), location: 0.60),
                .init(color: Color.white.opacity(0.36), location: 1.0),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        static let rimWhiteActive = LinearGradient(
            stops: [
                .init(color: Color.white.opacity(1.0), location: 0.0),
                .init(color: Color.white.opacity(0.45), location: 0.40),
                .init(color: Color.white.opacity(0.20), location: 0.64),
                .init(color: Color.white.opacity(0.78), location: 1.0),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// macOS 26 Tahoe Air Liquid Glass + Liquid Lens tokens (ultra-clear low-haze glass, zero dots).
    enum AirGlass {
        static let darkFill = LinearGradient(
            stops: [
                .init(color: Color.white.opacity(0.14), location: 0.0),
                .init(color: Color(red: 24.0 / 255.0, green: 28.0 / 255.0, blue: 38.0 / 255.0).opacity(0.24), location: 0.48),
                .init(color: Color(red: 16.0 / 255.0, green: 20.0 / 255.0, blue: 30.0 / 255.0).opacity(0.32), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )

        static let lightFill = LinearGradient(
            stops: [
                .init(color: Color.white.opacity(0.54), location: 0.0),
                .init(color: Color(red: 244.0 / 255.0, green: 247.0 / 255.0, blue: 252.0 / 255.0).opacity(0.38), location: 0.48),
                .init(color: Color(red: 236.0 / 255.0, green: 240.0 / 255.0, blue: 248.0 / 255.0).opacity(0.48), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )

        static let darkSheen = LinearGradient(
            stops: [
                .init(color: Color.white.opacity(0.20), location: 0.0),
                .init(color: Color.white.opacity(0.05), location: 0.34),
                .init(color: Color.clear, location: 0.58),
                .init(color: Color.white.opacity(0.08), location: 1.0),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        static let lightSheen = LinearGradient(
            stops: [
                .init(color: Color.white.opacity(0.55), location: 0.0),
                .init(color: Color.white.opacity(0.10), location: 0.34),
                .init(color: Color.clear, location: 0.60),
                .init(color: Color.white.opacity(0.18), location: 1.0),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        static let darkRim = LinearGradient(
            stops: [
                .init(color: Color.white.opacity(0.68), location: 0.0),
                .init(color: Color.white.opacity(0.16), location: 0.34),
                .init(color: Color.white.opacity(0.08), location: 0.64),
                .init(color: Color.white.opacity(0.40), location: 1.0),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        /// Unified dark obsidian frosted glass fill (Scheme B, ~56%–67% alpha at 50% baseline)
        /// so light icons stay crisp over both light and dark remote screens.
        static func capsuleFill(translucency: Double) -> LinearGradient {
            let topAlpha = GlassTranslucency.scaleOverlayAlpha(143.0 / 255.0, translucency: translucency, minFactor: 0.45)
            let midAlpha = GlassTranslucency.scaleOverlayAlpha(158.0 / 255.0, translucency: translucency, minFactor: 0.45)
            let botAlpha = GlassTranslucency.scaleOverlayAlpha(171.0 / 255.0, translucency: translucency, minFactor: 0.45)
            return LinearGradient(
                stops: [
                    .init(color: Color(red: 26.0 / 255.0, green: 30.0 / 255.0, blue: 42.0 / 255.0).opacity(topAlpha), location: 0.0),
                    .init(color: Color(red: 18.0 / 255.0, green: 22.0 / 255.0, blue: 32.0 / 255.0).opacity(midAlpha), location: 0.48),
                    .init(color: Color(red: 12.0 / 255.0, green: 16.0 / 255.0, blue: 24.0 / 255.0).opacity(botAlpha), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }

        /// Unified dark obsidian base tint for iOS 26 `floatingGlass` capsule controls (`0x9E121620`).
        static let capsuleGlassTint = Color(red: 18.0 / 255.0, green: 22.0 / 255.0, blue: 32.0 / 255.0)
            .opacity(158.0 / 255.0)

        /// Crisp light ink on dark obsidian floating capsule (`0xE8FFFFFF`).
        static let capsuleIdleInk = Color.white.opacity(232.0 / 255.0)
        /// Active icon ink on dark obsidian floating capsule (`0xFF66B5FF`).
        static let capsuleActiveInk = Color(red: 102.0 / 255.0, green: 181.0 / 255.0, blue: 255.0 / 255.0)
        /// Separator hairline on dark obsidian floating capsule (`0x3DFFFFFF`).
        static let capsuleSep = Color.white.opacity(61.0 / 255.0)

        /// Subtle top sheen on awake dark obsidian floating capsule.
        static let capsuleTopSheen = LinearGradient(
            stops: [
                .init(color: Color.white.opacity(31.0 / 255.0), location: 0.0),
                .init(color: Color.white.opacity(8.0 / 255.0), location: 0.34),
                .init(color: Color.clear, location: 0.56),
                .init(color: Color.white.opacity(16.0 / 255.0), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )

        /// Floating capsule awake rim: soft diagonal specular glass rim without harsh end-cap glare.
        static let capsuleAwakeRim = LinearGradient(
            stops: [
                .init(color: Color.white.opacity(102.0 / 255.0), location: 0.0),
                .init(color: Color.white.opacity(32.0 / 255.0), location: 0.34),
                .init(color: Color.white.opacity(15.0 / 255.0), location: 0.64),
                .init(color: Color.white.opacity(61.0 / 255.0), location: 1.0),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        /// Floating capsule idle-dimmed rim: restrained 13% uniform hairline (`0x22FFFFFF`).
        static let capsuleDimmedRim = Color.white.opacity(34.0 / 255.0)

        static let lightRim = LinearGradient(
            stops: [
                .init(color: Color.white.opacity(0.96), location: 0.0),
                .init(color: Color(red: 15.0 / 255.0, green: 23.0 / 255.0, blue: 42.0 / 255.0).opacity(0.08), location: 0.34),
                .init(color: Color(red: 15.0 / 255.0, green: 23.0 / 255.0, blue: 42.0 / 255.0).opacity(0.12), location: 0.64),
                .init(color: Color.white.opacity(0.85), location: 1.0),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        static let lensDarkFill = LinearGradient(
            stops: [
                .init(color: Color.white.opacity(0.26), location: 0.0),
                .init(color: Color.white.opacity(0.15), location: 0.55),
                .init(color: Color(red: 77.0 / 255.0, green: 163.0 / 255.0, blue: 255.0 / 255.0).opacity(0.18), location: 1.0),
            ],
            startPoint: .top,
            endPoint: .bottom
        )

        static let lensDarkGlow = LinearGradient(
            colors: [
                Color(red: 90.0 / 255.0, green: 200.0 / 255.0, blue: 250.0 / 255.0).opacity(0.18),
                Color(red: 77.0 / 255.0, green: 163.0 / 255.0, blue: 255.0 / 255.0).opacity(0.08),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        static let lensLightFill = LinearGradient(
            colors: [
                Color.white.opacity(0.88),
                Color.white.opacity(0.70),
            ],
            startPoint: .top,
            endPoint: .bottom
        )

        static let lensDarkRim = LinearGradient(
            stops: [
                .init(color: Color.white.opacity(0.60), location: 0.0),
                .init(color: Color(red: 90.0 / 255.0, green: 200.0 / 255.0, blue: 250.0 / 255.0).opacity(0.28), location: 0.48),
                .init(color: Color.white.opacity(0.18), location: 1.0),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        static let lensLightRim = LinearGradient(
            colors: [Color.white, Color.white.opacity(0.72)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        static let activeAccentDark = Color(red: 90.0 / 255.0, green: 200.0 / 255.0, blue: 250.0 / 255.0)
        static let activeAccentLight = Color(red: 0.0 / 255.0, green: 122.0 / 255.0, blue: 255.0 / 255.0)
        static let inactiveInkDark = Color.white.opacity(0.56)
        static let inactiveInkLight = Color(red: 15.0 / 255.0, green: 23.0 / 255.0, blue: 42.0 / 255.0).opacity(0.54)
    }
}

extension View {
    /// Tahoe Air Liquid Glass container: ultra-thin low-haze glass + diagonal optical specular rim + airy shadow.
    @ViewBuilder
    func airLiquidGlass<S: InsettableShape>(in shape: S, dark: Bool, interactive: Bool = false) -> some View {
        let shadowColor = dark
            ? Color.black.opacity(0.36)
            : Color(red: 15.0 / 255.0, green: 23.0 / 255.0, blue: 42.0 / 255.0).opacity(0.14)
        if supportsLiquidGlass {
            self
                .overlay {
                    shape
                        .strokeBorder(dark ? Theme.AirGlass.darkRim : Theme.AirGlass.lightRim, lineWidth: 1.0)
                        .allowsHitTesting(false)
                }
                .floatingGlass(in: shape, interactive: interactive)
                .shadow(color: shadowColor, radius: 18, y: 8)
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .background(dark ? Theme.AirGlass.darkFill : Theme.AirGlass.lightFill, in: shape)
                .overlay {
                    shape
                        .fill(dark ? Theme.AirGlass.darkSheen : Theme.AirGlass.lightSheen)
                        .allowsHitTesting(false)
                }
                .overlay {
                    shape
                        .strokeBorder(dark ? Theme.AirGlass.darkRim : Theme.AirGlass.lightRim, lineWidth: 1.1)
                        .allowsHitTesting(false)
                }
                .shadow(color: shadowColor, radius: 18, y: 8)
        }
    }
}

/// Tactile press-down button style matching Android's `liquidPress` (`70ms` down, `spring(0.66, 460)` release).
struct LiquidPressButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.962
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? pressedScale : 1)
            .animation(
                reduceMotion
                    ? nil
                    : (configuration.isPressed ? Theme.Motion.liquidPressDown : Theme.Motion.liquidPressRelease),
                value: configuration.isPressed
            )
    }
}
