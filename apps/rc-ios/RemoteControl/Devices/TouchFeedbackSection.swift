import SwiftUI

/// Compact 4x2 touch & feedback matrix plus floating wheel toggles for the fullscreen More Options sheet.
struct TouchFeedbackSection: View {
    @ObservedObject var model: AppModel
    @AppStorage(GlassTranslucency.storageKey) private var glassTranslucency = GlassTranslucency.defaultValue
    @AppStorage(GlassBlur.storageKey) private var glassBlur = GlassBlur.defaultValue

    private static let rippleColWidth: CGFloat = 52
    private static let holdRingColWidth: CGFloat = 60
    private static let hapticColWidth: CGFloat = 60

    private var scrollWheelBinding: Binding<Bool> {
        Binding(
            get: { model.feedbackPrefs.showScrollWheel },
            set: { next in
                playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                var prefs = model.feedbackPrefs
                prefs.showScrollWheel = next
                model.updateFeedbackPrefs(prefs)
            }
        )
    }

    private var panWheelBinding: Binding<Bool> {
        Binding(
            get: { model.feedbackPrefs.showPanWheel },
            set: { next in
                playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                var prefs = model.feedbackPrefs
                prefs.showPanWheel = next
                model.updateFeedbackPrefs(prefs)
            }
        )
    }

    private var threeFingerAutoImeBinding: Binding<Bool> {
        Binding(
            get: { model.feedbackPrefs.threeFingerAutoIme },
            set: { next in
                playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                var prefs = model.feedbackPrefs
                prefs.threeFingerAutoIme = next
                model.updateFeedbackPrefs(prefs)
            }
        )
    }

    private var tapTextAutoImeBinding: Binding<Bool> {
        Binding(
            get: { model.feedbackPrefs.tapTextAutoIme },
            set: { next in
                playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                var prefs = model.feedbackPrefs
                prefs.tapTextAutoIme = next
                model.updateFeedbackPrefs(prefs)
            }
        )
    }

    private var capsuleSizeBinding: Binding<CapsuleSize> {
        Binding(
            get: { model.feedbackPrefs.capsuleSize },
            set: { next in
                playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                var prefs = model.feedbackPrefs
                prefs.capsuleSize = next
                model.updateFeedbackPrefs(prefs)
            }
        )
    }

    var body: some View {
        Section {
            matrix
                .padding(.vertical, 2)

            Toggle(isOn: scrollWheelBinding) {
                Label(
                    model.tr("悬浮滚轮", "Floating Scroll Wheel"),
                    systemImage: "arrow.up.and.down.circle"
                )
            }

            Toggle(isOn: panWheelBinding) {
                Label(
                    model.tr("缩放平移轮盘", "Zoom Pan Wheel"),
                    systemImage: "arrow.up.and.down.and.arrow.left.and.right"
                )
            }

            Toggle(isOn: threeFingerAutoImeBinding) {
                Label(
                    model.tr("三指轻点直接弹出系统键盘", "Three-Finger Tap Opens System Keyboard"),
                    systemImage: "keyboard"
                )
            }

            Toggle(isOn: tapTextAutoImeBinding) {
                Label(
                    model.tr("点击输入框自动弹出键盘", "Auto-Open Keyboard on Text Fields"),
                    systemImage: "character.cursor.ibeam"
                )
            }

            HStack(alignment: .center) {
                Label(
                    model.tr("胶囊大小", "Capsule Size"),
                    systemImage: "capsule"
                )
                Spacer(minLength: 12)
                Picker(model.tr("胶囊大小", "Capsule Size"), selection: capsuleSizeBinding) {
                    ForEach(CapsuleSize.allCases, id: \.self) { size in
                        Text(size.label(isEnglish: model.isEnglish)).tag(size)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 136)
            }

            LiquidSlimSlider(
                title: model.tr("背景通透度", "Background Translucency"),
                systemImage: "square.2.layers.3d",
                value: $glassTranslucency,
                range: 0...100,
                detents: [0, GlassTranslucency.defaultValue, 50, 100],
                hapticLevel: model.feedbackPrefs.uiHaptic,
                style: .adaptive
            )
            .padding(.vertical, 2)

            LiquidSlimSlider(
                title: model.tr("背景磨砂", "Glass Blur"),
                systemImage: "aqi.medium",
                value: $glassBlur,
                range: 0...100,
                detents: [0, GlassBlur.defaultValue, 50, 100],
                hapticLevel: model.feedbackPrefs.uiHaptic,
                style: .adaptive
            )
            .padding(.vertical, 2)

            if !model.feedbackPrefs.isDefault
                || glassTranslucency != GlassTranslucency.defaultValue
                || glassBlur != GlassBlur.defaultValue {
                Button(role: .destructive) {
                    let level = model.feedbackPrefs.uiHaptic
                    model.resetFeedbackPrefs()
                    glassTranslucency = GlassTranslucency.defaultValue
                    glassBlur = GlassBlur.defaultValue
                    playFeedbackHaptic(level: level, style: .light)
                } label: {
                    Label(model.tr("恢复默认", "Reset"), systemImage: "arrow.counterclockwise")
                }
            }
        } header: {
            Text(model.tr("触控与反馈", "Touch & Feedback"))
        }
    }

    private var matrix: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Text(model.tr("操作方式", "Mode"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(model.tr("波纹", "Ripple"))
                    .frame(width: Self.rippleColWidth)
                Text(model.tr("长按圈", "Hold Ring"))
                    .frame(width: Self.holdRingColWidth)
                Text(model.tr("震动", "Haptic"))
                    .frame(width: Self.hapticColWidth)
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            Divider()

            matrixRow(
                title: model.tr("触控板", "Trackpad"),
                ripple: model.feedbackPrefs.trackpadRipple,
                onToggleRipple: {
                    playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                    var prefs = model.feedbackPrefs
                    prefs.trackpadRipple.toggle()
                    model.updateFeedbackPrefs(prefs)
                },
                holdRing: model.feedbackPrefs.trackpadHoldRing,
                onToggleHoldRing: {
                    playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                    var prefs = model.feedbackPrefs
                    prefs.trackpadHoldRing.toggle()
                    model.updateFeedbackPrefs(prefs)
                },
                haptic: model.feedbackPrefs.trackpadHaptic,
                onCycleHaptic: {
                    var prefs = model.feedbackPrefs
                    prefs.trackpadHaptic = prefs.trackpadHaptic.next()
                    model.updateFeedbackPrefs(prefs)
                    previewFeedbackHaptic(level: prefs.trackpadHaptic)
                }
            )

            Divider()

            matrixRow(
                title: model.tr("直触", "Direct"),
                ripple: model.feedbackPrefs.directRipple,
                onToggleRipple: {
                    playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                    var prefs = model.feedbackPrefs
                    prefs.directRipple.toggle()
                    model.updateFeedbackPrefs(prefs)
                },
                holdRing: model.feedbackPrefs.directHoldRing,
                onToggleHoldRing: {
                    playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                    var prefs = model.feedbackPrefs
                    prefs.directHoldRing.toggle()
                    model.updateFeedbackPrefs(prefs)
                },
                haptic: model.feedbackPrefs.directHaptic,
                onCycleHaptic: {
                    var prefs = model.feedbackPrefs
                    prefs.directHaptic = prefs.directHaptic.next()
                    model.updateFeedbackPrefs(prefs)
                    previewFeedbackHaptic(level: prefs.directHaptic)
                }
            )

            Divider()

            matrixRow(
                title: model.tr("原生多点", "Native Touch"),
                ripple: nil,
                onToggleRipple: nil,
                holdRing: nil,
                onToggleHoldRing: nil,
                haptic: model.feedbackPrefs.nativeTouchHaptic,
                onCycleHaptic: {
                    var prefs = model.feedbackPrefs
                    prefs.nativeTouchHaptic = prefs.nativeTouchHaptic.next()
                    model.updateFeedbackPrefs(prefs)
                    previewFeedbackHaptic(level: prefs.nativeTouchHaptic)
                }
            )

            Divider()

            matrixRow(
                title: model.tr("键盘与滚轮", "Keys & Wheel"),
                ripple: nil,
                onToggleRipple: nil,
                holdRing: nil,
                onToggleHoldRing: nil,
                haptic: model.feedbackPrefs.keyboardWheelHaptic,
                onCycleHaptic: {
                    var prefs = model.feedbackPrefs
                    prefs.keyboardWheelHaptic = prefs.keyboardWheelHaptic.next()
                    model.updateFeedbackPrefs(prefs)
                    previewFeedbackHaptic(level: prefs.keyboardWheelHaptic)
                }
            )

            Divider()

            matrixRow(
                title: model.tr("界面按钮", "UI Controls"),
                ripple: nil,
                onToggleRipple: nil,
                holdRing: nil,
                onToggleHoldRing: nil,
                haptic: model.feedbackPrefs.uiHaptic,
                onCycleHaptic: {
                    var prefs = model.feedbackPrefs
                    prefs.uiHaptic = prefs.uiHaptic.next()
                    model.updateFeedbackPrefs(prefs)
                    previewFeedbackHaptic(level: prefs.uiHaptic)
                }
            )

            if model.feedbackPrefs.hasHoldCueWarning() {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                    Text(model.tr("长按右键当前无视觉和震动提示", "Long-press right-click currently has no visual or haptic cue."))
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(.orange)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 2)
            }
        }
    }

    private func matrixRow(
        title: String,
        ripple: Bool?,
        onToggleRipple: (() -> Void)?,
        holdRing: Bool?,
        onToggleHoldRing: (() -> Void)?,
        haptic: HapticLevel,
        onCycleHaptic: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)

            Group {
                if let ripple, let onToggleRipple {
                    pillButton(
                        title: ripple ? model.tr("开", "On") : model.tr("关", "Off"),
                        active: ripple,
                        action: onToggleRipple
                    )
                    .accessibilityLabel("\(title) \(model.tr("波纹", "Ripple"))")
                } else {
                    Text("—")
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: Self.rippleColWidth)

            Group {
                if let holdRing, let onToggleHoldRing {
                    pillButton(
                        title: holdRing ? model.tr("开", "On") : model.tr("关", "Off"),
                        active: holdRing,
                        action: onToggleHoldRing
                    )
                    .accessibilityLabel("\(title) \(model.tr("长按圈", "Hold Ring"))")
                } else {
                    Text("—")
                        .font(.subheadline)
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: Self.holdRingColWidth)

            pillButton(
                title: haptic.label(isEnglish: model.isEnglish),
                active: haptic != .off,
                action: onCycleHaptic
            )
            .accessibilityLabel("\(title) \(model.tr("震动", "Haptic"))")
            .frame(width: Self.hapticColWidth)
        }
    }

    private func pillButton(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .foregroundStyle(active ? Color.accentColor : .secondary)
                .frame(minWidth: 44, minHeight: 28)
                .padding(.horizontal, 6)
                .background(
                    Capsule()
                        .fill(active ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.12))
                )
        }
        .buttonStyle(.plain)
        .accessibilityValue(title)
    }
}
