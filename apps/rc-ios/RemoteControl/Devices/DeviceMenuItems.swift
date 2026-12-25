import SwiftUI

/// The device actions, shared by the card's ellipsis menu and its context menu.
struct DeviceMenuItems: View {
    let model: AppModel
    let device: DeviceItem
    var onRename: (() -> Void)? = nil

    private var isRetryableOrOffline: Bool {
        device.status == "refused" || device.status == "unreachable" || device.status == "offline"
    }

    var body: some View {
        Text(device.remembered
             ? model.tr("已互相记住 · 电脑后台运行服务时也能连", "Remembered · Can connect while the computer's background service is running")
             : model.tr("未记住 · 需要双方同意后才能长期保存", "Not remembered · Both sides must agree to save"))
        if let onRename {
            Button(action: onRename) {
                Label(MobileUiStrings.devicesActionRename(isChinese: !model.isEnglish), systemImage: "pencil")
            }
        }
        if !device.remembered && device.isOnline && device.ask == "none" {
            Button(action: remember) {
                Label(MobileUiStrings.devicesActionRequestRemember(isChinese: !model.isEnglish), systemImage: "star")
            }
        }
        if device.ask == "out" {
            Button(action: cancelRemember) {
                Label(MobileUiStrings.devicesActionCancelRemember(isChinese: !model.isEnglish), systemImage: "xmark")
            }
        }
        if isRetryableOrOffline {
            Button(action: retry) {
                Label(MobileUiStrings.devicesActionRecheck(isChinese: !model.isEnglish), systemImage: "arrow.clockwise")
            }
        }
        if device.remembered || isRetryableOrOffline {
            Button(role: .destructive, action: forget) {
                Label(device.remembered ? MobileUiStrings.devicesActionForget(isChinese: !model.isEnglish) : MobileUiStrings.devicesActionRemove(isChinese: !model.isEnglish), systemImage: "trash")
            }
        }
    }

    private func remember() { model.remember(device) }
    private func cancelRemember() { model.cancelRemember(device) }
    private func retry() { model.retry(device) }
    private func forget() { model.forget(device) }
}
