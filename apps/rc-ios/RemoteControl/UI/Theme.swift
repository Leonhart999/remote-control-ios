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
        static let inner: CGFloat = 16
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
    }

    /// Apple iOS 26 Dark Liquid Glass tokens for the SLIM-G6-A session control center & capsule.
    /// Pure-white active fills with `#141519` dark ink — zero blue accent.
    enum ControlCenter {
        static let inkDark = Color(red: 20.0 / 255.0, green: 21.0 / 255.0, blue: 25.0 / 255.0)
        static let activeFill = Color.white
        static let sheetTop = Color(red: 24.0 / 255.0, green: 28.0 / 255.0, blue: 38.0 / 255.0).opacity(0.68)
        static let sheetBottom = Color(red: 13.0 / 255.0, green: 17.0 / 255.0, blue: 25.0 / 255.0).opacity(0.78)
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
                .init(color: Color.white.opacity(0.48), location: 0.0),
                .init(color: Color.white.opacity(0.12), location: 0.38),
                .init(color: Color.white.opacity(0.04), location: 0.62),
                .init(color: Color.white.opacity(0.28), location: 1.0),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}
