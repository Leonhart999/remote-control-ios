import SwiftUI
import UIKit

/// Controls floating at the top of the remote screen: back to the hub, touch mode, zoom reset,
/// keyboard and the SLIM-G6-A control center toggle. Uses Dark Liquid Glass with pure-white
/// active states and `#141519` dark ink (zero blue accent). The caller places it in a `GlassGroup`.
struct SessionToolbar: View {
    @ObservedObject var model: AppModel
    @ObservedObject var screen: ScreenController
    let keyBarOpen: Bool
    let controlCenterOpen: Bool
    let dimmed: Bool
    let isStreaming: Bool
    let onTouch: () -> Void
    let onKeyboard: () -> Void
    let onToggleControlCenter: () -> Void

    @Namespace private var glassNamespace
    @Environment(\.accessibilityShowButtonShapes) private var showButtonShapes
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if supportsLiquidGlass {
                glassLayout
            } else {
                capsuleLayout
            }
        }
        // The controls have fixed 44 pt frames, so cap the glyph size at large text sizes.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .opacity(dimmed && !keyBarOpen && !controlCenterOpen ? 0.36 : 1)
        .scaleEffect(dimmed && !keyBarOpen && !controlCenterOpen && !reduceMotion ? 0.94 : 1)
        .animation(Theme.Motion.fade, value: dimmed)
    }

    // MARK: - Layouts

    /// iOS 26 and later: one glass shape per control, pure-white active fill for keyboard / control center.
    private var glassLayout: some View {
        HStack(spacing: Theme.Spacing.s) {
            backButton
                .overlay { borderIfNeeded(Circle()) }
                .floatingGlass(in: Circle(), interactive: true)
                .glassID("back", in: glassNamespace)

            touchModeButton
                .overlay { borderIfNeeded(Capsule()) }
                .floatingGlass(in: Capsule(), interactive: true)
                .glassID("touchMode", in: glassNamespace)

            zoomResetSlot

            keyboardButton
                .background(keyBarOpen ? Theme.ControlCenter.activeFill : Color.clear, in: Circle())
                .overlay { borderIfNeeded(Circle()) }
                .floatingGlass(in: Circle(), interactive: true)
                .glassID("keyboard", in: glassNamespace)

            moreMenu
                .background(controlCenterOpen ? Theme.ControlCenter.activeFill : Color.clear, in: Circle())
                .overlay { borderIfNeeded(Circle()) }
                .floatingGlass(in: Circle(), interactive: true)
                .glassID("more", in: glassNamespace)
        }
        .foregroundStyle(Theme.ControlCenter.textPrimary)
    }

    /// Before iOS 26: a single dark liquid glass capsule with thin dividers.
    private var capsuleLayout: some View {
        HStack(spacing: 2) {
            backButton
            divider
            touchModeButton
            divider
            zoomResetSlot
            divider
            keyboardButton
                .background(keyBarOpen ? Theme.ControlCenter.activeFill : Color.clear, in: Circle())
            divider
            moreMenu
                .background(controlCenterOpen ? Theme.ControlCenter.activeFill : Color.clear, in: Circle())
        }
        .foregroundStyle(Theme.ControlCenter.textPrimary)
        .padding(.horizontal, Theme.Spacing.xs)
        .floatingGlass(in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(Theme.ControlCenter.rimGradient, lineWidth: 0.75)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var zoomResetSlot: some View {
        if screen.zoomed {
            resetZoomButton
                .overlay { borderIfNeeded(Capsule()) }
                .floatingGlass(in: Capsule(), interactive: true)
                .glassID("resetZoom", in: glassNamespace)
        } else {
            Color.clear
                .frame(width: 58, height: Theme.Size.hit)
                .accessibilityHidden(true)
        }
    }

    // MARK: - Controls

    private var backButton: some View {
        Button {
            playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
            onTouch()
            model.returnToHub()
        } label: {
            iconLabel(model.canCancelDisplaySwitch ? "取消切换显示器" : "返回桌面预览", systemImage: "chevron.left")
        }
        .buttonStyle(.plain)
        .accessibilityHint(model.canCancelDisplaySwitch ? "取消连接并返回电脑列表" : "保持连接，回到桌面预览和窗口列表")
    }

    private var touchModeButton: some View {
        Button(action: toggleTouchMode) {
            // Falls back to the symbol alone when a narrow window can't fit the mode name.
            ViewThatFits(in: .horizontal) {
                Label(touchModeName, systemImage: touchModeSymbol)
                    .labelStyle(.titleAndIcon)
                Label(touchModeName, systemImage: touchModeSymbol)
                    .labelStyle(.iconOnly)
            }
            .font(.subheadline)
            .padding(.horizontal, Theme.Spacing.m)
            .frame(minWidth: Theme.Size.hit, minHeight: Theme.Size.hit)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("触控模式")
        .accessibilityValue(touchModeName)
        .accessibilityHint(touchModeHint)
    }

    private var resetZoomButton: some View {
        ZoomResetControl(badge: screen.zoomBadge, action: resetZoom)
            .disabled(!screen.zoomed)
    }

    private var keyboardButton: some View {
        Button {
            playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
            onTouch()
            onKeyboard()
        } label: {
            iconLabel("键盘", systemImage: keyBarOpen ? "keyboard.chevron.compact.down" : "keyboard")
                .foregroundStyle(keyBarOpen ? Theme.ControlCenter.inkDark : Theme.ControlCenter.textPrimary)
        }
        .buttonStyle(.plain)
        .disabled(!isStreaming)
        .accessibilityAddTraits(keyBarOpen ? .isSelected : [])
        .accessibilityHint(keyBarOpen ? "收起键盘栏" : "打开快捷键、文字输入和电脑键盘")
    }

    private var moreMenu: some View {
        Button {
            playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
            onTouch()
            onToggleControlCenter()
        } label: {
            iconLabel("更多选项", systemImage: "ellipsis")
                .foregroundStyle(controlCenterOpen ? Theme.ControlCenter.inkDark : Theme.ControlCenter.textPrimary)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(controlCenterOpen ? .isSelected : [])
        .accessibilityHint("控制中心：显示器、声音、画质、文件传输和断开连接")
    }

    /// An icon-only label in a 44 pt circle that keeps its text for VoiceOver.
    private func iconLabel(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .labelStyle(.iconOnly)
            .font(.body)
            .frame(width: Theme.Size.hit, height: Theme.Size.hit)
            .contentShape(Circle())
    }

    /// Visible edge for custom glass controls when Show Borders / Button Shapes is on.
    @ViewBuilder
    private func borderIfNeeded<S: InsettableShape>(_ shape: S) -> some View {
        if showButtonShapes {
            shape.strokeBorder(Color.white.opacity(0.6), lineWidth: 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.20))
            .frame(width: 0.5, height: 20)
            .accessibilityHidden(true)
    }

    // MARK: - State

    private var touchModeName: String {
        switch model.touchMode {
        case .trackpad: return model.tr("触控板", "Trackpad")
        case .direct: return model.tr("直触", "Direct")
        case .native: return model.tr("多点触控", "Multi-Touch")
        }
    }

    private var touchModeSymbol: String {
        if model.touchMode == .native { return "hand.draw" }
        return model.touchMode == .trackpad ? "rectangle.and.hand.point.up.left" : "hand.point.up.left"
    }

    private var touchModeHint: String {
        if model.touchMode == .native { return model.tr("退出原生多点触控", "Exit native multi-touch") }
        return model.touchMode == .trackpad ? model.tr("轻点切换为直触", "Switch to direct touch") : model.tr("轻点切换为触控板", "Switch to trackpad")
    }

    // MARK: - Actions

    private func toggleTouchMode() {
        playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
        onTouch()
        if model.touchMode == .native {
            model.setTouchMode(model.defaultTouchMode)
        } else {
            model.setTouchMode(model.touchMode == .trackpad ? .direct : .trackpad)
        }
    }

    private func resetZoom() {
        playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
        onTouch()
        screen.resetZoom()
    }
}

private struct ZoomResetControl: View {
    @ObservedObject var badge: ZoomBadgeState
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(String(format: "%.1f×", Double(badge.scale)))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .foregroundStyle(Theme.ControlCenter.textPrimary)
                .frame(width: 58, height: Theme.Size.hit)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("恢复原大小")
        .accessibilityValue(String(format: "%.1f 倍", Double(badge.scale)))
        .accessibilityHint("把放大的画面还原为 1 倍")
    }
}