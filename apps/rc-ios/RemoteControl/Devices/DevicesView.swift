import SwiftUI

/// Computer list: LAN computers appear by themselves, others are added with a code.
/// Minimalist Android-parity top bar: title on left, only circular Liquid Glass '+' (tap: Add sheet,
/// long-press: QR scanner) and Settings gear on right.
struct DevicesView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var files = FileTransfers.shared
    @State private var showAdd = false
    @State private var showScanner = false
    @State private var showSettings = false
    @State private var showTransfers = false
    @State private var scannedCode: String?
    @State private var pendingImport: EasyTierRoom?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var available: [DeviceItem] {
        model.devices.filter { DeviceStatus(device: $0).isAvailable }
    }

    private var offline: [DeviceItem] {
        model.devices.filter { !DeviceStatus(device: $0).isAvailable }
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar

            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxl) {
                    if let err = model.initError {
                        InitErrorBanner(message: err)
                    }
                    if model.localNetworkDenied {
                        LocalNetworkBanner(onOpenSettings: model.openAppSettings)
                    }
                    if files.hasActivity {
                        FileTransfersBanner(model: model, onOpen: openTransfers)
                    }
                    availableSection
                    if !offline.isEmpty {
                        offlineSection
                    }
                }
                .padding(.horizontal, Theme.Spacing.xl)
                .padding(.vertical, Theme.Spacing.m)
                .animation(reduceMotion ? nil : Theme.Motion.gentle, value: model.devices)
            }
            .refreshable { model.refreshLan() }
        }
        .background {
            Theme.Colors.canvas.ignoresSafeArea()
        }
        .sheet(isPresented: $showAdd) {
            AddDeviceSheet(model: model).modifier(AppAppearanceModifier())
        }
        .sheet(isPresented: $showScanner, onDismiss: {
            guard let code = scannedCode else { return }
            scannedCode = nil
            model.pasteCode(code, showToastResult: true) { pendingImport = $0 }
        }) {
            PairingScannerSheet(
                uiHapticLevel: model.feedbackPrefs.uiHaptic,
                onCode: { scanned in
                    scannedCode = scanned
                    showScanner = false
                },
                openSettings: model.openAppSettings
            )
            .modifier(AppAppearanceModifier())
        }
        .sheet(isPresented: $showSettings) {
            SettingsSheet(model: model).modifier(AppAppearanceModifier())
        }
        .sheet(isPresented: $showTransfers) {
            FileTransfersSheet(model: model).modifier(AppAppearanceModifier())
        }
        .confirmEasyTierRelayImport($pendingImport, model: model) { model.showToast($0.message) }
        // Engine notices (remember refused, removed by a computer…) also show on this layer.
        .overlay { SessionToast(message: model.toast) }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: 12) {
            Text("Remote Control")
                .font(.system(size: 22, weight: .bold))
                .tracking(-0.4)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 8) {
                DevicesAddCircleButton(
                    hapticLevel: model.feedbackPrefs.uiHaptic,
                    accessibilityLabel: MobileUiStrings.devicesAddSheetTitle(isChinese: !model.isEnglish),
                    accessibilityHint: model.tr("轻点添加，长按直接扫描二维码", "Tap to add, long-press to scan QR code"),
                    scanActionTitle: model.tr("扫描二维码", "Scan QR Code"),
                    onTap: openAdd,
                    onLongPress: openScanner
                )
                DevicesNavCircleButton(
                    systemImage: "gearshape",
                    hapticLevel: model.feedbackPrefs.uiHaptic,
                    accessibilityLabel: MobileUiStrings.commonSettings(isChinese: !model.isEnglish),
                    action: openSettings
                )
            }
        }
        .padding(.leading, Theme.Spacing.xl)
        .padding(.trailing, Theme.Spacing.l)
        .frame(height: 54)
    }

    // MARK: - Sections

    private var availableSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            DeviceSectionHeader(title: MobileUiStrings.devicesDiscoveredSection(isChinese: !model.isEnglish), count: available.count)
            if available.isEmpty {
                ScanningCard(state: emptyState, hint: emptyHint, onAdd: openAdd)
            } else {
                DeviceGrid(model: model, devices: available)
            }
        }
    }

    private var offlineSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            DeviceSectionHeader(title: MobileUiStrings.devicesOfflineSection(isChinese: !model.isEnglish), count: offline.count)
            DeviceGrid(model: model, devices: offline)
        }
    }

    // MARK: - Text

    /// Scanning only when a scan can find something; otherwise a static empty state.
    private var emptyState: ScanningCard.Kind {
        if model.initError != nil { return .engineDown }
        if !model.hasLanTargets { return .noLan }
        if model.localNetworkDenied { return .lanDenied }
        return offline.isEmpty ? .scanning : .nothingOnline
    }

    private var emptyHint: String {
        let extra = model.ownRelayCount > 0
            ? model.tr(" · 已配置 \(model.ownRelayCount) 个自建中转", " · \(model.ownRelayCount) private relay(s)")
            : ""
        switch emptyState {
        case .scanning, .nothingOnline:
            return model.tr(
                "同一局域网的电脑会自动出现；远程连接请点右上角 +\(extra)",
                "Computers on the same LAN appear automatically; tap + in the top right for remote access\(extra)"
            )
        case .lanDenied:
            return model.tr(
                "请在「设置 › 隐私与安全性 › 本地网络」中允许本地网络权限；远程连接请点右上角 +\(extra)",
                "Allow Local Network access in Settings › Privacy & Security › Local Network; tap + for remote access\(extra)"
            )
        case .noLan, .engineDown:
            return model.tr(
                "远程连接请点右上角 +\(extra)",
                "Tap + in the top right for remote access\(extra)"
            )
        }
    }

    // MARK: - Actions

    private func openAdd() { showAdd = true }
    private func openScanner() { showScanner = true }
    private func openSettings() { showSettings = true }
    private func openTransfers() { showTransfers = true }
}

/// Circular 36pt Liquid Glass '+' button supporting both tap (open Add sheet) and long-press (QR scanner).
private struct DevicesAddCircleButton: View {
    let hapticLevel: HapticLevel
    let accessibilityLabel: String
    let accessibilityHint: String
    let scanActionTitle: String
    let onTap: () -> Void
    let onLongPress: () -> Void

    @State private var isPressed = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isDark = colorScheme == .dark
        Image(systemName: "plus")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.primary)
            .frame(width: 36, height: 36)
            .floatingGlass(in: Circle(), interactive: true)
            .overlay {
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(isDark ? 0.42 : 0.92), location: 0.0),
                                .init(color: Color.white.opacity(isDark ? 0.12 : 0.35), location: 0.38),
                                .init(color: Color.clear, location: 0.66),
                                .init(color: Color.white.opacity(isDark ? 0.22 : 0.65), location: 1.0),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
                    .allowsHitTesting(false)
            }
            .shadow(
                color: isDark ? Color.black.opacity(0.38) : Color(red: 25.0 / 255.0, green: 35.0 / 255.0, blue: 58.0 / 255.0).opacity(0.14),
                radius: 5,
                y: 2
            )
            .scaleEffect(isPressed && !reduceMotion ? 0.90 : 1.0)
            .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.66), value: isPressed)
            .frame(width: Theme.Size.hit, height: Theme.Size.hit)
            .contentShape(Circle())
            .onTapGesture {
                playFeedbackHaptic(level: hapticLevel, style: .light)
                onTap()
            }
            .onLongPressGesture(
                minimumDuration: 0.42,
                pressing: { pressing in
                    isPressed = pressing
                },
                perform: {
                    playFeedbackHaptic(level: hapticLevel, style: .medium)
                    onLongPress()
                }
            )
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityHint(accessibilityHint)
            .accessibilityAction { onTap() }
            .accessibilityAction(named: scanActionTitle) { onLongPress() }
    }
}

/// Circular 36pt Liquid Glass navigation icon button matching Android's `LiquidNavCircleButton`.
private struct DevicesNavCircleButton: View {
    let systemImage: String
    let hapticLevel: HapticLevel
    let accessibilityLabel: String
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        Button {
            playFeedbackHaptic(level: hapticLevel, style: .light)
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 15.5, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 36, height: 36)
                .floatingGlass(in: Circle(), interactive: true)
                .overlay {
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                stops: [
                                    .init(color: Color.white.opacity(isDark ? 0.42 : 0.92), location: 0.0),
                                    .init(color: Color.white.opacity(isDark ? 0.12 : 0.35), location: 0.38),
                                    .init(color: Color.clear, location: 0.66),
                                    .init(color: Color.white.opacity(isDark ? 0.22 : 0.65), location: 1.0),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.85
                        )
                        .allowsHitTesting(false)
                }
                .shadow(
                    color: isDark ? Color.black.opacity(0.38) : Color(red: 25.0 / 255.0, green: 35.0 / 255.0, blue: 58.0 / 255.0).opacity(0.14),
                    radius: 5,
                    y: 2
                )
                .frame(width: Theme.Size.hit, height: Theme.Size.hit)
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle(pressedScale: 0.90))
        .accessibilityLabel(accessibilityLabel)
    }
}
