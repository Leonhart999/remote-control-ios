import AVFoundation
import CoreImage
import PhotosUI
import SwiftUI
import UIKit

struct PairingScannerSheet: View {
    private enum CameraState { case starting, scanning, interrupted, failed }

    var uiHapticLevel: HapticLevel = .medium
    let onCode: (String) -> Void
    let openSettings: () -> Void
    @AppStorage(AppLanguage.defaultsKey) private var language = AppLanguage.system
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var permission = AVCaptureDevice.authorizationStatus(for: .video)
    @State private var cameraState: CameraState = .starting
    @State private var unrelated = false
    @State private var photoError: String?
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var torchAvailable = false
    @State private var torchActive = false
    @State private var torchCommand = 0
    @State private var closing = false

    var body: some View {
        NavigationStack {
            VStack(spacing: Theme.Spacing.l) {
                if permission == .authorized && cameraState != .failed && phase == .active && !closing {
                    scanner
                } else if permission == .denied {
                    Spacer(minLength: 0)
                    Text(language.choose("未获准使用相机。你可以在设置中允许访问，从相册选图，或返回粘贴连接码。", "Camera access is off. Allow it in Settings, choose a photo, or go back to paste a code."))
                    Button(language.choose("前往设置", "Open Settings"), action: openSettings)
                        .buttonStyle(.bordered)
                    fallbackActions
                    Spacer(minLength: 0)
                } else if permission == .restricted || cameraState == .failed {
                    Spacer(minLength: 0)
                    Text(language.choose("相机不可用。你可以从相册选择二维码图片，或返回粘贴连接码。", "The camera is unavailable. Choose a QR code from Photos or go back to paste a code."))
                    if cameraState == .failed {
                        Button(language.choose("重试相机", "Retry Camera"), action: resetCaptureState)
                            .buttonStyle(.bordered)
                    }
                    fallbackActions
                    Spacer(minLength: 0)
                } else if !closing {
                    Spacer(minLength: 0)
                    ProgressView(language.choose("正在打开相机", "Opening camera"))
                    fallbackActions
                    Spacer(minLength: 0)
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, Theme.Spacing.l)
            .navigationTitle(MobileUiStrings.scannerScannerTitle(isChinese: !language.resolvedIsEnglish()))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(MobileUiStrings.commonBack(isChinese: !language.resolvedIsEnglish()), action: close)
                }
                ToolbarItem(placement: .primaryAction) {
                    PhotosPicker(selection: $selectedPhoto, matching: .images) {
                        Label(MobileUiStrings.scannerScannerPhotoPicker(isChinese: !language.resolvedIsEnglish()), systemImage: "photo.on.rectangle")
                    }
                }
            }
            .onChange(of: phase) { next in
                if next != .active && cameraState != .failed { resetCaptureState() }
            }
            .onChange(of: selectedPhoto) { item in
                guard let item else { return }
                scanPhotoItem(item)
            }
            .task(id: phase) {
                guard phase == .active else { return }
                var status = AVCaptureDevice.authorizationStatus(for: .video)
                if status == .notDetermined {
                    _ = await AVCaptureDevice.requestAccess(for: .video)
                    status = AVCaptureDevice.authorizationStatus(for: .video)
                }
                guard !Task.isCancelled else { return }
                permission = status
            }
        }
        .presentationDetents([.large])
    }

    private var scanner: some View {
        VStack(spacing: Theme.Spacing.m) {
            PairingCamera(torchCommand: torchCommand, onEvent: receive)
                .accessibilityHidden(true)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottomTrailing) {
                    if torchAvailable && cameraState == .scanning {
                        Button { torchCommand &+= 1 } label: {
                            Label(torchActive ? language.choose("关闭手电筒", "Turn flashlight off") : language.choose("打开手电筒", "Turn flashlight on"),
                                  systemImage: torchActive ? "flashlight.on.fill" : "flashlight.off.fill")
                                .labelStyle(.iconOnly)
                                .frame(width: Theme.Size.hit, height: Theme.Size.hit)
                                .foregroundStyle(.white)
                                .background(.black.opacity(0.65), in: Circle())
                        }
                        .padding(Theme.Spacing.m)
                    }
                }
                .overlay {
                    if cameraState == .starting {
                        ProgressView().tint(.white).allowsHitTesting(false)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.inner))
            Text(scannerHint)
                .font(.subheadline)
                .foregroundStyle((unrelated || photoError != nil) ? .orange : .secondary)
            fallbackActions
                .padding(.bottom, Theme.Spacing.m)
        }
    }

    private var fallbackActions: some View {
        HStack(spacing: Theme.Spacing.m) {
            PhotosPicker(selection: $selectedPhoto, matching: .images) {
                Label(MobileUiStrings.scannerScannerPhotoPicker(isChinese: !language.resolvedIsEnglish()), systemImage: "photo.on.rectangle")
            }
            .buttonStyle(.bordered)

            Button(action: close) {
                Label(MobileUiStrings.scannerScannerSwitchPaste(isChinese: !language.resolvedIsEnglish()), systemImage: "doc.on.clipboard")
            }
            .buttonStyle(.bordered)
        }
    }

    private var scannerHint: String {
        if let photoError { return photoError }
        if cameraState == .interrupted { return language.choose("相机暂时不可用，恢复后会继续扫描。", "Scanning will resume when the camera is available.") }
        if unrelated { return language.choose("这不是连接码、中转码或 EasyTier 房间码，请扫描电脑上的二维码。", "This is not a connection, relay, or EasyTier room code. Scan the QR code on the computer.") }
        return language.choose("将电脑上的配对二维码放入框内，或从相册选择截图。", "Point the camera at the pairing QR code on the computer, or choose a screenshot from Photos.")
    }

    private func scanPhotoItem(_ item: PhotosPickerItem) {
        photoError = nil
        Task {
            defer { selectedPhoto = nil }
            guard let data = try? await item.loadTransferable(type: Data.self) else {
                photoError = language.choose("无法读取所选图片，请重试或直接粘贴连接码。", "Could not read the photo. Try again or paste the code.")
                return
            }
            let result = await Task.detached(priority: .userInitiated) {
                Self.detectQRCode(in: data)
            }.value
            guard !closing else { return }
            switch result {
            case .code(let code):
                closing = true
                playFeedbackHaptic(level: uiHapticLevel, style: .notificationSuccess)
                onCode(code)
            case .unrelated:
                unrelated = true
                photoError = language.choose("图片中的二维码不是连接码、中转码或 EasyTier 房间码。", "The QR code in this photo is not a connection, relay, or EasyTier room code.")
            case nil:
                photoError = language.choose("未在图片中识别到二维码，请换一张清晰截图或直接粘贴连接码。", "No QR code was found. Choose a clearer screenshot or paste the code.")
            }
        }
    }

    nonisolated private static func detectQRCode(in data: Data) -> PairingScanGate.Result? {
        guard let ciImage = CIImage(data: data) else { return nil }
        let detector = CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        )
        let features = detector?.features(in: ciImage) ?? []
        var sawUnrelated = false
        for feature in features {
            guard let qr = feature as? CIQRCodeFeature,
                  let raw = qr.messageString else { continue }
            if let code = RcBridge.shared.pairingQR.candidate(raw) {
                return .code(code)
            }
            if !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                sawUnrelated = true
            }
        }
        return sawUnrelated ? .unrelated : nil
    }

    private func receive(_ event: PairingCaptureService.Event) {
        guard !closing, phase == .active else { return }
        switch event {
        case .ready:
            cameraState = .scanning
        case .interrupted:
            cameraState = .interrupted
        case .torch(let available, let active):
            torchAvailable = available
            torchActive = active
        case .scan(.unrelated):
            photoError = nil
            unrelated = true
        case .scan(.code(let code)):
            closing = true
            playFeedbackHaptic(level: uiHapticLevel, style: .notificationSuccess)
            onCode(code)
        case .failed:
            cameraState = .failed
        }
    }

    private func resetCaptureState() {
        cameraState = .starting
        unrelated = false
        photoError = nil
        torchAvailable = false
        torchActive = false
    }

    private func close() {
        closing = true
        dismiss()
    }
}
