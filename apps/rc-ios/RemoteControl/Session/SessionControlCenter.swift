import PhotosUI
import QuickLook
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Apple iOS 26 Dark Liquid Glass session control center (`SLIM-G6-A`).
/// Layout is driven purely from `GeometryReader` safe-area dimensions with universal clamping
/// so iPad Pro 13", Stage Manager, Split View, and landscape/portrait iPhones stay centered and compact.
struct SessionControlCenter: View {
    @ObservedObject var model: AppModel
    @ObservedObject var screen: ScreenController
    @ObservedObject var gamepads: GamepadController
    @ObservedObject private var telemetry: SessionTelemetry
    @ObservedObject private var files = FileTransfers.shared

    let isStreaming: Bool
    let onClose: () -> Void
    let onRotate: () -> Void
    let onCreateDisplay: () -> Void
    let onLockMouse: () -> Void

    enum Page: Equatable {
        case root
        case display
        case audio
        case quality
        case security
        case input
        case touchFeedback
        case fileTransfer
    }

    @State private var page: Page = .root
    @State private var pendingRemoval: MonitorInfo?
    @State private var showPrivacyDriverHint = false
    @State private var gamepadInstallToken: UInt64?
    @State private var importingFiles = false
    @State private var pickingPhotos = false
    @State private var pickedPhotos: [PhotosPickerItem] = []
    @State private var previewURL: URL?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        model: AppModel,
        screen: ScreenController,
        gamepads: GamepadController,
        isStreaming: Bool,
        onClose: @escaping () -> Void,
        onRotate: @escaping () -> Void,
        onCreateDisplay: @escaping () -> Void,
        onLockMouse: @escaping () -> Void
    ) {
        self.model = model
        self.screen = screen
        self.gamepads = gamepads
        self._telemetry = ObservedObject(wrappedValue: model.telemetry)
        self.isStreaming = isStreaming
        self.onClose = onClose
        self.onRotate = onRotate
        self.onCreateDisplay = onCreateDisplay
        self.onLockMouse = onLockMouse
    }

    var body: some View {
        GeometryReader { geo in
            let availW = geo.size.width
            let availH = geo.size.height
            let isDualColumn = availW >= 580
            let isLargeDual = availW >= 960 && availH >= 560
            let horizontalMargin: CGFloat = isLargeDual ? 48 : 32
            let verticalMargin: CGFloat = isLargeDual ? 48 : 28
            let sheetWidth: CGFloat = isDualColumn
                ? min(max(availW - horizontalMargin, 280), isLargeDual ? 820 : 760)
                : min(max(availW - 24, 260), 420)
            let sheetMaxHeight: CGFloat = isDualColumn
                ? min(max(availH - verticalMargin, 240), availH >= 560 ? 440 : max(availH - 24, 240))
                : min(max(availH - verticalMargin, 280), 680)
            let sliderHeight: CGFloat = isLargeDual ? 36 : 34
            let sheetRadius: CGFloat = isLargeDual ? 30 : 28
            let sheetPadH: CGFloat = isLargeDual ? 18 : 14
            let sheetPadV: CGFloat = isLargeDual ? 14 : 12

            ZStack {
                Color.black.opacity(0.28)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { onClose() }

                VStack(spacing: isLargeDual ? 12 : 10) {
                    if page == .root {
                        rootHeader(isDualColumn: isDualColumn)
                    } else {
                        subpageHeader(title: pageTitle(page))
                    }

                    ScrollView(.vertical, showsIndicators: false) {
                        Group {
                            switch page {
                            case .root:
                                rootBody(
                                    isDualColumn: isDualColumn,
                                    isLargeDual: isLargeDual,
                                    sliderHeight: sliderHeight
                                )
                            case .display:
                                displaySubpage
                            case .audio:
                                audioSubpage(sliderHeight: sliderHeight)
                            case .quality:
                                qualitySubpage
                            case .security:
                                securitySubpage
                            case .input:
                                inputSubpage
                            case .touchFeedback:
                                touchFeedbackSubpage
                            case .fileTransfer:
                                fileTransferSubpage
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(.horizontal, sheetPadH)
                .padding(.vertical, sheetPadV)
                .frame(width: sheetWidth)
                .frame(maxHeight: sheetMaxHeight)
                .fixedSize(horizontal: false, vertical: true)
                .background {
                    sheetBackground(cornerRadius: sheetRadius)
                }
                .clipShape(RoundedRectangle(cornerRadius: sheetRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: sheetRadius, style: .continuous)
                        .strokeBorder(Theme.ControlCenter.rimGradient, lineWidth: 1.1)
                        .allowsHitTesting(false)
                }
                .shadow(color: Color.black.opacity(0.56), radius: 28, y: 14)
                .environment(\.colorScheme, .dark)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .quickLookPreview($previewURL)
        .fileImporter(
            isPresented: $importingFiles,
            allowedContentTypes: [.data, .folder],
            allowsMultipleSelection: true
        ) { result in
            guard let peerId = model.activeDevice?.id else { return }
            do {
                files.send(to: peerId, urls: try result.get(), model: model)
            } catch {
                model.showToast(error.localizedDescription)
            }
        }
        .photosPicker(
            isPresented: $pickingPhotos,
            selection: $pickedPhotos,
            matching: .any(of: [.images, .videos])
        )
        .onChange(of: pickedPhotos) { items in
            guard let peerId = model.activeDevice?.id, !items.isEmpty else { return }
            pickedPhotos = []
            files.send(to: peerId, photos: items, model: model)
        }
        .alert(
            model.tr("物理熄屏需要虚拟显示驱动", "Physical Screen-Off Requires a Driver"),
            isPresented: $showPrivacyDriverHint
        ) {
            Button(model.tr("好", "OK"), role: .cancel) {}
        } message: {
            Text(model.tr(
                "请先在电脑上安装虚拟显示驱动，或继续使用黑屏遮罩。已保留自动隐私设置。",
                "Install the virtual display driver on the computer or keep using Black Overlay. Auto-privacy has not changed."
            ))
        }
        .confirmationDialog(
            model.tr("关闭虚拟屏", "Close Virtual Display"),
            isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }),
            titleVisibility: .visible,
            presenting: pendingRemoval
        ) { monitor in
            Button(model.tr("关闭 \(monitor.title)", "Close \(monitor.title)"), role: .destructive) {
                if let current = model.monitors.first(where: { $0.displayID == monitor.displayID && $0.kind == monitor.kind }) {
                    model.closeVirtualDisplay(current)
                }
            }
            Button(model.tr("取消", "Cancel"), role: .cancel) {}
        } message: { _ in
            Text(model.tr("该虚拟屏将从电脑上移除。", "This virtual display will be removed from the computer."))
        }
        .confirmationDialog(
            model.tr("在当前电脑上安装 ViGEmBus？", "Install ViGEmBus on this PC?"),
            isPresented: Binding(get: { gamepadInstallToken != nil }, set: { if !$0 { gamepadInstallToken = nil } }),
            titleVisibility: .visible,
            presenting: gamepadInstallToken
        ) { token in
            Button(model.tr("安装", "Install")) { model.installGamepadDriver(for: token) }
            Button(model.tr("取消", "Cancel"), role: .cancel) {}
        } message: { _ in
            Text(model.tr(
                "Windows 可能请求管理员确认。此操作不会在本机安装驱动。",
                "Windows may request administrator approval. No driver will be installed on this device."
            ))
        }
    }

    // MARK: - Sheet Background

    @ViewBuilder
    private func sheetBackground(cornerRadius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            shape.fill(.ultraThinMaterial)
            shape.fill(
                LinearGradient(
                    colors: [Theme.ControlCenter.sheetTop, Theme.ControlCenter.sheetBottom],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            shape.fill(
                LinearGradient(
                    stops: [
                        .init(color: Color.white.opacity(0.09), location: 0.0),
                        .init(color: Color.white.opacity(0.02), location: 0.2),
                        .init(color: Color.clear, location: 0.45),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
    }

    // MARK: - Top Bar

    @ViewBuilder
    private func rootHeader(isDualColumn: Bool) -> some View {
        if isDualColumn {
            HStack(spacing: 8) {
                deviceTelemetryStrip
                if showMonitorStrip {
                    headerSeparator
                    monitorPillGroup
                }
                Spacer(minLength: 8)
                closeCircleButton
            }
            .frame(minHeight: 30)
        } else {
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    deviceTelemetryStrip
                    Spacer(minLength: 6)
                    closeCircleButton
                }
                if showMonitorStrip {
                    monitorPillGroup
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func subpageHeader(title: String) -> some View {
        HStack(spacing: 8) {
            Button {
                playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                navigate(to: .root)
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                    Text(model.tr("返回", "Back"))
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(Theme.ControlCenter.textPrimary)
                .padding(.leading, 8)
                .padding(.trailing, 11)
                .frame(height: 28)
                .background(Theme.ControlCenter.controlFill, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.6)
                }
            }
            .buttonStyle(.plain)

            Text(title)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Theme.ControlCenter.textPrimary)
                .lineLimit(1)

            Spacer(minLength: 8)

            closeCircleButton
        }
        .frame(minHeight: 30)
    }

    private var deviceTelemetryStrip: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(model.phase == .connected ? Theme.ControlCenter.liveGreen : Theme.ControlCenter.warn)
                .frame(width: 6.5, height: 6.5)
                .shadow(color: (model.phase == .connected ? Theme.ControlCenter.liveGreen : Theme.ControlCenter.warn).opacity(0.65), radius: 4)

            Text(model.activeDevice?.displayName ?? model.tr("电脑", "Computer"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.ControlCenter.textPrimary)
                .lineLimit(1)

            headerSeparator

            HStack(spacing: 4) {
                Text("\(telemetry.stats.fps) fps")
                    .foregroundStyle(Theme.ControlCenter.textPrimary.opacity(0.88))
                Text("·")
                    .foregroundStyle(Theme.ControlCenter.textTertiary)
                Text("\(telemetry.stats.rttMs) ms")
                    .foregroundStyle(Theme.ControlCenter.pingGreen)
                    .fontWeight(.semibold)
            }
            .font(.system(size: 11.5, weight: .medium))
            .monospacedDigit()
            .lineLimit(1)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var headerSeparator: some View {
        Rectangle()
            .fill(Color.white.opacity(0.24))
            .frame(width: 1, height: 11)
    }

    private var showMonitorStrip: Bool {
        (model.phase == .connected || model.hasNoDisplay)
            && (!model.hostMac || model.vdriverStatus == .installed || !model.monitors.isEmpty)
    }

    private var monitorPillGroup: some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(model.monitors) { monitor in
                        let selected = monitor.index == model.currentMonitor
                        Button {
                            playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                            model.selectMonitor(monitor.index)
                            onClose()
                        } label: {
                            Text(monitor.title)
                                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? Theme.ControlCenter.inkDark : Theme.ControlCenter.textPrimary.opacity(0.88))
                                .padding(.horizontal, 10)
                                .frame(height: 24)
                                .background(
                                    selected ? Theme.ControlCenter.activeFill : Color.clear,
                                    in: Capsule()
                                )
                        }
                        .buttonStyle(.plain)
                    }

                    if (!model.hostMac || model.vdriverStatus == .installed) && model.canOpenVirtualDisplay {
                        Button {
                            playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                            onCreateDisplay()
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.ControlCenter.textPrimary)
                                .frame(width: 24, height: 24)
                                .background(Color.white.opacity(0.10), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(model.tr("新建虚拟屏", "New Virtual Display"))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                navigate(to: .display)
            } label: {
                HStack(spacing: 2) {
                    Text(model.tr("管理", "Manage"))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.ControlCenter.textPrimary.opacity(0.84))
                .padding(.horizontal, 9)
                .frame(height: 24)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 2)
        .padding(.leading, 3)
        .padding(.trailing, 4)
        .background(Color.white.opacity(0.085), in: Capsule())
        .overlay {
            Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6)
        }
    }

    private var closeCircleButton: some View {
        Button {
            playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
            onClose()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Theme.ControlCenter.textPrimary)
                .frame(width: 28, height: 28)
                .background(Theme.ControlCenter.controlFill, in: Circle())
                .overlay {
                    Circle().strokeBorder(Color.white.opacity(0.24), lineWidth: 0.6)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.tr("收起控制中心", "Close Control Center"))
    }

    // MARK: - Root Page (SLIM-G6-A Dual-Column / Single-Column)

    @ViewBuilder
    private func rootBody(isDualColumn: Bool, isLargeDual: Bool, sliderHeight: CGFloat) -> some View {
        if isDualColumn {
            HStack(alignment: .top, spacing: isLargeDual ? 16 : 14) {
                // Left column: Quick toggles + Settings list
                VStack(spacing: isLargeDual ? 12 : 10) {
                    quickToggleOrbRow(orbSize: isLargeDual ? 46 : 42)
                    settingsUnifiedCard
                }
                .frame(maxWidth: .infinity, alignment: .top)

                // Right column: Expanded 24pt Volume card + bottom-right File Transfer card
                VStack(spacing: isLargeDual ? 12 : 10) {
                    volumeGlassCard(sliderHeight: sliderHeight)
                    if model.phase == .connected {
                        fileTransferRootCard
                    }
                }
                .frame(maxWidth: .infinity, alignment: .top)
            }
        } else {
            VStack(spacing: 10) {
                quickToggleOrbRow(orbSize: 42)
                volumeGlassCard(sliderHeight: sliderHeight)
                settingsUnifiedCard
                if model.phase == .connected {
                    fileTransferRootCard
                }
            }
        }
    }

    private func quickToggleOrbRow(orbSize: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 4) {
            quickOrb(
                title: model.tr("隐私屏", "Privacy"),
                subtitle: model.privacyScreen
                    ? (model.privacyPhysical ? model.tr("物理熄屏", "Off") : model.tr("遮罩中", "On"))
                    : model.tr("已关闭", "Off"),
                systemImage: model.privacyScreen ? (model.privacyPhysical ? "power" : "eye.slash.fill") : "eye.slash",
                active: model.privacyScreen,
                disabled: model.pendingPrivacy != nil || !model.canTogglePrivacy,
                size: orbSize
            ) {
                model.togglePrivacyScreen()
            }

            quickOrb(
                title: model.tr("多点触控", "Multi-Touch"),
                subtitle: model.touchMode == .native ? model.tr("已开启", "On") : model.tr("已关闭", "Off"),
                systemImage: "hand.draw",
                active: model.touchMode == .native,
                disabled: !model.touchCapable || !model.canSendSessionInput,
                size: orbSize
            ) {
                model.setTouchMode(model.touchMode == .native ? model.defaultTouchMode : .native)
            }

            quickOrb(
                title: model.tr("剪贴板", "Clipboard"),
                subtitle: model.clipboardSyncEnabled ? model.tr("已开启", "On") : model.tr("已关闭", "Off"),
                systemImage: "doc.on.clipboard",
                active: model.clipboardSyncEnabled,
                disabled: model.phase != .connected,
                size: orbSize
            ) {
                model.setClipboardSyncEnabled(!model.clipboardSyncEnabled)
            }

            quickOrb(
                title: model.tr("画中画", "PiP"),
                subtitle: !model.isPictureInPictureSupported
                    ? model.tr("不支持", "N/A")
                    : (model.pictureInPicturePhase == .idle ? model.tr("已关闭", "Off") : model.tr("运行中", "On")),
                systemImage: model.pictureInPicturePhase == .idle ? "pip.enter" : "pip.exit",
                active: model.pictureInPicturePhase != .idle,
                disabled: model.pictureInPicturePhase == .stopping
                    || (model.pictureInPicturePhase == .idle && !model.canStartPictureInPicture),
                size: orbSize
            ) {
                onClose()
                model.togglePictureInPicture()
            }

            quickOrb(
                title: model.tr("横竖屏", "Rotate"),
                subtitle: model.tr("旋转", "Flip"),
                systemImage: "rotate.right",
                active: false,
                disabled: false,
                size: orbSize
            ) {
                onRotate()
            }
        }
    }

    private func quickOrb(
        title: String,
        subtitle: String,
        systemImage: String,
        active: Bool,
        disabled: Bool,
        size: CGFloat,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
            action()
        } label: {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(active ? Theme.ControlCenter.inkDark : Theme.ControlCenter.textPrimary)
                    .frame(width: size, height: size)
                    .background(
                        active ? Theme.ControlCenter.activeFill : Theme.ControlCenter.controlFill,
                        in: Circle()
                    )
                    .overlay {
                        Circle().strokeBorder(
                            Color.white.opacity(active ? 0.95 : 0.24),
                            lineWidth: 0.75
                        )
                    }
                    .shadow(color: active ? Color.white.opacity(0.24) : Color.black.opacity(0.24), radius: 6, y: 2)

                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.ControlCenter.textPrimary.opacity(0.93))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Text(subtitle)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(active ? Theme.ControlCenter.textPrimary.opacity(0.9) : Theme.ControlCenter.textOff)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.42 : 1)
    }

    private var settingsUnifiedCard: some View {
        VStack(spacing: 0) {
            settingsNavRow(
                icon: "display",
                title: model.tr("画面与连接方式", "Picture & Route"),
                value: qualitySummary
            ) { navigate(to: .quality) }

            rowDivider

            settingsNavRow(
                icon: "checkmark.shield",
                title: model.tr("隐私与安全", "Privacy & Security"),
                value: securitySummary
            ) { navigate(to: .security) }

            rowDivider

            settingsNavRow(
                icon: "gamecontroller",
                title: model.tr("输入与外设", "Input & Peripherals"),
                value: inputSummary
            ) { navigate(to: .input) }

            rowDivider

            settingsNavRow(
                icon: "hand.tap",
                title: model.tr("触控与反馈", "Touch & Feedback"),
                value: model.feedbackPrefs.isDefault ? model.tr("默认", "Default") : model.tr("自定义", "Custom")
            ) { navigate(to: .touchFeedback) }

            rowDivider

            Button {
                playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                onClose()
                model.disconnect()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "xmark.circle")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.ControlCenter.danger)
                        .frame(width: 28, height: 28)
                        .background(Theme.ControlCenter.dangerFill, in: Circle())

                    Text(model.tr("断开连接", "Disconnect"))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.ControlCenter.danger)

                    Spacer(minLength: 6)
                }
                .padding(.horizontal, 13)
                .frame(height: 40)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .background(glassCardBackground(cornerRadius: 24))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Theme.ControlCenter.rimGradient, lineWidth: 0.75)
                .allowsHitTesting(false)
        }
    }

    private func settingsNavRow(
        icon: String,
        title: String,
        value: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
            action()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Theme.ControlCenter.textPrimary)
                    .frame(width: 28, height: 28)
                    .background(Color.white.opacity(0.105), in: Circle())

                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.ControlCenter.textPrimary)
                    .lineLimit(1)

                Spacer(minLength: 6)

                Text(value)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.ControlCenter.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.54))
            }
            .padding(.horizontal, 13)
            .frame(height: 41)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(Color.white.opacity(0.11))
            .frame(height: 0.5)
            .padding(.leading, 51)
            .padding(.trailing, 14)
    }

    // MARK: - Expanded 24pt Volume Glass Card

    private func volumeGlassCard(sliderHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Text(model.tr("声音", "Audio"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.ControlCenter.textSecondary)

                Spacer(minLength: 6)

                Button {
                    playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                    navigate(to: .audio)
                } label: {
                    HStack(spacing: 3) {
                        Text(audioHeaderSummary)
                            .font(.system(size: 10.5, weight: .medium))
                            .lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(Theme.ControlCenter.textTertiary)
                }
                .buttonStyle(.plain)
            }

            SessionVolumeSlider(
                title: model.tr("电脑扬声器", "Host Speaker"),
                volume: model.audio.hostVolume,
                active: model.audio.hostVolume > 0,
                systemImage: "speaker.wave.2.fill",
                mutedSystemImage: "speaker.slash.fill",
                height: sliderHeight,
                mutedLabel: model.tr("已静音", "Muted"),
                onMute: {
                    playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                    model.toggleHostAudioMute()
                },
                onSetVolume: { vol, commit in
                    model.setHostAudioVolume(vol, commit: commit)
                }
            )
            .disabled(model.phase != .connected)
            .opacity(model.phase == .connected ? 1 : 0.45)

            SessionVolumeSlider(
                title: model.tr("传回本机", "This Device"),
                volume: model.audioEnabled ? model.audio.displayVolume : 0,
                active: model.audioEnabled && model.audio.isAudible,
                systemImage: "iphone",
                mutedSystemImage: "iphone.slash",
                height: sliderHeight,
                mutedLabel: model.audioEnabled ? model.tr("已静音", "Muted") : model.tr("已关闭", "Off"),
                onMute: {
                    playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                    if !model.audioEnabled {
                        model.setAudioEnabled(true)
                    } else {
                        model.toggleStreamAudio()
                    }
                },
                onSetVolume: { vol, commit in
                    if !model.audioEnabled && vol > 0 {
                        model.setAudioEnabled(true)
                    }
                    model.setAudioVolume(vol, commit: commit)
                }
            )
            .disabled(model.phase != .connected)
            .opacity(model.phase == .connected ? 1 : 0.45)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 14)
        .background(glassCardBackground(cornerRadius: 24))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Theme.ControlCenter.rimGradient, lineWidth: 0.75)
                .allowsHitTesting(false)
        }
    }

    // MARK: - Standalone Bottom-Right File Transfer Card

    private var fileTransferRootCard: some View {
        HStack(spacing: 10) {
            Button {
                playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                navigate(to: .fileTransfer)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.ControlCenter.textPrimary)
                        .frame(width: 28, height: 28)
                        .background(Color.white.opacity(0.105), in: Circle())

                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.tr("文件传输", "File Transfers"))
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Theme.ControlCenter.textPrimary)
                            .lineLimit(1)

                        Text(fileTransferSummary)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Theme.ControlCenter.textTertiary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            HStack(spacing: 7) {
                Button {
                    playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                    importingFiles = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 11, weight: .bold))
                        Text(model.tr("发文件", "Send"))
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(Theme.ControlCenter.inkDark)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(Theme.ControlCenter.activeFill, in: Capsule())
                    .shadow(color: Color.black.opacity(0.24), radius: 4, y: 2)
                }
                .buttonStyle(.plain)
                .disabled(model.activeDevice == nil)

                Button {
                    playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                    navigate(to: .fileTransfer)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.58))
                        .frame(width: 18, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.tr("打开文件传输详情", "Open File Transfers"))
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 10)
        .frame(height: 56)
        .background(glassCardBackground(cornerRadius: 22))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Theme.ControlCenter.rimGradient, lineWidth: 0.75)
                .allowsHitTesting(false)
        }
    }

    // MARK: - Subpage 1: Display Management

    private var activeDpiMonitor: MonitorInfo? {
        model.monitors.first { $0.index == model.currentMonitor && $0.supportsDpiScaling }
    }

    private var displaySubpage: some View {
        VStack(spacing: 10) {
            glassCard(title: model.tr("显示器列表", "Displays")) {
                VStack(spacing: 7) {
                    ForEach(model.monitors) { monitor in
                        let selected = monitor.index == model.currentMonitor
                        HStack(spacing: 8) {
                            Button {
                                playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                                model.selectMonitor(monitor.index)
                                onClose()
                            } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: monitor.isVirtual ? "display.2" : "display")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(selected ? Theme.ControlCenter.inkDark : Theme.ControlCenter.textPrimary)
                                        .frame(width: 28, height: 28)
                                        .background(
                                            selected ? Theme.ControlCenter.activeFill : Color.white.opacity(0.10),
                                            in: Circle()
                                        )
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(monitor.title)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(Theme.ControlCenter.textPrimary)
                                        Text(monitor.detail)
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(Theme.ControlCenter.textTertiary)
                                    }
                                    Spacer(minLength: 4)
                                    if selected {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(Theme.ControlCenter.textPrimary)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if monitor.isVirtual && monitor.kind != .persistent && !monitor.displayID.isEmpty {
                                Button {
                                    pendingRemoval = monitor
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(Theme.ControlCenter.danger)
                                        .frame(width: 26, height: 26)
                                        .background(Theme.ControlCenter.dangerFill, in: Circle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(model.tr("关闭 \(monitor.title)", "Close \(monitor.title)"))
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            Color.white.opacity(selected ? 0.13 : 0.06),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                    }

                    if !model.hostMac || model.vdriverStatus == .installed {
                        Button {
                            playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                            onCreateDisplay()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "plus")
                                    .font(.system(size: 11.5, weight: .bold))
                                Text(model.tr("新建虚拟屏", "New Virtual Display"))
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .foregroundStyle(Theme.ControlCenter.inkDark)
                            .frame(maxWidth: .infinity)
                            .frame(height: 34)
                            .background(Theme.ControlCenter.activeFill, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(!model.canOpenVirtualDisplay)
                        .opacity(model.canOpenVirtualDisplay ? 1 : 0.45)

                        if model.virtualDisplayCount >= AppModel.maxVirtualDisplays {
                            Text(model.tr(
                                "已达到 \(AppModel.maxVirtualDisplays) 块虚拟屏的上限",
                                "Reached the limit of \(AppModel.maxVirtualDisplays) virtual displays"
                            ))
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.ControlCenter.textTertiary)
                        }
                    }

                    if let error = model.vdisplayError {
                        Text(error)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.ControlCenter.danger)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }

            if let dpiMonitor = activeDpiMonitor {
                glassCard(
                    title: model.tr("显示缩放", "Display Scale"),
                    meta: dpiMonitor.scaleLabel
                ) {
                    VStack(spacing: 10) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                glassChip(
                                    title: model.tr("恢复默认", "Reset"),
                                    selected: false
                                ) {
                                    model.setMonitorDpi(monitorId: dpiMonitor.displayID, dpiPercent: 0)
                                }
                                ForEach(dpiMonitor.dpiSteps, id: \.self) { step in
                                    glassChip(
                                        title: "\(step)%",
                                        selected: dpiMonitor.dpiPercent == step
                                    ) {
                                        model.setMonitorDpi(monitorId: dpiMonitor.displayID, dpiPercent: step)
                                    }
                                }
                            }
                        }
                        .disabled(model.phase != .connected)

                        glassSwitchRow(
                            title: model.tr("记住缩放比例", "Remember Scaling"),
                            isOn: Binding(
                                get: { model.vdisplayPreferences.rememberMonitorDpi },
                                set: { model.setRememberMonitorDpi($0) }
                            )
                        )
                    }
                }
            }

            if let record = model.shortcutCatalog.computers.first(where: { $0.host == model.activeDevice?.id }) {
                let available = model.monitors.filter { ShortcutWorkspace.monitor($0.displayID, in: model.monitors) != nil }
                glassCard(title: model.tr("快捷入口默认显示器", "Shortcut Display")) {
                    VStack(alignment: .leading, spacing: 6) {
                        Picker(
                            model.tr("快捷入口默认显示器", "Shortcut Display"),
                            selection: Binding(
                                get: { record.defaultDisplay ?? "" },
                                set: { model.setShortcutDefault($0.isEmpty ? nil : $0) }
                            )
                        ) {
                            Text(model.tr("跟随电脑主屏", "Host Primary Display")).tag("")
                            if let id = record.defaultDisplay, !available.contains(where: { $0.displayID == id }) {
                                Text(model.tr("上次选择的显示器（不可用）", "Previous Display (Unavailable)")).tag(id)
                            }
                            ForEach(available) { monitor in
                                Text(monitor.title).tag(monitor.displayID)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(Theme.ControlCenter.textPrimary)

                        Text(model.tr(
                            "供 Siri、聚焦搜索与快捷指令打开电脑时使用，不会切换当前画面。",
                            "Used when opening this computer from Siri, Spotlight or Shortcuts. This does not switch the current display."
                        ))
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.ControlCenter.textTertiary)
                    }
                }
            }
        }
    }

    // MARK: - Subpage 2: Audio

    private func audioSubpage(sliderHeight: CGFloat) -> some View {
        VStack(spacing: 10) {
            glassCard(title: model.tr("音量控制", "Volume"), meta: audioHeaderSummary) {
                VStack(spacing: 10) {
                    glassSwitchRow(
                        title: model.tr("传回电脑声音到本机", "Stream Computer Audio to This Device"),
                        isOn: Binding(
                            get: { model.audioEnabled },
                            set: { model.setAudioEnabled($0) }
                        )
                    )

                    SessionVolumeSlider(
                        title: model.tr("电脑扬声器", "Host Speaker"),
                        volume: model.audio.hostVolume,
                        active: model.audio.hostVolume > 0,
                        systemImage: "speaker.wave.2.fill",
                        mutedSystemImage: "speaker.slash.fill",
                        height: sliderHeight,
                        mutedLabel: model.tr("已静音", "Muted"),
                        onMute: model.toggleHostAudioMute,
                        onSetVolume: model.setHostAudioVolume
                    )

                    SessionVolumeSlider(
                        title: model.tr("传回本机", "This Device"),
                        volume: model.audioEnabled ? model.audio.displayVolume : 0,
                        active: model.audioEnabled && model.audio.isAudible,
                        systemImage: "iphone",
                        mutedSystemImage: "iphone.slash",
                        height: sliderHeight,
                        mutedLabel: model.audioEnabled ? model.tr("已静音", "Muted") : model.tr("已关闭", "Off"),
                        onMute: {
                            if !model.audioEnabled {
                                model.setAudioEnabled(true)
                            } else {
                                model.toggleStreamAudio()
                            }
                        },
                        onSetVolume: { vol, commit in
                            if !model.audioEnabled && vol > 0 {
                                model.setAudioEnabled(true)
                            }
                            model.setAudioVolume(vol, commit: commit)
                        }
                    )
                }
            }

            glassCard(title: model.tr("编码与声道", "Codec & Channels")) {
                VStack(spacing: 10) {
                    glassSwitchRow(
                        title: model.tr("无损 PCM", "Lossless PCM"),
                        subtitle: model.tr("关闭时使用低延迟 Opus 编码", "Uses low-latency Opus when off"),
                        isOn: Binding(
                            get: { model.audio.lossless },
                            set: { model.setAudioOptions(lossless: $0, channels: model.audio.channels) }
                        ),
                        disabled: !model.audioEnabled || model.phase != .connected
                    )

                    HStack(spacing: 8) {
                        Text(model.tr("声道", "Channels"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.ControlCenter.textPrimary)
                        Spacer()
                        glassSegmented(
                            options: [
                                (1, model.tr("单声道", "Mono")),
                                (2, model.tr("立体声", "Stereo")),
                            ],
                            selection: model.audio.channels,
                            disabled: !model.audioEnabled || model.phase != .connected
                        ) { ch in
                            model.setAudioOptions(lossless: model.audio.lossless, channels: ch)
                        }
                        .frame(width: 156)
                    }

                    Text(model.audioEnabled ? model.audio.statusSummary : model.tr("未启用声音传回；仍可调节电脑音量。", "Audio stream off; you can still adjust computer volume."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.ControlCenter.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    // MARK: - Subpage 3: Quality & Route

    private var showRouteOption: Bool {
        model.ownRelayCount > 0 || model.activeDevice?.hasSelfHostedRelay == true
    }

    private var qualitySubpage: some View {
        VStack(spacing: 10) {
            glassCard(title: model.tr("当前连接", "Connection")) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text("\(Int(model.streamSize.width))×\(Int(model.streamSize.height))")
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.ControlCenter.textPrimary)
                        Text(connectionMetricsLine)
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(Theme.ControlCenter.textSecondary)
                    }

                    if let w = model.activeWindow {
                        let sub = RunningWindowItem.cleanSubtitle(title: w.title, appName: w.appName)
                        if !sub.isEmpty {
                            Text("\(w.displayApp) · \(sub)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.ControlCenter.textTertiary)
                                .lineLimit(1)
                        }
                    }

                    if telemetry.isVpnDegraded {
                        Text(model.tr(
                            "检测到系统 VPN，请在代理 App 中将中转域名设为 DIRECT 或切到规则模式。",
                            "VPN detected. Set relay domains to DIRECT in your proxy app or use rule mode."
                        ))
                        .font(.system(size: 10.5))
                        .foregroundStyle(Theme.ControlCenter.warn)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.ControlCenter.warn.opacity(0.14), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                }
            }

            glassCard(title: model.tr("画质预设", "Video Quality")) {
                VStack(alignment: .leading, spacing: 10) {
                    presetRow(
                        title: model.tr("分辨率", "Resolution"),
                        options: QualityPrefs.resOptions,
                        selectedValue: model.quality.resPreset
                    ) { v in
                        var q = model.quality
                        q.resPreset = v
                        model.setQuality(q)
                    }

                    presetRow(
                        title: model.tr("帧率", "Frame Rate"),
                        options: QualityPrefs.fpsOptions,
                        selectedValue: model.quality.fpsPreset
                    ) { v in
                        var q = model.quality
                        q.fpsPreset = v
                        model.setQuality(q)
                    }

                    presetRow(
                        title: model.tr("码率上限", "Max Bitrate"),
                        options: QualityPrefs.mbpsOptions,
                        selectedValue: model.quality.mbpsPreset
                    ) { v in
                        var q = model.quality
                        q.mbpsPreset = v
                        model.setQuality(q)
                    }
                }
            }

            glassCard(title: model.tr("连接与显示", "Route & HUD")) {
                VStack(spacing: 10) {
                    if showRouteOption {
                        glassSwitchRow(
                            title: model.tr("只走中转", "Relay Only"),
                            isOn: Binding(get: { model.relayOnly }, set: { model.setRelayOnly($0) })
                        )
                    }
                    glassSwitchRow(
                        title: model.tr("显示帧率与延迟", "Show FPS & Latency HUD"),
                        isOn: Binding(get: { model.showStatsHud }, set: { model.setShowStatsHud($0) })
                    )
                }
            }
        }
    }

    private func presetRow(
        title: String,
        options: [QualityPrefs.Option],
        selectedValue: Int,
        onSelect: @escaping (Int) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.ControlCenter.textSecondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(options) { option in
                        let label = option.value == 0 ? model.tr(option.label, "Auto") : option.label
                        glassChip(title: label, selected: selectedValue == option.value) {
                            onSelect(option.value)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Subpage 4: Security & Privacy

    private var displayedPrivacyOverlay: Bool {
        if model.hostLinux { return true }
        return model.privacyScreen ? !model.privacyPhysical : model.vdisplayPreferences.privacyOverlay
    }

    private var securitySubpage: some View {
        VStack(spacing: 10) {
            glassCard(title: model.tr("隐私屏", "Privacy Screen")) {
                VStack(alignment: .leading, spacing: 10) {
                    Button {
                        playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                        model.togglePrivacyScreen()
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: model.privacyScreen ? (model.privacyPhysical ? "power" : "eye.slash.fill") : "eye.slash")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(model.privacyScreen ? Theme.ControlCenter.inkDark : Theme.ControlCenter.textPrimary)
                                .frame(width: 32, height: 32)
                                .background(
                                    model.privacyScreen ? Theme.ControlCenter.activeFill : Color.white.opacity(0.11),
                                    in: Circle()
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text(
                                    model.privacyScreen
                                        ? model.tr("关闭隐私屏", "Turn Off Privacy Screen")
                                        : model.tr("开启隐私屏", "Turn On Privacy Screen")
                                )
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(Theme.ControlCenter.textPrimary)

                                Text(privacySubtitle)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Theme.ControlCenter.textTertiary)
                            }

                            Spacer(minLength: 6)

                            if model.pendingPrivacy != nil {
                                ProgressView().tint(.white)
                            } else if model.privacyScreen {
                                Text(model.privacyPhysical ? model.tr("物理熄屏中", "Physical Off") : model.tr("黑屏遮罩中", "Overlay On"))
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Theme.ControlCenter.inkDark)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Theme.ControlCenter.activeFill, in: Capsule())
                            }
                        }
                        .padding(10)
                        .background(Color.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(model.pendingPrivacy != nil || !model.canTogglePrivacy)
                    .opacity((model.pendingPrivacy != nil || !model.canTogglePrivacy) ? 0.45 : 1)

                    if !model.hostMac {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(model.tr("隐私方式", "Privacy Mode"))
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(Theme.ControlCenter.textPrimary)
                                Spacer()
                                if model.privacyScreen {
                                    Text(model.tr("关闭隐私屏后可切换", "Turn off to switch"))
                                        .font(.system(size: 10))
                                        .foregroundStyle(Theme.ControlCenter.textTertiary)
                                }
                            }

                            glassSegmented(
                                options: [
                                    (true, model.tr("黑屏遮罩", "Black Overlay")),
                                    (false, model.tr("物理熄屏", "Physical Off")),
                                ],
                                selection: displayedPrivacyOverlay,
                                disabled: !model.privacyAllowed || model.privacyScreen || model.pendingPrivacy != nil,
                                disabledValues: model.hostLinux ? [false] : []
                            ) { overlay in
                                if !overlay && model.hostLinux { return }
                                if !overlay && !model.vdisplayPreferences.canSelectPhysicalPrivacy(driver: model.vdriverStatus) {
                                    showPrivacyDriverHint = true
                                    return
                                }
                                model.setPrivacyOverlay(overlay)
                            }
                        }
                    }

                    glassSwitchRow(
                        title: model.tr("连接时自动开启隐私屏", "Auto-Enable Privacy Screen on Connect"),
                        isOn: Binding(
                            get: { model.vdisplayPreferences.autoPrivacy },
                            set: { model.setAutoPrivacy($0) }
                        ),
                        disabled: !model.privacyAllowed || (!model.vdisplayPreferences.autoPrivacy &&
                            !model.vdisplayPreferences.canEnableAutoPrivacy(hostMac: model.hostMac, driver: model.vdriverStatus))
                    )

                    glassSwitchRow(
                        title: model.tr("断开连接时自动锁屏", "Lock on Disconnect"),
                        isOn: Binding(
                            get: { model.privacyScreen || model.vdisplayPreferences.lockOnDisconnect },
                            set: { model.setLockOnDisconnect($0) }
                        ),
                        disabled: !model.privacyAllowed || model.privacyScreen || model.phase != .connected
                    )

                    if model.remoteLocked && model.remoteCanUnlock {
                        Button {
                            playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                            model.triggerManualUnlock()
                        } label: {
                            HStack {
                                Label(model.tr("解锁电脑", "Unlock Computer"), systemImage: "lock.open.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Theme.ControlCenter.inkDark)
                                Spacer()
                                if !model.hasActiveUnlockCredential {
                                    Text(model.tr("未配置凭据", "Not Set"))
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(Theme.ControlCenter.inkDark.opacity(0.65))
                                }
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            .background(Theme.ControlCenter.activeFill, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - Subpage 5: Input, Peripherals, PiP & Clipboard

    private var inputSubpage: some View {
        VStack(spacing: 10) {
            glassCard(title: model.tr("画中画与触控", "PiP & Touch")) {
                VStack(alignment: .leading, spacing: 10) {
                    Button {
                        playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                        onClose()
                        model.togglePictureInPicture()
                    } label: {
                        HStack {
                            Label(
                                model.pictureInPicturePhase == .idle
                                    ? model.tr("开启画中画", "Start Picture in Picture")
                                    : model.tr("关闭画中画", "Stop Picture in Picture"),
                                systemImage: model.pictureInPicturePhase == .idle ? "pip.enter" : "pip.exit"
                            )
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.ControlCenter.textPrimary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Theme.ControlCenter.textTertiary)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 36)
                        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(model.pictureInPicturePhase == .stopping ||
                              (model.pictureInPicturePhase == .idle && !model.canStartPictureInPicture))
                    .opacity((model.pictureInPicturePhase == .stopping ||
                              (model.pictureInPicturePhase == .idle && !model.canStartPictureInPicture)) ? 0.45 : 1)

                    glassSwitchRow(
                        title: model.tr("原生多点触控", "Native Multi-Touch"),
                        subtitle: model.touchCapable
                            ? model.tr("最多直传 10 个触点，多指手势交给电脑处理。", "Forward up to 10 fingers directly to the computer.")
                            : model.tr("当前主机或会话不支持原生触控。", "Native touch is unavailable in this session."),
                        isOn: Binding(
                            get: { model.touchMode == .native },
                            set: { model.setTouchMode($0 ? .native : model.defaultTouchMode) }
                        ),
                        disabled: !model.touchCapable || !model.canSendSessionInput
                    )
                }
            }

            if UIDevice.current.userInterfaceIdiom == .pad, isStreaming {
                glassCard(title: model.tr("外接鼠标锁定", "External Mouse Lock")) {
                    VStack(alignment: .leading, spacing: 8) {
                        if screen.mouseLockPaused {
                            Button {
                                playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                                screen.cancelPausedMouseLock()
                            } label: {
                                Label(model.tr("取消鼠标自动恢复", "Cancel Mouse Lock Resume"), systemImage: "lock.open")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Theme.ControlCenter.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 34)
                                    .background(Color.white.opacity(0.11), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        } else {
                            Button {
                                playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                                onLockMouse()
                            } label: {
                                Label(model.tr("锁定外接鼠标", "Lock External Mouse"), systemImage: "computermouse")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Theme.ControlCenter.inkDark)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 34)
                                    .background(Theme.ControlCenter.activeFill, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        Text(model.tr(
                            "短按 Esc 发送到电脑，长按 1 秒或轻点「解锁鼠标」退出锁定。",
                            "Tap Esc to send to the computer. Hold for 1 second or tap Unlock Mouse to release."
                        ))
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.ControlCenter.textTertiary)
                    }
                }
            }

            if model.phase == .connected {
                glassCard(title: model.tr("剪贴板", "Clipboard")) {
                    VStack(alignment: .leading, spacing: 10) {
                        glassSwitchRow(
                            title: model.tr("剪贴板双向同步", "Clipboard Sync"),
                            isOn: Binding(
                                get: { model.clipboardSyncEnabled },
                                set: { model.setClipboardSyncEnabled($0) }
                            )
                        )
                        if model.clipboardSyncEnabled {
                            glassSwitchRow(
                                title: model.tr("切回前台自动发送到电脑", "Auto-Send on Foreground"),
                                isOn: Binding(
                                    get: { model.clipboardAutoPush },
                                    set: { model.setClipboardAutoPush($0) }
                                )
                            )
                        }
                        HStack {
                            Text(model.tr("手动发送剪贴板到电脑", "Send Clipboard to \(model.hostShortName)"))
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(Theme.ControlCenter.textPrimary)
                            Spacer()
                            PasteButton(payloadType: ClipboardTransferItem.self) { items in
                                if let first = items.first {
                                    model.sendClipboardFromPasteButton(first.payload)
                                }
                            }
                            .labelStyle(.titleAndIcon)
                            .controlSize(.small)
                            .tint(Theme.ControlCenter.activeFill)
                        }
                        if let status = model.lastClipboardStatus {
                            Text(status.label(isEnglish: model.isEnglish, host: model.hostShortName))
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.ControlCenter.textTertiary)
                        }
                    }
                }
            }

            if model.phase == .connected && !model.hostMac {
                glassCard(title: model.tr("外接手柄", "Game Controllers"), meta: gamepadDriverStatus) {
                    VStack(alignment: .leading, spacing: 10) {
                        glassSwitchRow(
                            title: model.tr("转发外接手柄", "Forward Controllers"),
                            isOn: $model.gamepadEnabled
                        )

                        if !gamepads.names.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(gamepads.names, id: \.self) { name in
                                    Text(name)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(Theme.ControlCenter.textSecondary)
                                }
                            }
                        }

                        glassSwitchRow(
                            title: model.tr("手柄震动", "Controller Rumble"),
                            isOn: $model.gamepadRumbleEnabled,
                            disabled: !model.gamepadEnabled
                        )

                        if model.gamepadDriver == .installing {
                            HStack(spacing: 8) {
                                ProgressView().tint(.white)
                                Text(model.tr("正在安装 ViGEmBus…", "Installing ViGEmBus…"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.ControlCenter.textSecondary)
                            }
                        }

                        if !model.gamepadDriverError.isEmpty {
                            Text(model.gamepadDriverError)
                                .font(.system(size: 10.5))
                                .foregroundStyle(Theme.ControlCenter.danger)
                        }

                        if model.gamepadDriver.canInstall {
                            Button {
                                gamepadInstallToken = model.sessionGeneration
                            } label: {
                                Text(model.tr("在电脑上安装手柄驱动…", "Install Controller Driver on PC…"))
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(Theme.ControlCenter.inkDark)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 32)
                                    .background(Theme.ControlCenter.activeFill, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Subpage 6: Touch & Feedback

    private var touchFeedbackSubpage: some View {
        VStack(spacing: 10) {
            glassCard(title: model.tr("波纹与震动反馈", "Ripple & Haptic Matrix")) {
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Text(model.tr("操作方式", "Mode"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(model.tr("波纹", "Ripple"))
                            .frame(width: 58)
                        Text(model.tr("震动", "Haptic"))
                            .frame(width: 64)
                    }
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.ControlCenter.textTertiary)

                    feedbackMatrixRow(
                        title: model.tr("触控板", "Trackpad"),
                        ripple: model.feedbackPrefs.trackpadRipple,
                        onToggleRipple: {
                            playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                            var prefs = model.feedbackPrefs
                            prefs.trackpadRipple.toggle()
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

                    feedbackMatrixRow(
                        title: model.tr("直触", "Direct"),
                        ripple: model.feedbackPrefs.directRipple,
                        onToggleRipple: {
                            playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                            var prefs = model.feedbackPrefs
                            prefs.directRipple.toggle()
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

                    feedbackMatrixRow(
                        title: model.tr("键盘与滚轮", "Keys & Wheel"),
                        ripple: nil,
                        onToggleRipple: nil,
                        haptic: model.feedbackPrefs.keyboardWheelHaptic,
                        onCycleHaptic: {
                            var prefs = model.feedbackPrefs
                            prefs.keyboardWheelHaptic = prefs.keyboardWheelHaptic.next()
                            model.updateFeedbackPrefs(prefs)
                            previewFeedbackHaptic(level: prefs.keyboardWheelHaptic)
                        }
                    )

                    feedbackMatrixRow(
                        title: model.tr("界面按钮", "UI Controls"),
                        ripple: nil,
                        onToggleRipple: nil,
                        haptic: model.feedbackPrefs.uiHaptic,
                        onCycleHaptic: {
                            var prefs = model.feedbackPrefs
                            prefs.uiHaptic = prefs.uiHaptic.next()
                            model.updateFeedbackPrefs(prefs)
                            previewFeedbackHaptic(level: prefs.uiHaptic)
                        }
                    )
                }
            }

            glassCard(title: model.tr("辅助轮盘与键盘", "Wheels & Auto-Keyboard")) {
                VStack(spacing: 10) {
                    glassSwitchRow(
                        title: model.tr("悬浮滚轮", "Floating Scroll Wheel"),
                        isOn: Binding(
                            get: { model.feedbackPrefs.showScrollWheel },
                            set: {
                                var prefs = model.feedbackPrefs
                                prefs.showScrollWheel = $0
                                model.updateFeedbackPrefs(prefs)
                            }
                        )
                    )
                    glassSwitchRow(
                        title: model.tr("缩放平移轮盘", "Zoom Pan Wheel"),
                        isOn: Binding(
                            get: { model.feedbackPrefs.showPanWheel },
                            set: {
                                var prefs = model.feedbackPrefs
                                prefs.showPanWheel = $0
                                model.updateFeedbackPrefs(prefs)
                            }
                        )
                    )
                    glassSwitchRow(
                        title: model.tr("三指轻点直接弹出系统键盘", "Three-Finger Tap Opens System Keyboard"),
                        isOn: Binding(
                            get: { model.feedbackPrefs.threeFingerAutoIme },
                            set: {
                                var prefs = model.feedbackPrefs
                                prefs.threeFingerAutoIme = $0
                                model.updateFeedbackPrefs(prefs)
                            }
                        )
                    )
                    glassSwitchRow(
                        title: model.tr("点击输入框自动弹出键盘", "Auto-Open Keyboard on Text Fields"),
                        isOn: Binding(
                            get: { model.feedbackPrefs.tapTextAutoIme },
                            set: {
                                var prefs = model.feedbackPrefs
                                prefs.tapTextAutoIme = $0
                                model.updateFeedbackPrefs(prefs)
                            }
                        )
                    )

                    if !model.feedbackPrefs.isDefault {
                        Button {
                            let level = model.feedbackPrefs.uiHaptic
                            model.resetFeedbackPrefs()
                            playFeedbackHaptic(level: level, style: .light)
                        } label: {
                            Label(model.tr("恢复默认", "Reset Defaults"), systemImage: "arrow.counterclockwise")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(Theme.ControlCenter.danger)
                                .frame(maxWidth: .infinity)
                                .frame(height: 32)
                                .background(Theme.ControlCenter.dangerFill, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func feedbackMatrixRow(
        title: String,
        ripple: Bool?,
        onToggleRipple: (() -> Void)?,
        haptic: HapticLevel,
        onCycleHaptic: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.ControlCenter.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)

            Group {
                if let ripple, let onToggleRipple {
                    glassPillToggle(title: ripple ? model.tr("开", "On") : model.tr("关", "Off"), active: ripple, action: onToggleRipple)
                } else {
                    Text("—")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.26))
                }
            }
            .frame(width: 58)

            glassPillToggle(title: haptic.label(isEnglish: model.isEnglish), active: haptic != .off, action: onCycleHaptic)
                .frame(width: 64)
        }
        .padding(.vertical, 3)
    }

    // MARK: - Subpage 7: File Transfer (24pt circular × dismiss)

    private var fileTransferSubpage: some View {
        VStack(spacing: 10) {
            if model.activeDevice != nil {
                HStack(spacing: 8) {
                    Button {
                        playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                        importingFiles = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 11.5, weight: .bold))
                            Text(model.tr("发文件", "Send Files"))
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(Theme.ControlCenter.inkDark)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(Theme.ControlCenter.activeFill, in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                        pickingPhotos = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "photo")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text(model.tr("发照片或视频", "Photos / Videos"))
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(Theme.ControlCenter.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(Theme.ControlCenter.controlFill, in: Capsule())
                        .overlay {
                            Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.6)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            if !files.texts.isEmpty {
                glassCard(title: model.tr("收到的文字", "Received Text")) {
                    VStack(spacing: 7) {
                        ForEach(files.texts) { item in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(model.tr("\(peerName(item.peer)) 发来文字", "Text from \(peerName(item.peer))"))
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(Theme.ControlCenter.textTertiary)
                                    Spacer()
                                    Button {
                                        files.dismissText(item)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 9.5, weight: .bold))
                                            .foregroundStyle(Theme.ControlCenter.textPrimary)
                                            .frame(width: 24, height: 24)
                                            .background(Color.white.opacity(0.115), in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(model.tr("关闭", "Dismiss"))
                                }
                                Text(verbatim: item.text)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Theme.ControlCenter.textPrimary)
                                    .lineLimit(3)
                                HStack(spacing: 8) {
                                    if let link = item.link {
                                        Button(model.tr("打开链接", "Open Link")) {
                                            UIApplication.shared.open(link) { ok in
                                                if !ok { model.showToast(model.tr("无法打开链接", "Couldn't open link")) }
                                            }
                                        }
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(Theme.ControlCenter.inkDark)
                                        .padding(.horizontal, 10)
                                        .frame(height: 24)
                                        .background(Theme.ControlCenter.activeFill, in: Capsule())
                                    }
                                    Button(model.tr("复制", "Copy")) {
                                        UIPasteboard.general.string = item.text
                                        model.showToast(model.tr("已复制", "Copied"))
                                    }
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(Theme.ControlCenter.textPrimary)
                                    .padding(.horizontal, 10)
                                    .frame(height: 24)
                                    .background(Color.white.opacity(0.12), in: Capsule())
                                }
                            }
                            .padding(9)
                            .background(Color.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                }
            }

            glassCard(title: model.tr("传输记录", "Transfers"), meta: "\(files.visibleJobs.count)") {
                if files.visibleJobs.isEmpty {
                    Text(model.tr("暂无传输记录", "No transfers yet"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.ControlCenter.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 12)
                } else {
                    VStack(spacing: 7) {
                        ForEach(files.visibleJobs) { job in
                            transferJobRow(job)
                        }
                    }
                }
            }
        }
    }

    private func transferJobRow(_ job: TransferJob) -> some View {
        let detail = (job.phase == "Failed" ? job.errorMessage : nil)
            ?? (job.progressLine.isEmpty ? transferPhaseLabel(job.phase) : job.progressLine)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: job.isReceive ? "arrow.down" : "arrow.up")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.ControlCenter.textPrimary)
                    .frame(width: 24, height: 24)
                    .background(Color.white.opacity(0.12), in: Circle())

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(job.title.isEmpty ? model.tr("文件传输", "File Transfer") : job.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Theme.ControlCenter.textPrimary)
                        .lineLimit(1)

                    Text("\(peerName(job.peerId)) · \(detail)")
                        .font(.system(size: 10))
                        .foregroundStyle(job.phase == "Failed" ? Theme.ControlCenter.danger : Theme.ControlCenter.textTertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Text(transferPhaseLabel(job.phase))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(transferPhaseColor(job.phase))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(transferPhaseColor(job.phase).opacity(0.16), in: Capsule())

                if !job.isActive && !job.canCancel {
                    Button {
                        playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                        files.dismissJob(job.jobId)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Theme.ControlCenter.textPrimary)
                            .frame(width: 24, height: 24)
                            .background(Color.white.opacity(0.115), in: Circle())
                            .overlay {
                                Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(model.tr("清除此条记录", "Dismiss transfer"))
                }
            }

            if job.isActive || job.phase == "Completed" {
                GeometryReader { barGeo in
                    let pct = CGFloat(job.progressFraction)
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.black.opacity(0.36))
                        Capsule()
                            .fill(Theme.ControlCenter.activeFill)
                            .frame(width: max(0, barGeo.size.width * pct))
                    }
                }
                .frame(height: 4)
            }

            if job.canRetry || job.canCancel || (job.isReceive && job.phase == "Completed" && job.savedURL != nil) {
                HStack(spacing: 8) {
                    if job.canRetry {
                        Button(model.tr("重试", "Retry")) {
                            files.retry(job.jobId, model: model)
                        }
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Theme.ControlCenter.inkDark)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(Theme.ControlCenter.activeFill, in: Capsule())
                        .buttonStyle(.plain)
                    }
                    if job.canCancel {
                        Button(model.tr("取消", "Cancel")) {
                            files.cancel(job.jobId, model: model)
                        }
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Theme.ControlCenter.danger)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(Theme.ControlCenter.dangerFill, in: Capsule())
                        .buttonStyle(.plain)
                    }
                    if job.isReceive, job.phase == "Completed", let url = job.savedURL {
                        Button(model.tr("打开", "Open")) {
                            previewURL = url
                        }
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Theme.ControlCenter.textPrimary)
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(Color.white.opacity(0.12), in: Capsule())
                        .buttonStyle(.plain)

                        ShareLink(item: url) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(Theme.ControlCenter.textPrimary)
                                .frame(width: 28, height: 24)
                                .background(Color.white.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(Color.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
    }

    // MARK: - Reusable Dark Liquid Glass Controls

    private func glassCard<Content: View>(
        title: String,
        meta: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.ControlCenter.textSecondary)
                Spacer()
                if let meta {
                    Text(meta)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.ControlCenter.textTertiary)
                        .monospacedDigit()
                }
            }
            content()
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .background(glassCardBackground(cornerRadius: 20))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Theme.ControlCenter.rimGradient, lineWidth: 0.7)
                .allowsHitTesting(false)
        }
    }

    private func glassCardBackground(cornerRadius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [Theme.ControlCenter.cardTop, Theme.ControlCenter.cardBottom],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
    }

    private func glassChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
            action()
        } label: {
            Text(title)
                .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? Theme.ControlCenter.inkDark : Theme.ControlCenter.textPrimary.opacity(0.88))
                .padding(.horizontal, 10)
                .frame(height: 25)
                .background(
                    selected ? Theme.ControlCenter.activeFill : Color.white.opacity(0.095),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }

    private func glassPillToggle(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(active ? Theme.ControlCenter.inkDark : Theme.ControlCenter.textSecondary)
                .frame(minWidth: 44, minHeight: 24)
                .padding(.horizontal, 8)
                .background(
                    active ? Theme.ControlCenter.activeFill : Color.white.opacity(0.09),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }

    private func glassSwitchRow(
        title: String,
        subtitle: String? = nil,
        isOn: Binding<Bool>,
        disabled: Bool = false
    ) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.ControlCenter.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.ControlCenter.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            GlassSwitch(isOn: isOn, disabled: disabled) {
                playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
            }
        }
        .opacity(disabled ? 0.45 : 1)
    }

    private func glassSegmented<T: Hashable>(
        options: [(T, String)],
        selection: T,
        disabled: Bool = false,
        disabledValues: Set<T> = [],
        onSelect: @escaping (T) -> Void
    ) -> some View {
        HStack(spacing: 3) {
            ForEach(options, id: \.0) { value, label in
                let isSelected = selection == value
                let itemDisabled = disabled || disabledValues.contains(value)
                Button {
                    guard !itemDisabled, !isSelected else { return }
                    playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                    onSelect(value)
                } label: {
                    Text(label)
                        .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? Theme.ControlCenter.inkDark : Theme.ControlCenter.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 24)
                        .background(
                            isSelected ? Theme.ControlCenter.activeFill : Color.clear,
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .disabled(itemDisabled)
                .opacity(disabledValues.contains(value) ? 0.4 : 1)
            }
        }
        .padding(3)
        .background(Color.black.opacity(0.30), in: Capsule())
        .overlay {
            Capsule().strokeBorder(Color.white.opacity(0.11), lineWidth: 0.6)
        }
        .opacity(disabled ? 0.45 : 1)
    }

    // MARK: - Helpers & Live Summaries

    private func navigate(to next: Page) {
        if reduceMotion {
            page = next
        } else {
            withAnimation(Theme.Motion.quick) { page = next }
        }
    }

    private func pageTitle(_ target: Page) -> String {
        switch target {
        case .root: return model.tr("控制中心", "Control Center")
        case .display: return model.tr("显示器管理", "Displays")
        case .audio: return model.tr("声音设置", "Audio")
        case .quality: return model.tr("画面与连接方式", "Picture & Route")
        case .security: return model.tr("隐私与安全", "Privacy & Security")
        case .input: return model.tr("输入与外设", "Input & Peripherals")
        case .touchFeedback: return model.tr("触控与反馈", "Touch & Feedback")
        case .fileTransfer: return model.tr("文件传输", "File Transfers")
        }
    }

    private var audioHeaderSummary: String {
        guard model.audioEnabled else { return model.tr("未传回本机", "Stream Off") }
        return model.audio.statusSummary
    }

    private var qualitySummary: String {
        let path = telemetry.stats.pathLabel(isEnglish: model.isEnglish)
        let res = QualityPrefs.resOptions.first(where: { $0.value == model.quality.resPreset })?.label ?? "自动"
        let fps = QualityPrefs.fpsOptions.first(where: { $0.value == model.quality.fpsPreset })?.label ?? "自动"
        let resText = model.quality.resPreset == 0 ? model.tr("自动", "Auto") : res
        let fpsText = model.quality.fpsPreset == 0 ? model.tr("自动", "Auto") : fps
        return path.isEmpty ? "\(resText) · \(fpsText)" : "\(path) · \(resText) · \(fpsText)"
    }

    private var securitySummary: String {
        if model.privacyScreen {
            return model.privacyPhysical ? model.tr("物理熄屏中", "Physical Off") : model.tr("黑屏遮罩中", "Overlay On")
        }
        return model.tr("已关闭", "Off")
    }

    private var inputSummary: String {
        switch model.touchMode {
        case .trackpad: return model.tr("触控板", "Trackpad")
        case .direct: return model.tr("直触", "Direct")
        case .native: return model.tr("多点触控", "Multi-Touch")
        }
    }

    private var fileTransferSummary: String {
        let active = files.visibleJobs.filter(\.isActive)
        if let first = active.first {
            let pct = Int((first.progressFraction * 100).rounded())
            return model.tr("\(active.count) 项传输中 · \(pct)%", "\(active.count) active · \(pct)%")
        }
        if let latest = files.visibleJobs.first {
            return latest.title.isEmpty ? transferPhaseLabel(latest.phase) : latest.title
        }
        return model.tr("暂无传输记录", "No transfers yet")
    }

    private var connectionMetricsLine: String {
        let stats = telemetry.stats
        var parts = ["\(stats.fps) fps", "\(stats.rttMs) ms"]
        let path = stats.pathLabel(isEnglish: model.isEnglish)
        if !path.isEmpty { parts.append(path) }
        return parts.joined(separator: " · ")
    }

    private var privacySubtitle: String {
        if !model.privacyAllowed && !model.privacyScreen {
            return model.tr("当前会话没有隐私控制权限", "Privacy controls unavailable")
        }
        if model.privacyScreen {
            return model.privacyPhysical
                ? model.tr("点击恢复电脑物理屏幕", "Tap to restore host displays")
                : model.tr("点击撤下电脑黑屏遮罩", "Tap to remove black overlay")
        }
        if model.hostMac {
            return model.tr("隐藏 Mac 屏幕并停用本机键鼠", "Hide Mac displays and block local input")
        }
        return displayedPrivacyOverlay
            ? model.tr("以黑屏遮罩隐藏电脑屏幕", "Hide host screen with black overlay")
            : model.tr("以物理熄屏关闭电脑显示器", "Power off host physical monitors")
    }

    private var gamepadDriverStatus: String {
        switch model.gamepadDriver {
        case .unknown: return model.tr("主机未报告", "Not reported")
        case .missing: return model.tr("未安装", "Not installed")
        case .installing: return model.tr("安装中", "Installing")
        case .installed: return model.tr("已安装", "Installed")
        case .failed: return model.tr("安装失败", "Install failed")
        }
    }

    private func peerName(_ id: String) -> String {
        model.devices.first { $0.id == id }?.displayName ?? String(id.prefix(8))
    }

    private func transferPhaseLabel(_ phase: String) -> String {
        switch phase {
        case "Preparing": return model.tr("准备中", "Preparing")
        case "Transferring": return model.tr("传输中", "Transferring")
        case "Reconnecting": return model.tr("重连中", "Reconnecting")
        case "Completed": return model.tr("已完成", "Completed")
        case "Cancelled": return model.tr("已取消", "Cancelled")
        case "Failed": return model.tr("失败", "Failed")
        default: return phase
        }
    }

    private func transferPhaseColor(_ phase: String) -> Color {
        switch phase {
        case "Reconnecting": return Theme.ControlCenter.warn
        case "Completed": return Theme.ControlCenter.pingGreen
        case "Failed": return Theme.ControlCenter.danger
        default: return Theme.ControlCenter.textPrimary
        }
    }
}

/// Pure-white Liquid Glass switch (`SLIM-G6-A`, zero system blue/green tint).
private struct GlassSwitch: View {
    @Binding var isOn: Bool
    var disabled: Bool = false
    var onToggle: () -> Void = {}

    var body: some View {
        Button {
            guard !disabled else { return }
            onToggle()
            withAnimation(Theme.Motion.quick) {
                isOn.toggle()
            }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? Theme.ControlCenter.activeFill : Color.black.opacity(0.34))
                    .overlay {
                        Capsule().strokeBorder(
                            Color.white.opacity(isOn ? 1.0 : 0.16),
                            lineWidth: 0.6
                        )
                    }
                    .frame(width: 38, height: 22)

                Circle()
                    .fill(isOn ? Theme.ControlCenter.inkDark : Color.white.opacity(0.88))
                    .frame(width: 18, height: 18)
                    .padding(2)
            }
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}