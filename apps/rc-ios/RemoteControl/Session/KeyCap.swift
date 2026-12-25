import SwiftUI

/// A shortcut pill; repeating keys share the full keyboard’s hold timing.
struct KeyCap: View {
    let key: KeyBar.Key
    let state: ModifierState
    let action: () -> Void
    /// Locks a modifier key at once; offered as the accessibility action 锁定.
    var onLock: () -> Void = {}

    @State private var didRepeat = false
    @State private var repeater: KeyRepeater?

    var body: some View {
        Button {
            if didRepeat {
                didRepeat = false
                return
            }
            action()
        } label: {
            Pill(key: key, state: state)
        }
        .buttonStyle(
            KeyCapPressStyle(
                repeats: key.repeats,
                onPressChanged: { pressing in
                    handlePressChange(pressing)
                }
            )
        )
        .onDisappear { stopRepeat() }
        .accessibilityLabel(key.spoken ?? key.label)
        .accessibilityHint(key.mod ? KeyCap.modifierHint : "")
        .accessibilityValue(key.mod ? KeyCap.stateName(state) : "")
        .accessibilityAddTraits(state != .off ? AccessibilityTraits.isSelected : AccessibilityTraits())
        .modifier(KeyCap.LockAction(enabled: key.mod && state != .locked, lock: onLock))
    }

    /// Shared face for tapped, repeatable, and held modifier shortcuts.
    struct Pill: View {
        let key: KeyBar.Key
        let state: ModifierState
        @Environment(\.verticalSizeClass) private var verticalSizeClass

        private var slim: Bool { verticalSizeClass == .compact }
        private static let danger = Color(red: 1, green: 69 / 255, blue: 58 / 255)
        private var fill: Color {
            switch state {
            case .locked: return KeyCap.activeFill
            case .armed: return .white.opacity(0x47 / 255)
            case .off: return key.danger ? Self.danger.opacity(0x29 / 255) : .white.opacity(0x1A / 255)
            }
        }
        private var border: Color {
            switch state {
            case .locked: return .white
            case .armed: return .white.opacity(0x8C / 255)
            case .off: return key.danger ? Self.danger.opacity(0x57 / 255) : .white.opacity(0x21 / 255)
            }
        }
        private var ink: Color {
            if state == .locked { return Theme.ControlCenter.inkDark }
            return key.danger ? Color(red: 1, green: 105 / 255, blue: 97 / 255) : .white
        }

        var body: some View {
            Group {
                if let symbol = key.symbol { Image(systemName: symbol) }
                else { Text(key.label) }
            }
            .font(.system(size: slim ? 11 : 12, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(ink)
            .padding(.horizontal, slim ? 7 : 9)
            .frame(minWidth: slim ? 30 : 36)
            .frame(height: slim ? 26 : 32)
            .background(fill, in: Capsule())
            .overlay { Capsule().strokeBorder(border, lineWidth: 0.5) }
            .overlay(alignment: .bottom) {
                KeyCap.lockMark(state).colorMultiply(ink)
            }
            .contentShape(Capsule())
        }
    }

    static let activeFill = Color(red: 245 / 255, green: 245 / 255, blue: 247 / 255)

    private func handlePressChange(_ pressing: Bool) {
        guard key.repeats else { return }
        if pressing {
            didRepeat = false
            let r = KeyRepeater {
                didRepeat = true
                action()
            }
            repeater = r
            r.start()
        } else {
            stopRepeat()
        }
    }

    private func stopRepeat() {
        repeater?.stop()
        repeater = nil
    }

    static func fill(_ state: ModifierState) -> Color {
        switch state {
        case .off: return Theme.Colors.onGlassFill
        case .armed: return Theme.Colors.onGlassActive
        case .locked: return Color.accentColor.opacity(0.9)
        }
    }

    /// A short bar under a locked modifier, so locked and armed differ by more than colour.
    @ViewBuilder
    static func lockMark(_ state: ModifierState) -> some View {
        if state == .locked {
            Capsule()
                .fill(Color.white)
                .frame(width: 14, height: 3)
                .padding(.bottom, 4)
                .accessibilityHidden(true)
        }
    }

    /// Hints are read by VoiceOver, where a timed double tap cannot work: it names the
    /// 锁定 action instead.
    static let modifierHint = "轻点一次只对下一个键或点击生效；在操作菜单中选择“锁定”可一直按住，再点一次松开"

    /// The accessibility action 锁定 on a modifier key that is not locked yet.
    struct LockAction: ViewModifier {
        let enabled: Bool
        let lock: () -> Void

        @ViewBuilder
        func body(content: Content) -> some View {
            if enabled {
                content.accessibilityAction(named: Text("锁定"), lock)
            } else {
                content
            }
        }
    }

    static func stateName(_ state: ModifierState) -> String {
        switch state {
        case .off: return "未按下"
        case .armed: return "已按住（单次）"
        case .locked: return "已锁定按住"
        }
    }
}

/// Cooperates with horizontal `ScrollView` pan disambiguation while reporting press holds
/// for repeatable keys and applying subtle Android-parity press scale (`0.93`).
private struct KeyCapPressStyle: ButtonStyle {
    let repeats: Bool
    let onPressChanged: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1.0)
            .animation(.spring(response: 0.18, dampingFraction: 0.75), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { pressing in
                if repeats {
                    onPressChanged(pressing)
                }
            }
    }
}
