import SwiftUI

/// Dark Liquid Glass virtual display creation modal matching Android `VirtualDisplayUi.kt`.
struct CreateVirtualDisplaySheet: View {
    @ObservedObject var model: AppModel
    @State private var automatic: Bool
    @State private var width: String
    @State private var height: String
    @State private var hz: String
    @State private var customHzMode: Bool

    @AppStorage(GlassTranslucency.storageKey) private var glassTranslucency = GlassTranslucency.defaultValue
    @AppStorage(GlassBlur.storageKey) private var glassBlur = GlassBlur.defaultValue

    private struct ResolutionPreset: Identifiable {
        let id: String
        let zhLabel: String
        let enLabel: String
        let width: Int
        let height: Int

        func label(isEnglish: Bool) -> String { isEnglish ? enLabel : zhLabel }
    }

    private static let resolutionPresets: [ResolutionPreset] = [
        .init(id: "720p", zhLabel: "720p", enLabel: "720p", width: 1280, height: 720),
        .init(id: "1080p", zhLabel: "1080p", enLabel: "1080p", width: 1920, height: 1080),
        .init(id: "2k", zhLabel: "2K", enLabel: "2K", width: 2560, height: 1440),
        .init(id: "4k", zhLabel: "4K", enLabel: "4K", width: 3840, height: 2160),
        .init(id: "phone", zhLabel: "手机竖", enLabel: "Phone", width: 1080, height: 2340),
    ]

    private static let presetRates = [60, 90, 120, 144]

    init(model: AppModel) {
        self.model = model
        let pref = model.vdisplayPreferences
        _automatic = State(initialValue: pref.autoMode)
        _width = State(initialValue: String(pref.custom.width))
        _height = State(initialValue: String(pref.custom.height))
        _hz = State(initialValue: String(pref.custom.hz))
        _customHzMode = State(initialValue: !Self.presetRates.contains(pref.custom.hz))
    }

    private var custom: VirtualDisplaySpec? {
        guard let w = Int(width.trimmingCharacters(in: .whitespaces)),
              let h = Int(height.trimmingCharacters(in: .whitespaces)),
              let rate = Int(hz.trimmingCharacters(in: .whitespaces)) else { return nil }
        return VirtualDisplaySpec(width: w, height: h, hz: rate)
    }

    private var canCreate: Bool {
        model.vdriverStatus == .installed
            && model.canOpenVirtualDisplay
            && (automatic || custom?.isValid == true)
    }

    private var selectedResolutionPresetID: String? {
        guard let w = Int(width), let h = Int(height) else { return nil }
        return Self.resolutionPresets.first(where: { $0.width == w && $0.height == h })?.id
    }

    private var selectedRateTag: Int {
        if customHzMode { return 0 }
        guard let rate = Int(hz), Self.presetRates.contains(rate) else { return 0 }
        return rate
    }

    var body: some View {
        ZStack {
            Color(red: 14.0 / 255.0, green: 16.0 / 255.0, blue: 22.0 / 255.0)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 10)

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 12) {
                        if model.creatingDisplayForNoDisplay {
                            infoBanner(
                                icon: "display.trianglebadge.exclamationmark",
                                text: model.tr(
                                    "对方没有可用显示器，新建虚拟屏即可开始控制。",
                                    "No displays available on the computer. Create a virtual display to start controlling."
                                ),
                                tint: Theme.ControlCenter.warn
                            )
                        }

                        if model.vdriverStatus == .installed {
                            sizeSection
                        } else {
                            driverInstallCard
                        }

                        if let error = model.vdisplayError {
                            infoBanner(icon: "exclamationmark.triangle.fill", text: error, tint: Theme.ControlCenter.danger)
                        }

                        if model.virtualDisplayCount >= AppModel.maxVirtualDisplays {
                            infoBanner(
                                icon: "info.circle.fill",
                                text: model.tr(
                                    "已达到 \(AppModel.maxVirtualDisplays) 块虚拟屏的上限",
                                    "Reached the limit of \(AppModel.maxVirtualDisplays) virtual displays"
                                ),
                                tint: Theme.ControlCenter.warn
                            )
                        }

                        createButton

                        driverStatusRow
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 20)
                }
            }
            .background(modalBackground)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(Theme.ControlCenter.rimStrongGradient, lineWidth: 1.0)
                    .allowsHitTesting(false)
            }
            .padding(8)
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 10) {
            Button {
                playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                model.dismissCreateVirtualDisplay()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .semibold))
                    Text(MobileUiStrings.commonBack(isChinese: !model.isEnglish))
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .foregroundStyle(Theme.ControlCenter.textPrimary)
                .padding(.leading, 8)
                .padding(.trailing, 11)
                .frame(height: 28)
                .background(Theme.ControlCenter.controlFill, in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(Theme.ControlCenter.rimGradient, lineWidth: 0.75)
                        .allowsHitTesting(false)
                }
            }
            .buttonStyle(.plain)

            Text(MobileUiStrings.displayVdModalTitle(isChinese: !model.isEnglish))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.ControlCenter.textPrimary)
                .lineLimit(1)

            Spacer(minLength: 8)

            Button {
                playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                model.dismissCreateVirtualDisplay()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.ControlCenter.textPrimary)
                    .frame(width: 28, height: 28)
                    .background(Theme.ControlCenter.controlFill, in: Circle())
                    .overlay {
                        Circle()
                            .strokeBorder(Theme.ControlCenter.rimGradient, lineWidth: 0.75)
                            .allowsHitTesting(false)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(MobileUiStrings.commonClose(isChinese: !model.isEnglish))
        }
    }

    // MARK: - Size & Presets

    private var sizeSection: some View {
        VStack(spacing: 12) {
            glassCard(title: model.tr("尺寸模式", "Display Mode")) {
                VStack(spacing: 10) {
                    segmentedBar(
                        options: [
                            (true, model.tr("自动（按本机）", "Auto (Match Device)")),
                            (false, MobileUiStrings.displayVdModeCustom(isChinese: !model.isEnglish)),
                        ],
                        selection: automatic
                    ) { next in
                        automatic = next
                    }

                    if automatic {
                        let spec = model.followingControllerSpec
                        HStack(spacing: 10) {
                            Image(systemName: "ipad.landscape")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.ControlCenter.inkDark)
                                .frame(width: 30, height: 30)
                                .background(Theme.ControlCenter.activeFill, in: Circle())

                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.tr("按本机规格自动创建", "Match This Device"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Theme.ControlCenter.textPrimary)
                                Text("\(spec.width)×\(spec.height) · \(spec.hz) Hz")
                                    .font(.system(size: 11, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(Theme.ControlCenter.textSecondary)
                            }
                            Spacer()
                        }
                        .padding(10)
                        .background(Color.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }

            if !automatic {
                glassCard(title: MobileUiStrings.sessionFsResolution(isChinese: !model.isEnglish)) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 3) {
                            ForEach(Self.resolutionPresets) { preset in
                                let selected = selectedResolutionPresetID == preset.id
                                Button {
                                    playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                                    width = String(preset.width)
                                    height = String(preset.height)
                                } label: {
                                    Text(preset.label(isEnglish: model.isEnglish))
                                        .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                        .foregroundStyle(selected ? Theme.ControlCenter.inkDark : Theme.ControlCenter.textSecondary)
                                        .frame(maxWidth: .infinity, minHeight: 26, maxHeight: 26)
                                        .background(selected ? Theme.ControlCenter.activeFill : Color.clear, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(3)
                        .background(Color.black.opacity(0.32), in: Capsule())
                        .overlay {
                            Capsule()
                                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
                                .allowsHitTesting(false)
                        }

                        HStack(spacing: 8) {
                            numericPillField(
                                label: model.tr("宽度", "Width"),
                                placeholder: "1920",
                                text: $width
                            )

                            Text("×")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.ControlCenter.textTertiary)
                                .padding(.top, 14)

                            numericPillField(
                                label: model.tr("高度", "Height"),
                                placeholder: "1080",
                                text: $height
                            )
                        }
                    }
                }

                glassCard(title: model.tr("刷新率", "Refresh Rate")) {
                    VStack(alignment: .leading, spacing: 10) {
                        segmentedBar(
                            options: [
                                (60, "60"),
                                (90, "90"),
                                (120, "120"),
                                (144, "144"),
                                (0, MobileUiStrings.displayVdModeCustom(isChinese: !model.isEnglish)),
                            ],
                            selection: selectedRateTag
                        ) { tag in
                            if tag == 0 {
                                customHzMode = true
                            } else {
                                customHzMode = false
                                hz = String(tag)
                            }
                        }

                        if customHzMode || !Self.presetRates.contains(Int(hz) ?? 0) {
                            numericPillField(
                                label: model.tr("自定义刷新率 (Hz)", "Custom Refresh Rate (Hz)"),
                                placeholder: "60",
                                text: $hz
                            )
                        }

                        Text(model.tr(
                            "长边 1280–3840，短边 720–2160，支持横屏和竖屏。刷新率 60–240 Hz。",
                            "Long edge 1280–3840, short edge 720–2160 (landscape or portrait). Refresh rate 60–240 Hz."
                        ))
                        .font(.system(size: 10.5))
                        .foregroundStyle(custom?.isValid == true ? Theme.ControlCenter.textTertiary : Theme.ControlCenter.warn)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    // MARK: - Driver Card & Status Row

    private var driverInstallCard: some View {
        glassCard(title: model.tr("虚拟屏驱动", "Virtual Display Driver")) {
            VStack(alignment: .leading, spacing: 10) {
                switch model.vdriverStatus {
                case .installing:
                    HStack(spacing: 10) {
                        ProgressView().tint(.white)
                        Text(model.tr("正在对方电脑上安装…", "Installing on the remote computer…"))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.ControlCenter.textSecondary)
                    }
                case .failed:
                    Text(
                        model.vdriverError.isEmpty
                            ? model.tr("驱动安装失败", "Driver installation failed")
                            : model.vdriverError
                    )
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.ControlCenter.danger)

                    Button {
                        playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                        model.installVirtualDisplayDriver()
                    } label: {
                        Text(model.tr("重试安装", "Retry Install"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.ControlCenter.inkDark)
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .background(Theme.ControlCenter.activeFill, in: Capsule())
                    }
                    .buttonStyle(.plain)
                case .notInstalled:
                    Text(model.tr(
                        "需要在对方电脑上安装虚拟屏驱动。安装需要管理员权限。",
                        "The virtual display driver must be installed on the remote computer. Administrator privileges are required."
                    ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.ControlCenter.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                    Button {
                        playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                        model.installVirtualDisplayDriver()
                    } label: {
                        Text(model.tr("远程安装", "Install Remotely"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.ControlCenter.inkDark)
                            .frame(maxWidth: .infinity)
                            .frame(height: 36)
                            .background(Theme.ControlCenter.activeFill, in: Capsule())
                    }
                    .buttonStyle(.plain)
                case .installed:
                    EmptyView()
                }
            }
        }
    }

    private var createButton: some View {
        Button {
            playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
            create()
        } label: {
            Text(model.tr("创建虚拟屏", "Create Virtual Display"))
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Theme.ControlCenter.inkDark)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(Theme.ControlCenter.activeFill, in: Capsule())
                .shadow(color: Color.black.opacity(0.28), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .disabled(!canCreate)
        .opacity(canCreate ? 1 : 0.42)
    }

    private var driverStatusRow: some View {
        let statusText: String = {
            switch model.vdriverStatus {
            case .installed: return model.tr("已就绪", "Ready")
            case .installing: return model.tr("安装中", "Installing")
            case .failed: return model.tr("安装失败", "Failed")
            case .notInstalled: return model.tr("未安装", "Not Installed")
            }
        }()
        let statusColor: Color = {
            switch model.vdriverStatus {
            case .installed: return Theme.ControlCenter.liveGreen
            case .installing: return Theme.ControlCenter.warn
            case .failed: return Theme.ControlCenter.danger
            case .notInstalled: return Theme.ControlCenter.textTertiary
            }
        }()

        return HStack(spacing: 8) {
            Text(model.tr("虚拟屏驱动", "Virtual Display Driver"))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.ControlCenter.textTertiary)
            Spacer()
            HStack(spacing: 5) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 6, height: 6)
                Text(statusText)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(statusColor)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(statusColor.opacity(0.14), in: Capsule())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Reusable Dark Glass Pieces

    @ViewBuilder
    private var modalBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        let boost = GlassTranslucency.opaqueBoost(for: glassTranslucency)

        ZStack {
            ContinuousGlassBlur(blur: glassBlur).clipShape(shape)
            shape.fill(
                LinearGradient(
                    colors: [
                        Color(red: 24.0 / 255.0, green: 25.0 / 255.0, blue: 29.0 / 255.0).opacity(0.88 + boost * 0.12),
                        Color(red: 16.0 / 255.0, green: 18.0 / 255.0, blue: 24.0 / 255.0).opacity(0.92 + boost * 0.08),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            shape.fill(
                LinearGradient(
                    stops: [
                        .init(color: Color.white.opacity(0.10), location: 0.0),
                        .init(color: Color.white.opacity(0.02), location: 0.18),
                        .init(color: Color.clear, location: 0.42),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .allowsHitTesting(false)
            shape.fill(
                RadialGradient(
                    colors: [Color.white.opacity(0.08), Color.clear],
                    center: .topLeading,
                    startRadius: 8,
                    endRadius: 240
                )
            )
            .allowsHitTesting(false)
        }
    }

    private func glassCard<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.ControlCenter.textSecondary)
            content()
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Theme.ControlCenter.cardTop, Theme.ControlCenter.cardBottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Theme.ControlCenter.rimGradient, lineWidth: 0.7)
                .allowsHitTesting(false)
        }
    }

    private func segmentedBar<T: Hashable>(
        options: [(T, String)],
        selection: T,
        onSelect: @escaping (T) -> Void
    ) -> some View {
        HStack(spacing: 3) {
            ForEach(options, id: \.0) { value, label in
                let selected = selection == value
                Button {
                    guard !selected else { return }
                    playFeedbackHaptic(level: model.feedbackPrefs.uiHaptic, style: .light)
                    onSelect(value)
                } label: {
                    Text(label)
                        .font(.system(size: 11, weight: selected ? .semibold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .padding(.horizontal, 4)
                        .foregroundStyle(selected ? Theme.ControlCenter.inkDark : Theme.ControlCenter.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 28, maxHeight: 28)
                        .background(selected ? Theme.ControlCenter.activeFill : Color.clear, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Color.black.opacity(0.32), in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
                .allowsHitTesting(false)
        }
    }

    private func numericPillField(label: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.ControlCenter.textTertiary)
            TextField(placeholder, text: text)
                .keyboardType(.numberPad)
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.ControlCenter.textPrimary)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(Color.black.opacity(0.34), in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.6)
                        .allowsHitTesting(false)
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func infoBanner(icon: String, text: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(tint)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func create() {
        model.createVirtualDisplay(followController: automatic, custom: custom)
    }
}
