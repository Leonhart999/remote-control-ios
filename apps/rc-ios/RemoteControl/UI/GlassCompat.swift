import SwiftUI
import UIKit

/// Scrub a single native backdrop effect instead of cross-fading full-radius materials.
struct ContinuousGlassBlur: UIViewRepresentable {
    let blur: Double
    var style: UIBlurEffect.Style = .systemUltraThinMaterialDark

    @MainActor
    final class Coordinator {
        private var animator: UIViewPropertyAnimator?
        private var style: UIBlurEffect.Style?

        func update(_ view: UIVisualEffectView, style: UIBlurEffect.Style, fraction: CGFloat) {
            guard fraction > 0.001 else {
                reset(view)
                return
            }
            if self.style != style || animator?.state != .active {
                reset(view)
                let animator = UIViewPropertyAnimator(duration: 1, curve: .linear) {
                    view.effect = UIBlurEffect(style: style)
                }
                animator.pauseAnimation()
                self.animator = animator
                self.style = style
            }
            animator?.fractionComplete = fraction
        }

        func reset(_ view: UIVisualEffectView) {
            if let animator { Self.stop(animator) }
            animator = nil
            view.effect = nil
        }

        private static func stop(_ animator: UIViewPropertyAnimator) {
            if animator.state == .active { animator.stopAnimation(true) }
            if animator.state == .stopped { animator.finishAnimation(at: .current) }
        }

        deinit {
            if let animator {
                // Keep it alive until UIKit can dispose of it on the main actor.
                Task { @MainActor in Coordinator.stop(animator) }
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIVisualEffectView {
        let view = UIVisualEffectView(effect: nil)
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: UIVisualEffectView, context: Context) {
        context.coordinator.update(view, style: style, fraction: GlassBlur.fraction(for: blur))
    }

    static func dismantleUIView(_ view: UIVisualEffectView, coordinator: Coordinator) {
        coordinator.reset(view)
    }
}

private struct FloatingGlassModifier<S: Shape>: ViewModifier {
    let shape: S
    let tint: Color?
    @Environment(\.colorScheme) var colorScheme
    @AppStorage(GlassTranslucency.storageKey) var translucency = GlassTranslucency.defaultValue
    @AppStorage(GlassBlur.storageKey) var glassBlur = GlassBlur.defaultValue

    func body(content: Content) -> some View {
        let boost = GlassTranslucency.opaqueBoost(for: translucency)
        content.background {
            ZStack {
                ContinuousGlassBlur(blur: glassBlur, style: colorScheme == .dark ? .systemUltraThinMaterialDark : .systemUltraThinMaterial)
                    .clipShape(shape)
                if boost > 0 {
                    shape.fill(Theme.Colors.surface.opacity(boost))
                }
                if let tint {
                    shape.fill(tint.opacity(GlassTranslucency.tintOpacity(for: translucency)))
                }
            }
        }
    }
}

extension View {
    /// An adjustable frosted backdrop; the foreground control handles interaction.
    func floatingGlass<S: Shape>(in shape: S, interactive _: Bool = false, tint: Color? = nil) -> some View {
        modifier(FloatingGlassModifier(shape: shape, tint: tint))
    }

    /// `glassEffectID` on iOS 26 and later; no-op before.
    @ViewBuilder
    func glassID(_ id: String, in namespace: Namespace.ID) -> some View {
        if #available(iOS 26.0, *) {
            glassEffectID(id, in: namespace)
        } else {
            self
        }
    }

    /// Glass materializes in and out on iOS 26 and later; earlier systems use `fallback`.
    @ViewBuilder
    func glassMaterializeTransition(fallback: AnyTransition = .opacity) -> some View {
        if #available(iOS 26.0, *) {
            glassEffectTransition(.materialize)
        } else {
            transition(fallback)
        }
    }

    /// `.glass` / `.glassProminent` buttons on iOS 26 and later, bordered buttons before.
    @ViewBuilder
    func glassButtonStyle(prominent: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            if prominent {
                buttonStyle(.glassProminent)
            } else {
                buttonStyle(.glass)
            }
        } else if prominent {
            buttonStyle(.borderedProminent)
        } else {
            buttonStyle(.bordered)
        }
    }
}

/// `GlassEffectContainer` on iOS 26 and later, plain content before. Put nearby custom glass
/// in one group so the shapes sample the same region and can morph into each other.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat?
    @ViewBuilder var content: Content

    init(spacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// True when Liquid Glass is available, for the few layouts that differ (separate glass
/// buttons on 26+, one material capsule before).
var supportsLiquidGlass: Bool {
    if #available(iOS 26.0, *) { return true }
    return false
}
