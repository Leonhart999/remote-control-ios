import UIKit

enum FeedbackHapticStyle {
    case light
    case medium
    case heavy
    case soft
    case rigid
    case selection
    case notificationSuccess
}

@MainActor
private enum FeedbackHapticEngine {
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let selection = UISelectionFeedbackGenerator()
    private static let notification = UINotificationFeedbackGenerator()

    static func trigger(style: FeedbackHapticStyle, intensity: CGFloat) {
        switch style {
        case .light:
            light.prepare()
            light.impactOccurred(intensity: intensity)
        case .medium:
            medium.prepare()
            medium.impactOccurred(intensity: intensity)
        case .heavy:
            heavy.prepare()
            heavy.impactOccurred(intensity: intensity)
        case .soft:
            soft.prepare()
            soft.impactOccurred(intensity: intensity)
        case .rigid:
            rigid.prepare()
            rigid.impactOccurred(intensity: intensity)
        case .selection:
            selection.prepare()
            selection.selectionChanged()
        case .notificationSuccess:
            notification.prepare()
            notification.notificationOccurred(.success)
        }
    }
}

/// Fires a tactile feedback event respecting the user's configured `HapticLevel` and `FeedbackHapticStyle`.
func playFeedbackHaptic(level: HapticLevel, style: FeedbackHapticStyle = .medium) {
    let intensity: CGFloat
    switch level {
    case .off:
        return
    case .light:
        intensity = 0.34
    case .medium:
        intensity = 0.67
    case .strong:
        intensity = 1.00
    }

    if Thread.isMainThread {
        MainActor.assumeIsolated { FeedbackHapticEngine.trigger(style: style, intensity: intensity) }
    } else {
        DispatchQueue.main.async { FeedbackHapticEngine.trigger(style: style, intensity: intensity) }
    }
}

/// Plays an immediate single-pulse sample haptic when cycling a haptic level pill to a non-off tier.
func previewFeedbackHaptic(level: HapticLevel) {
    guard level != .off else { return }
    playFeedbackHaptic(level: level, style: .medium)
}
