import SwiftUI
import UIKit

enum AppAppearance: String {
    case system, light, dark

    static let storageKey = "appAppearance"

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }

    /// SwiftUI does not always reset a presented sheet when preferredColorScheme goes back to
    /// nil, so the windows carry the choice too; their presentations follow them.
    @MainActor
    func applyToWindows() {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows where window.overrideUserInterfaceStyle != interfaceStyle {
                window.overrideUserInterfaceStyle = interfaceStyle
            }
        }
    }
}

/// Global glass translucency (0 = richer/more opaque, 50 = scaling baseline, 100 = clearer; default = 37).
enum GlassTranslucency {
    static let storageKey = "glassTranslucency"
    static let scaleBaseline: Double = 50
    static let defaultValue: Double = 37

    static func clamped(_ value: Double) -> Double {
        min(max(value, 0), 100)
    }

    /// Scales a glass overlay alpha from user translucency (0..100), anchored at `scaleBaseline` (50).
    /// 50 preserves `baseAlpha` verbatim; lower values interpolate up to `maxAlpha`;
    /// higher values reduce opacity down to `baseAlpha * minFactor`.
    static func scaleOverlayAlpha(
        _ baseAlpha: Double,
        translucency: Double,
        maxAlpha: Double = 1.0,
        minFactor: Double = 0.28
    ) -> Double {
        let t = clamped(translucency)
        if t == scaleBaseline { return baseAlpha }
        if t < scaleBaseline {
            let k = (scaleBaseline - t) / scaleBaseline
            return min(max(baseAlpha + (maxAlpha - baseAlpha) * k, 0), maxAlpha)
        }
        let k = (t - scaleBaseline) / (100 - scaleBaseline)
        return min(max(baseAlpha * (1.0 - (1.0 - minFactor) * k), 0), maxAlpha)
    }

    /// Extra surface tint opacity when translucency drops below the 50% baseline (0 at 50..100, up to 1.0 at 0).
    static func opaqueBoost(for translucency: Double) -> Double {
        let t = clamped(translucency)
        guard t < scaleBaseline else { return 0 }
        return (scaleBaseline - t) / scaleBaseline
    }

    /// Scales an explicit tint color opacity (0.55 baseline at 50, up to 1.0 at 0, down to 0.30 at 100).
    static func tintOpacity(for translucency: Double) -> Double {
        let t = clamped(translucency)
        if t == scaleBaseline { return 0.55 }
        if t < scaleBaseline {
            return 0.55 + ((scaleBaseline - t) / scaleBaseline) * 0.45
        }
        return 0.55 - ((t - scaleBaseline) / (100 - scaleBaseline)) * 0.25
    }
}

/// Global glass blur intensity (0 = crystal clear / no frost, 50 = scaling baseline, 100 = heavy frost; default = 25).
enum GlassBlur {
    static let storageKey = "glass_blur"
    static let scaleBaseline: Double = 50
    static let defaultValue: Double = 25

    static func clamped(_ value: Double) -> Double {
        min(max(value, 0), 100)
    }

    static func fraction(for blur: Double) -> CGFloat {
        CGFloat(clamped(blur) / 100) * MobileUiTokens.maxBlurFraction
    }
}

/// Apply at a presentation boundary so its native controls and backdrop share the same style.
struct AppAppearanceModifier: ViewModifier {
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.system

    func body(content: Content) -> some View {
        content
            .preferredColorScheme(appearance.colorScheme)
            .onAppear { appearance.applyToWindows() }
            // One-parameter onChange: the iOS 17 variants are unavailable on the iOS 16 target.
            .onChange(of: appearance) { value in value.applyToWindows() }
    }
}
