import SwiftUI
import UIKit

/// The full PC keyboard that unfolds under the key bar (Android's KeyBar.kt PC rows). Keys
/// fire on press like a real keyboard; arrows, Backspace and Delete repeat while held.
struct PcKeyboardView: View {
    @ObservedObject var modifiers: KeyModifiers
    /// The PC rows, or a Mac host's (`MacKeyboardLayout.rows`).
    var rows: [[PcKeyboardLayout.Key]] = PcKeyboardLayout.rows
    var hapticLevel: HapticLevel = .medium
    var onCollapse: (() -> Void)? = nil
    let onKey: (Int) -> Void

    @State private var capsOn = false

    static let gap: CGFloat = 5
    private static let capsLockScan = 0x3A

    var body: some View {
        VStack(spacing: Self.gap) {
            ForEach(rows.indices, id: \.self) { index in
                PcKeyRow(
                    keys: rows[index],
                    modifiers: modifiers,
                    capsOn: capsOn,
                    hapticLevel: hapticLevel,
                    onCollapse: index == 0 ? onCollapse : nil,
                    onToggleCaps: {
                        capsOn.toggle()
                        onKey(Self.capsLockScan)
                    },
                    onKey: onKey
                )
            }
        }
    }
}

private struct PcKeyRow: View {
    let keys: [PcKeyboardLayout.Key]
    @ObservedObject var modifiers: KeyModifiers
    let capsOn: Bool
    let hapticLevel: HapticLevel
    let onCollapse: (() -> Void)?
    let onToggleCaps: () -> Void
    let onKey: (Int) -> Void

    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private static let capsLockScan = 0x3A
    private static let collapseButtonWidth: CGFloat = 26
    private static let dividerWidth: CGFloat = 1
    private static let dividerLeadingPad: CGFloat = 3
    private static let dividerTrailingPad: CGFloat = 1

    var body: some View {
        GeometryReader { geo in
            let trailingReserve = collapseReservedWidth
            let keysTotalWidth = max(geo.size.width - trailingReserve, 1)
            HStack(spacing: PcKeyboardView.gap) {
                ForEach(keys) { key in
                    let isCaps = key.scan == Self.capsLockScan
                    let isLetter = key.label.count == 1 && key.label.first?.isLetter == true
                    let shifted = isLetter ? (modifiers.shiftActive != capsOn) : modifiers.shiftActive
                    let capState: ModifierState = key.modifier
                        ? modifiers.state(key.scan)
                        : (isCaps && capsOn ? .armed : .off)
                    PcKeyCap(
                        key: key,
                        shifted: shifted,
                        state: capState,
                        isCapsLock: isCaps,
                        capsOn: capsOn,
                        hapticLevel: hapticLevel,
                        isLocked: { modifiers.state(key.scan) == .locked },
                        onPress: { press(key, isCaps: isCaps) },
                        onModifierDown: { modifiers.modifierDown(key.scan) },
                        onModifierUp: { canceled, gesture in
                            modifiers.modifierUp(key.scan, canceled: canceled, gesture: gesture)
                        },
                        onLock: {
                            playFeedbackHaptic(level: hapticLevel, style: .medium)
                            modifiers.lock(key.scan)
                        }
                    )
                    .frame(width: width(of: key, total: keysTotalWidth))
                }
                if let onCollapse {
                    Rectangle()
                        .fill(Color.white.opacity(0.20))
                        .frame(width: Self.dividerWidth, height: rowHeight * 0.62)
                        .padding(.leading, Self.dividerLeadingPad)
                        .padding(.trailing, Self.dividerTrailingPad)
                        .accessibilityHidden(true)

                    Button {
                        playFeedbackHaptic(level: hapticLevel, style: .light)
                        onCollapse()
                    } label: {
                        Text("×")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color(red: 255.0 / 255.0, green: 133.0 / 255.0, blue: 125.0 / 255.0))
                            .frame(width: Self.collapseButtonWidth, height: rowHeight)
                            .background(
                                Theme.ControlCenter.dangerFill,
                                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(
                                        Color(red: 255.0 / 255.0, green: 69.0 / 255.0, blue: 58.0 / 255.0).opacity(0.30),
                                        lineWidth: 0.5
                                    )
                            }
                            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("收起电脑键盘")
                }
            }
        }
        .frame(height: rowHeight)
    }

    private var collapseReservedWidth: CGFloat {
        guard onCollapse != nil else { return 0 }
        // Gap before divider + divider padding + divider width + gap before button + button width.
        return PcKeyboardView.gap * 2
            + Self.dividerLeadingPad
            + Self.dividerWidth
            + Self.dividerTrailingPad
            + Self.collapseButtonWidth
    }

    /// 38 pt rows, 30 pt in a short landscape window.
    private var rowHeight: CGFloat { verticalSizeClass == .compact ? 30 : 38 }

    private func width(of key: PcKeyboardLayout.Key, total: CGFloat) -> CGFloat {
        var sum: Double = 0
        for k in keys { sum += k.width }
        let free = total - PcKeyboardView.gap * CGFloat(max(keys.count - 1, 0))
        return max(free * CGFloat(key.width / max(sum, 1)), 1)
    }

    private func press(_ key: PcKeyboardLayout.Key, isCaps: Bool) {
        if key.modifier {
            modifiers.toggle(key.scan)
        } else if isCaps {
            onToggleCaps()
        } else {
            onKey(key.scan)
        }
    }
}

/// A key that fires when the finger goes down and, for `repeats` keys, keeps firing while held.
/// Modifier keys track press/release with gesture generation guard for hold-to-chord, 380 ms
/// long-hold cancel, double-tap lock haptic, and Windows Win-key lone short-tap.
private struct PcKeyCap: View {
    let key: PcKeyboardLayout.Key
    let shifted: Bool
    let state: ModifierState
    let isCapsLock: Bool
    let capsOn: Bool
    let hapticLevel: HapticLevel
    let isLocked: () -> Bool
    let onPress: () -> Void
    let onModifierDown: () -> Int64
    let onModifierUp: (_ canceled: Bool, _ gesture: Int64) -> Void
    /// Locks a modifier key at once (accessibility action 锁定).
    let onLock: () -> Void

    @State private var pressed = false
    @State private var activeGesture: Int64?
    @State private var repeater: KeyRepeater?
    /// Resets to false when the gesture ends or is cancelled; `onEnded` is skipped on cancel.
    @GestureState private var touching = false

    var body: some View {
        Text(key.label(shifted: shifted))
            .font(.system(size: 13, weight: state != .off ? .semibold : .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(fill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(alignment: .bottom) {
                if isCapsLock && capsOn {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 4, height: 4)
                        .padding(.bottom, 3)
                        .accessibilityHidden(true)
                } else {
                    KeyCap.lockMark(state)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($touching) { _, state, _ in state = true }
                    .onChanged { _ in
                        guard !pressed else { return }
                        pressed = true
                        playFeedbackHaptic(level: hapticLevel, style: .selection)
                        if key.modifier {
                            activeGesture = onModifierDown()
                        } else {
                            onPress()
                            if key.repeats {
                                let r = KeyRepeater(action: onPress)
                                r.start()
                                repeater = r
                            }
                        }
                    }
                    .onEnded { _ in release(canceled: false) }
            )
            .onChange(of: touching) { down in
                if !down { release(canceled: true) }
            }
            .onDisappear { release(canceled: true) }
            .accessibilityElement()
            .accessibilityLabel(key.spoken ?? key.label(shifted: shifted))
            .accessibilityValue(
                key.modifier
                    ? KeyCap.stateName(state)
                    : (isCapsLock ? (capsOn ? "已开启" : "已关闭") : "")
            )
            .accessibilityHint(key.modifier ? KeyCap.modifierHint : "")
            .accessibilityAddTraits(state != .off ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction {
                if key.modifier {
                    let wasLocked = isLocked()
                    onPress()
                    if !wasLocked && isLocked() {
                        playFeedbackHaptic(level: hapticLevel, style: .medium)
                    }
                } else {
                    onPress()
                }
            }
            .modifier(KeyCap.LockAction(enabled: key.modifier && state != .locked, lock: onLock))
    }

    private func release(canceled: Bool) {
        pressed = false
        repeater?.stop()
        repeater = nil
        if key.modifier, let gesture = activeGesture {
            activeGesture = nil
            let wasLocked = isLocked()
            onModifierUp(canceled, gesture)
            if !wasLocked && isLocked() {
                playFeedbackHaptic(level: hapticLevel, style: .medium)
            }
        }
    }

    private var fill: Color {
        if state != .off { return KeyCap.fill(state) }
        return pressed ? Color.primary.opacity(0.24) : Theme.Colors.onGlassFill
    }
}

/// Repeats a key after Android's `KEY_REPEAT_INITIAL_DELAY_MS` (320 ms) with an accelerating
/// ramp from 110 ms down to 55 ms (`(110 - step * 11).coerceAtLeast(55)`).
final class KeyRepeater: NSObject {
    static let initialDelay: TimeInterval = 0.32

    static func interval(for step: Int) -> TimeInterval {
        max(0.055, 0.110 - Double(step) * 0.011)
    }

    private let action: () -> Void
    private var timer: Timer?
    private var step = 0

    init(action: @escaping () -> Void) {
        self.action = action
    }

    func start() {
        stop()
        timer = Timer.scheduledTimer(
            timeInterval: Self.initialDelay,
            target: self,
            selector: #selector(tick),
            userInfo: nil,
            repeats: false
        )
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        step = 0
    }

    @objc private func tick() {
        action()
        let nextDelay = Self.interval(for: step)
        step += 1
        timer = Timer.scheduledTimer(
            timeInterval: nextDelay,
            target: self,
            selector: #selector(tick),
            userInfo: nil,
            repeats: false
        )
    }
}
