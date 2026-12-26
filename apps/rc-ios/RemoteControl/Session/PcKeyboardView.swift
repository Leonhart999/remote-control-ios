import Combine
import SwiftUI
import UIKit

/// Coordinates physical key holds, auto-repeat timers, and modifier chords for `PcKeyboardView`.
final class PcKeyboardController: ObservableObject {
    static let capsLockScan = 0x3A

    @Published private(set) var pressedScans: Set<Int> = []
    @Published private(set) var capsOn = false

    weak var model: AppModel?
    weak var modifiers: KeyModifiers?
    var beforeRemoteInput: () -> Void = {}

    private var heldCounts: [Int: Int] = [:]
    private var pendingArmedRelease = false
    private var repeaters: [Int: KeyRepeater] = [:]

    func isPressed(_ scan: Int) -> Bool {
        pressedScans.contains(scan)
    }

    private var hasHeldOrdinaryKey: Bool {
        heldCounts.keys.contains { $0 != Self.capsLockScan }
    }

    func keyDown(_ key: PcKeyboardLayout.Key, hapticLevel: HapticLevel) {
        guard model?.canSendSessionInput == true else { return }
        if key.modifier {
            playFeedbackHaptic(level: hapticLevel, style: .selection)
            modifiers?.beginTouchModifier(key.scan)
            return
        }
        playFeedbackHaptic(level: hapticLevel, style: .selection)
        let count = heldCounts[key.scan, default: 0]
        heldCounts[key.scan] = count + 1
        let isOrdinary = key.scan != Self.capsLockScan
        if isOrdinary {
            pendingArmedRelease = true
            modifiers?.markTouchModifiersUsed()
            modifiers?.latchArmedForHold()
        }
        if count == 0 {
            if key.scan == Self.capsLockScan {
                capsOn.toggle()
            }
            beforeRemoteInput()
            model?.sendKey(key.scan, down: true)
            pressedScans.insert(key.scan)
            if key.repeats {
                startRepeater(for: key.scan)
            }
        }
    }

    func keyUp(_ key: PcKeyboardLayout.Key, cancelled: Bool) {
        if key.modifier {
            modifiers?.endTouchModifier(key.scan, cancelled: cancelled)
            return
        }
        guard let count = heldCounts[key.scan], count > 0 else { return }
        if count > 1 {
            heldCounts[key.scan] = count - 1
            return
        }
        heldCounts.removeValue(forKey: key.scan)
        stopRepeater(for: key.scan)
        pressedScans.remove(key.scan)
        model?.sendKey(key.scan, down: false)
        if key.scan != Self.capsLockScan && pendingArmedRelease && !hasHeldOrdinaryKey {
            pendingArmedRelease = false
            modifiers?.releaseArmed()
        }
    }

    /// Atomic tap for VoiceOver activation where hold/release gestures are not used.
    func tapForAccessibility(_ key: PcKeyboardLayout.Key) {
        if key.modifier {
            modifiers?.toggle(key.scan)
            return
        }
        guard model?.canSendSessionInput == true else { return }
        beforeRemoteInput()
        if key.scan == Self.capsLockScan {
            capsOn.toggle()
            model?.sendKey(key.scan, down: true)
            model?.sendKey(key.scan, down: false)
        } else {
            modifiers?.fireKey(key.scan)
        }
    }

    /// Releases all held ordinary keys and touch-held modifiers, stopping all repeat timers.
    func releaseAll() {
        stopAllRepeaters()
        let scans = heldCounts.keys.sorted()
        let shouldReleaseArmed = pendingArmedRelease
        heldCounts.removeAll()
        pendingArmedRelease = false
        if !pressedScans.isEmpty { pressedScans.removeAll() }
        for scan in scans { model?.sendKey(scan, down: false) }
        if shouldReleaseArmed {
            modifiers?.releaseArmed()
        }
        modifiers?.releaseTouchModifiers()
    }

    /// Host already released everything (`onReleasedAll` / `onPictureChange`): clear local state only.
    func forget() {
        stopAllRepeaters()
        heldCounts.removeAll()
        pendingArmedRelease = false
        if !pressedScans.isEmpty { pressedScans.removeAll() }
    }

    private func startRepeater(for scan: Int) {
        stopRepeater(for: scan)
        let repeater = KeyRepeater { [weak self] in
            guard let self, self.model?.canSendSessionInput == true, (self.heldCounts[scan] ?? 0) > 0 else {
                self?.stopRepeater(for: scan)
                return false
            }
            self.model?.sendKey(scan, down: true)
            return true
        }
        repeaters[scan] = repeater
        repeater.start()
    }

    private func stopRepeater(for scan: Int) {
        repeaters.removeValue(forKey: scan)?.stop()
    }

    private func stopAllRepeaters() {
        for r in repeaters.values { r.stop() }
        repeaters.removeAll()
    }
}

/// The full PC/Mac keyboard that unfolds under the key bar (Android's KeyBar.kt PC rows).
/// Multi-touch holds send true physical KeyDown/KeyUp and accelerating KeyDown auto-repeat.
struct PcKeyboardView: View {
    @ObservedObject var modifiers: KeyModifiers
    @ObservedObject var controller: PcKeyboardController
    var isMac: Bool = false
    /// The PC rows, or a Mac host's (`MacKeyboardLayout.rows`).
    var rows: [[PcKeyboardLayout.Key]] = PcKeyboardLayout.rows
    var hapticLevel: HapticLevel = .medium
    var onCollapse: (() -> Void)? = nil

    @Environment(\.verticalSizeClass) private var verticalSizeClass

    static let gap: CGFloat = 5
    static let collapseButtonWidth: CGFloat = 26
    static let dividerWidth: CGFloat = 1
    static let dividerLeadingPad: CGFloat = 3
    static let dividerTrailingPad: CGFloat = 1
    static let collapseReservedWidth: CGFloat = gap * 2 + dividerLeadingPad + dividerWidth + dividerTrailingPad + collapseButtonWidth

    /// 38 pt rows, 30 pt in a short landscape window.
    private var rowHeight: CGFloat { verticalSizeClass == .compact ? 30 : 38 }

    var body: some View {
        VStack(spacing: Self.gap) {
            ForEach(rows.indices, id: \.self) { index in
                PcKeyRow(
                    keys: rows[index],
                    rowHeight: rowHeight,
                    modifiers: modifiers,
                    controller: controller,
                    hapticLevel: hapticLevel,
                    onCollapse: index == 0 ? onCollapse : nil
                )
            }
        }
        .overlay {
            PcKeyboardTouchSurface(
                isMac: isMac,
                rows: rows,
                rowHeight: rowHeight,
                gap: Self.gap,
                firstRowTrailingReserve: onCollapse != nil ? Self.collapseReservedWidth : 0,
                onKeyDown: { key in controller.keyDown(key, hapticLevel: hapticLevel) },
                onKeyUp: { key, cancelled in controller.keyUp(key, cancelled: cancelled) }
            )
            .accessibilityHidden(true)
        }
        .onDisappear { controller.releaseAll() }
    }
}

private struct PcKeyRow: View {
    let keys: [PcKeyboardLayout.Key]
    let rowHeight: CGFloat
    @ObservedObject var modifiers: KeyModifiers
    @ObservedObject var controller: PcKeyboardController
    let hapticLevel: HapticLevel
    let onCollapse: (() -> Void)?

    var body: some View {
        GeometryReader { geo in
            let trailingReserve = onCollapse != nil ? PcKeyboardView.collapseReservedWidth : 0
            let keysTotalWidth = max(geo.size.width - trailingReserve, 1)
            HStack(spacing: PcKeyboardView.gap) {
                ForEach(keys) { key in
                    let isCaps = key.scan == PcKeyboardController.capsLockScan
                    let isLetter = key.label.count == 1 && key.label.first?.isLetter == true
                    let shifted = isLetter ? (modifiers.shiftActive != controller.capsOn) : modifiers.shiftActive
                    let capState: ModifierState = key.modifier
                        ? modifiers.state(key.scan)
                        : (isCaps && controller.capsOn ? .armed : .off)
                    PcKeyCap(
                        key: key,
                        shifted: shifted,
                        state: capState,
                        pressed: key.modifier ? modifiers.isTouchHeld(key.scan) : controller.isPressed(key.scan),
                        isCapsLock: isCaps,
                        capsOn: controller.capsOn,
                        onAccessibilityTap: { controller.tapForAccessibility(key) },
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
                        .frame(width: PcKeyboardView.dividerWidth, height: rowHeight * 0.62)
                        .padding(.leading, PcKeyboardView.dividerLeadingPad)
                        .padding(.trailing, PcKeyboardView.dividerTrailingPad)
                        .accessibilityHidden(true)

                    Button {
                        playFeedbackHaptic(level: hapticLevel, style: .light)
                        onCollapse()
                    } label: {
                        Text("×")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color(red: 255.0 / 255.0, green: 133.0 / 255.0, blue: 125.0 / 255.0))
                            .frame(width: PcKeyboardView.collapseButtonWidth, height: rowHeight)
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

    private func width(of key: PcKeyboardLayout.Key, total: CGFloat) -> CGFloat {
        var sum: Double = 0
        for k in keys { sum += k.width }
        let free = total - PcKeyboardView.gap * CGFloat(max(keys.count - 1, 0))
        return max(free * CGFloat(key.width / max(sum, 1)), 1)
    }
}

private struct PcKeyCap: View {
    let key: PcKeyboardLayout.Key
    let shifted: Bool
    let state: ModifierState
    let pressed: Bool
    let isCapsLock: Bool
    let capsOn: Bool
    let onAccessibilityTap: () -> Void
    /// Locks a modifier key at once (accessibility action 锁定).
    let onLock: () -> Void

    var body: some View {
        Text(key.label(shifted: shifted))
            .font(.system(size: 13, weight: state != .off || pressed ? .semibold : .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(state == .off ? Color.primary : MobileUiTokens.capsuleToggleActiveInk)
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
            .accessibilityElement()
            .accessibilityLabel(key.spoken ?? key.label(shifted: shifted))
            .accessibilityValue(
                key.modifier
                    ? KeyCap.stateName(state)
                    : (isCapsLock ? (capsOn ? "已开启" : "已关闭") : "")
            )
            .accessibilityHint(key.modifier ? KeyCap.modifierHint : "")
            .accessibilityAddTraits(state != .off ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { onAccessibilityTap() }
            .modifier(KeyCap.LockAction(enabled: key.modifier && state != .locked, lock: onLock))
    }

    private var fill: Color {
        if state != .off { return MobileUiTokens.capsuleToggleActiveFill }
        return pressed ? Color.primary.opacity(0.24) : Theme.Colors.onGlassFill
    }
}

private struct PcKeyboardTouchSurface: UIViewRepresentable {
    let isMac: Bool
    let rows: [[PcKeyboardLayout.Key]]
    let rowHeight: CGFloat
    let gap: CGFloat
    let firstRowTrailingReserve: CGFloat
    let onKeyDown: (PcKeyboardLayout.Key) -> Void
    let onKeyUp: (PcKeyboardLayout.Key, Bool) -> Void

    func makeUIView(context: Context) -> PcKeyboardTouchView {
        let view = PcKeyboardTouchView()
        view.isMac = isMac
        view.rows = rows
        view.rowHeight = rowHeight
        view.gap = gap
        view.firstRowTrailingReserve = firstRowTrailingReserve
        view.onKeyDown = onKeyDown
        view.onKeyUp = onKeyUp
        return view
    }

    func updateUIView(_ view: PcKeyboardTouchView, context: Context) {
        if view.isMac != isMac {
            view.isMac = isMac
            view.rows = rows
            view.clearActiveTouches()
        }
        view.rowHeight = rowHeight
        view.gap = gap
        view.firstRowTrailingReserve = firstRowTrailingReserve
        view.onKeyDown = onKeyDown
        view.onKeyUp = onKeyUp
    }
}

private final class PcKeyboardTouchView: UIView {
    var isMac = false
    var rows: [[PcKeyboardLayout.Key]] = []
    var rowHeight: CGFloat = 38
    var gap: CGFloat = PcKeyboardView.gap
    var firstRowTrailingReserve: CGFloat = 0
    var onKeyDown: ((PcKeyboardLayout.Key) -> Void)?
    var onKeyUp: ((PcKeyboardLayout.Key, Bool) -> Void)?

    private var activeTouches: [ObjectIdentifier: PcKeyboardLayout.Key] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isMultipleTouchEnabled = true
        isExclusiveTouch = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if firstRowTrailingReserve > 0,
           point.y >= 0, point.y <= rowHeight + gap * 0.5,
           point.x >= bounds.width - firstRowTrailingReserve {
            return nil
        }
        return super.hitTest(point, with: event)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            guard activeTouches[id] == nil else { continue }
            let point = touch.location(in: self)
            let isFirstRow = point.y < rowHeight + gap * 0.5
            let hitSize = isFirstRow && firstRowTrailingReserve > 0
                ? CGSize(width: max(bounds.width - firstRowTrailingReserve, 1), height: bounds.height)
                : bounds.size
            guard let key = PcKeyboardLayout.hitTest(
                point: point, in: hitSize, rows: rows, rowHeight: rowHeight, gap: gap
            ) else { continue }
            activeTouches[id] = key
            onKeyDown?(key)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let key = activeTouches.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
            onKeyUp?(key, false)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let key = activeTouches.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
            onKeyUp?(key, true)
        }
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            cancelAllTouches()
        }
    }

    func clearActiveTouches() {
        activeTouches.removeAll()
    }

    func cancelAllTouches() {
        guard !activeTouches.isEmpty else { return }
        let keys = Array(activeTouches.values)
        activeTouches.removeAll()
        for key in keys {
            onKeyUp?(key, true)
        }
    }
}

/// Repeats a held key after `PcKeyboardLayout.repeatDelay` (320 ms), firing immediately and then
/// scheduling the accelerating `PcKeyboardLayout.repeatInterval(step:)` (110 ms -> 55 ms).
final class KeyRepeater: NSObject {
    private let onTick: () -> Bool
    private var timer: Timer?
    private var step = 0

    /// `onTick` returns `true` to keep repeating or `false` to stop immediately.
    init(onTick: @escaping () -> Bool) {
        self.onTick = onTick
    }

    /// Repeats indefinitely until `stop()` is called (used by `KeyCap` shortcut pills).
    convenience init(action: @escaping () -> Void) {
        self.init {
            action()
            return true
        }
    }

    func start() {
        stop()
        step = 0
        schedule(after: PcKeyboardLayout.repeatDelay)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        step = 0
    }

    private func schedule(after interval: TimeInterval) {
        timer?.invalidate()
        let t = Timer(timeInterval: interval, target: self, selector: #selector(fire), userInfo: nil, repeats: false)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    @objc private func fire() {
        timer = nil
        guard onTick() else { return }
        let next = PcKeyboardLayout.repeatInterval(step: step)
        step += 1
        schedule(after: next)
    }
}
