import SwiftUI
import UIKit

/// Short message at the bottom of the screen styled in Scheme B dark obsidian frosted glass
/// matching Android's fullscreen FloatingGlass toast; the whole layer ignores touches.
struct SessionToast: View {
    let message: String?
    /// True while the scroll wheel is on screen; lifts the toast above it so the two glass shapes never overlap.
    var clearsWheel = false
    /// Height covered at the bottom (the software keyboard); the toast sits above it.
    var bottomObstruction: CGFloat = 0

    @AppStorage(GlassTranslucency.storageKey) private var glassTranslucency = GlassTranslucency.defaultValue
    @AppStorage(GlassBlur.storageKey) private var glassBlur = GlassBlur.defaultValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Presentation {
        let title: String?
        let detail: String
        let symbol: String
        let tint: Color

        static func make(message: String) -> Presentation {
            let entries: [(String, String, String, Color)] = [
                ("触控板：", "触控板", "computermouse.fill", .cyan),
                ("Trackpad: ", "Trackpad", "computermouse.fill", .cyan),
                ("直触：", "直触", "hand.point.up.left.fill", .orange),
                ("Touch: ", "Touch", "hand.point.up.left.fill", .orange),
                ("原生触控：", "原生触控", "hand.draw.fill", .purple),
                ("Native touch: ", "Native touch", "hand.draw.fill", .purple)
            ]
            for (prefix, title, symbol, tint) in entries where message.hasPrefix(prefix) {
                let detail = String(message.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                return Presentation(title: title, detail: detail.isEmpty ? message : detail, symbol: symbol, tint: tint)
            }
            return Presentation(title: nil, detail: message, symbol: "info.circle.fill", tint: .white)
        }
    }

    var body: some View {
        GlassGroup {
            if let message {
                toastPill(message)
                    .glassMaterializeTransition(
                        fallback: reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
                    )
            }
        }
        .animation(reduceMotion ? Theme.Motion.fade : Theme.Motion.quick, value: message)
        // One-parameter onChange: the iOS 17 variants are unavailable on the iOS 16 target.
        .onChange(of: message) { newValue in
            guard let newValue else { return }
            UIAccessibility.post(notification: .announcement, argument: newValue)
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.bottom, (clearsWheel ? Self.wheelClearance : Self.bottomInset) + bottomObstruction)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .allowsHitTesting(false)
    }

    private func toastPill(_ message: String) -> some View {
        let presentation = Presentation.make(message: message)
        let content = HStack(alignment: .center, spacing: 11) {
            Image(systemName: presentation.symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(presentation.tint)
                .frame(width: 25, height: 25)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: presentation.title == nil ? 0 : 2) {
                if let title = presentation.title {
                    Text(title)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(Color.white.opacity(0.98))
                        .lineLimit(1)
                }
                Text(presentation.detail)
                    .font(presentation.title == nil ? .headline.weight(.medium) : .subheadline)
                    .foregroundStyle(Color.white.opacity(presentation.title == nil ? 0.98 : 0.78))
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: 420, alignment: .leading)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(message))

        return Group {
            if #available(iOS 26.0, *) {
                content
                    .glassEffect(.regular.tint(presentation.tint.opacity(0.16)), in: Capsule())
                    .environment(\.colorScheme, .dark)
            } else {
                content
                    .background {
                        ZStack {
                            ContinuousGlassBlur(blur: glassBlur).clipShape(Capsule())
                            Capsule().fill(Theme.AirGlass.capsuleFill(translucency: glassTranslucency))
                        }
                    }
                    .overlay {
                        Capsule()
                            .fill(Theme.AirGlass.capsuleTopSheen)
                            .allowsHitTesting(false)
                    }
                    .overlay {
                        Capsule()
                            .strokeBorder(Theme.AirGlass.capsuleAwakeRim, lineWidth: 0.9)
                            .allowsHitTesting(false)
                    }
            }
        }
        .shadow(color: Color.black.opacity(0.32), radius: 12, y: 5)
    }

    /// Distance from the bottom edge, matching Android's bottom toast position.
    private static let bottomInset: CGFloat = 28
    /// Wheel bottom padding + wheel height + a small gap.
    private static let wheelClearance: CGFloat = Theme.Spacing.xl + Theme.Size.wheel + Theme.Spacing.m
}
