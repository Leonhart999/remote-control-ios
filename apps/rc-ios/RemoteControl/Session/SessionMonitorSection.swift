import SwiftUI

/// Monitor selection and lifecycle commands shared by fullscreen and the hub.
struct SessionMonitorSection: View {
    @ObservedObject var model: AppModel
    var onSelect: () -> Void = {}
    let onCreate: () -> Void

    @State private var pendingRemoval: MonitorInfo?

    private var activeDpiMonitor: MonitorInfo? {
        guard let monitor = model.monitors.first(where: { $0.index == model.currentMonitor }),
              monitor.supportsDpiScaling else {
            return nil
        }
        return monitor
    }

    var body: some View {
        Section("显示器") {
            ForEach(model.monitors) { monitor in
                HStack {
                    Button {
                        model.selectMonitor(monitor.index)
                        onSelect()
                    } label: {
                        VStack(alignment: .leading) {
                            Label(monitor.title, systemImage: monitor.isVirtual ? "display.2" : "display")
                            Text(monitor.detail)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityAddTraits(monitor.index == model.currentMonitor ? .isSelected : [])
                    if monitor.index == model.currentMonitor {
                        Image(systemName: "checkmark").accessibilityHidden(true)
                    }
                    if monitor.isVirtual && !monitor.displayID.isEmpty {
                        Button(role: .destructive) { pendingRemoval = monitor } label: {
                            Label("关闭 \(monitor.title)", systemImage: "xmark.circle")
                                .labelStyle(.iconOnly)
                                .frame(minWidth: Theme.Size.hit, minHeight: Theme.Size.hit)
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            Button(action: onCreate) {
                Label("新建虚拟屏", systemImage: "plus.rectangle")
            }
            .disabled(!model.canOpenVirtualDisplay)
            if model.virtualDisplayCount >= AppModel.maxVirtualDisplays {
                Text("已达到 \(AppModel.maxVirtualDisplays) 块虚拟屏的上限")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let error = model.vdisplayError {
                Text(error).font(.footnote).foregroundStyle(.red)
            }
        }
        if let monitor = activeDpiMonitor {
            dpiScalingSection(for: monitor)
        }
        Section {
            Button(action: model.togglePrivacyScreen) {
                HStack {
                    Label(
                        model.privacyScreen
                            ? model.tr("关闭隐私屏（恢复电脑物理屏幕）", "Turn Off Privacy Screen")
                            : model.tr("开启隐私屏（隐藏电脑物理屏幕）", "Turn On Privacy Screen"),
                        systemImage: model.privacyScreen ? "eye.slash.fill" : "eye.slash"
                    )
                    Spacer()
                    if model.pendingPrivacy != nil {
                        ProgressView()
                    } else if model.privacyScreen {
                        Text(model.tr("已开启", "On"))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }
            .disabled(model.pendingPrivacy != nil || (!model.canTogglePrivacy && model.vdriverStatus == .installed))

            Toggle(
                isOn: Binding(
                    get: { model.vdisplayPreferences.autoPrivacy },
                    set: { model.setAutoPrivacy($0) }
                )
            ) {
                Label(model.tr("连接时自动开启隐私屏", "Auto-Enable Privacy Screen on Connect"), systemImage: "lock.display")
            }

            Toggle(
                isOn: Binding(
                    get: { model.privacyScreen || model.lockOnDisconnect },
                    set: { model.setLockOnDisconnect($0) }
                )
            ) {
                VStack(alignment: .leading, spacing: 2) {
                    Label(
                        model.tr("断开时自动锁屏", "Lock on Disconnect"),
                        systemImage: "lock.fill"
                    )
                    if model.privacyScreen {
                        Text(model.tr("隐私屏开启期间自动生效", "Always on while privacy screen is active"))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(model.privacyScreen)
        } header: {
            Text(model.tr("隐私与安全", "Privacy & Security"))
        } footer: {
            Text(
                !model.privacyScreen && model.vdriverStatus != .installed
                    ? model.tr("启用隐私屏需要先在电脑上安装虚拟显示驱动（点击上方按钮可打开驱动安装页）。", "Requires the virtual display driver on the host computer.")
                    : model.tr("开启后将关闭电脑的物理显示器画面，仅在本设备显示，断开连接后自动恢复。", "Blanks the host's physical monitors while connected and restores them on disconnect.")
            )
        }
        .confirmationDialog("关闭虚拟屏", isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }), titleVisibility: .visible, presenting: pendingRemoval) { monitor in
            Button("关闭 \(monitor.title)", role: .destructive) {
                if let current = model.monitors.first(where: { $0.displayID == monitor.displayID && $0.kind == monitor.kind }) {
                    model.closeVirtualDisplay(current)
                }
            }
            Button("取消", role: .cancel) {}
        } message: { monitor in
            Text(monitor.kind == .persistent ? "关闭常驻虚拟屏会同时删除电脑上保存的显示器配置。" : "该虚拟屏将从电脑上移除。")
        }
    }

    @ViewBuilder
    private func dpiScalingSection(for monitor: MonitorInfo) -> some View {
        let activeDpi = model.activeMonitorDpi(for: monitor.displayID)
        Section {
            HStack {
                Label(model.tr("Windows 缩放", "Windows Scaling"), systemImage: "textformat.size")
                Spacer()
                Text("\(monitor.dpiPercent)%")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    dpiChip(
                        title: model.tr("恢复默认", "Reset Default"),
                        selected: activeDpi == 0
                    ) {
                        model.setMonitorDpi(monitorId: monitor.displayID, dpiPercent: 0)
                    }
                    ForEach(monitor.dpiSteps, id: \.self) { step in
                        dpiChip(
                            title: "\(step)%",
                            selected: activeDpi == step
                        ) {
                            model.setMonitorDpi(monitorId: monitor.displayID, dpiPercent: step)
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            Toggle(
                isOn: Binding(
                    get: { model.vdisplayPreferences.rememberMonitorDpi },
                    set: { model.setRememberMonitorDpi($0) }
                )
            ) {
                Label(model.tr("记住缩放", "Remember Scaling"), systemImage: "bookmark")
            }
        } header: {
            Text(model.tr("当前屏缩放", "Display Scale"))
        } footer: {
            Text(model.tr(
                "调整当前屏幕的 Windows DPI 缩放比例；未开启“记住缩放”时，断开连接后自动还原。",
                "Adjusts Windows DPI scaling for the active monitor. Reverts on disconnect unless Remember Scaling is enabled."
            ))
        }
    }

    private func dpiChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.footnote.weight(selected ? .semibold : .regular))
                .monospacedDigit()
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(
                    Capsule()
                        .fill(selected ? Color.accentColor : Color.secondary.opacity(0.16))
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
