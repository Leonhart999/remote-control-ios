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
        Text(message)
            .font(.system(size: 13.5, weight: .medium))
            .foregroundStyle(Color.white.opacity(0.96))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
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
            .shadow(color: Color.black.opacity(0.32), radius: 12, y: 5)
    }

    /// Distance from the bottom edge, matching Android's bottom toast position.
    private static let bottomInset: CGFloat = 28
    /// Wheel bottom padding + wheel height + a small gap.
    private static let wheelClearance: CGFloat = Theme.Spacing.xl + Theme.Size.wheel + Theme.Spacing.m
}
