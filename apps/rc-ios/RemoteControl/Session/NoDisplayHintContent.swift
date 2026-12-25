import SwiftUI

/// A headless host is connected; give the user a way to install its driver (Windows) or create a virtual display.
struct NoDisplayHintContent: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 8) {
            if model.hostMac && model.vdriverStatus != .installed {
                Text(model.tr("对方的 Mac 没有可用显示器", "No display available on the Mac"))
                if model.vdriverStatus == .failed && !model.vdriverError.isEmpty {
                    Text(model.vdriverError)
                        .foregroundStyle(.white.opacity(0.7))
                } else {
                    Text(MobileUiStrings.displayVdNoDisplayMacHint(isChinese: !model.isEnglish))
                        .foregroundStyle(.white.opacity(0.7))
                }
            } else {
                switch model.vdriverStatus {
                case .notInstalled:
                    Text(MobileUiStrings.displayVdNoDriverTitle(isChinese: !model.isEnglish))
                    driverButton(MobileUiStrings.displayVdInstallDriverBtn(isChinese: !model.isEnglish))
                case .installing:
                    ProgressView().tint(.white)
                    Text(MobileUiStrings.displayVdInstallingDriver(isChinese: !model.isEnglish))
                case .failed:
                    Text(model.vdriverError.isEmpty ? MobileUiStrings.displayVdDriverFailed(isChinese: !model.isEnglish) : model.tr("安装失败：", "Installation failed: ") + model.vdriverError)
                    driverButton(model.tr("重试安装", "Retry Installation"))
                case .installed:
                    Text(MobileUiStrings.displayVdNoDisplayTitle(isChinese: !model.isEnglish))
                    Button(MobileUiStrings.displayCreateVirtualDisplay(isChinese: !model.isEnglish), action: model.openCreateVirtualDisplay)
                        .glassButtonStyle(prominent: true)
                        .disabled(!model.canOpenVirtualDisplay)
                }
            }
            if let error = model.vdisplayError {
                Text(error).foregroundStyle(.orange)
            }
        }
        .font(.footnote)
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .environment(\.colorScheme, .dark)
    }

    private func driverButton(_ title: String) -> some View {
        Button(title, action: model.installVirtualDisplayDriver)
            .glassButtonStyle(prominent: true)
            .disabled(!model.canOpenVirtualDisplay)
    }
}
