import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

/// Built-in EasyTier mesh room settings (compiled into the app; no plugin download/install UI).
struct EasyTierSettingsSection: View {
    @ObservedObject var model: AppModel
    @Binding var peers: [EasyTierRoom.Peer]
    @Binding var pendingScannedCode: String?
    let onScanQR: () -> Void
    let onEditNodes: () -> Void
    let onShareCode: (String) -> Void
    @State private var secureMode = false
    @State private var roomName = ""
    @State private var roomSecret = ""
    @State private var showSecret = false
    @State private var feedback: Feedback?
    @State private var loaded = false

    private var draftRoom: EasyTierRoom {
        EasyTierRoom(name: roomName, secret: roomSecret, peers: peers, secureMode: secureMode)
    }

    private var enabledBinding: Binding<Bool> {
        Binding(
            get: { model.easyTierEnabled },
            set: { next in
                if next {
                    feedback = model.saveEasyTierRoom(draftRoom, enable: true)
                } else {
                    model.disableEasyTier()
                    feedback = nil
                }
            }
        )
    }

    var body: some View {
        Section {
            Toggle(isOn: enabledBinding) {
                Label(model.tr("启用 EasyTier 组网", "Enable EasyTier Mesh"), systemImage: "point.3.connected.trianglepath.dotted")
            }

            LabeledContent {
                TextField(model.tr("房间名称", "Room name"), text: $roomName)
                    .multilineTextAlignment(.trailing)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            } label: {
                Label(model.tr("房间名称", "Room Name"), systemImage: "tag")
            }

            LabeledContent {
                HStack(spacing: Theme.Spacing.s) {
                    if showSecret {
                        TextField(model.tr("房间密码", "Password"), text: $roomSecret)
                            .multilineTextAlignment(.trailing)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    } else {
                        SecureField(model.tr("房间密码", "Password"), text: $roomSecret)
                            .multilineTextAlignment(.trailing)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                    Button {
                        showSecret.toggle()
                    } label: {
                        Image(systemName: showSecret ? "eye.slash" : "eye")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(showSecret ? model.tr("隐藏密码", "Hide password") : model.tr("显示密码", "Show password"))
                }
            } label: {
                Label(model.tr("房间密码", "Room Password"), systemImage: "key")
            }

            Toggle(isOn: $secureMode) {
                Label(model.tr("安全模式", "Secure mode"), systemImage: "lock.shield")
            }
            Toggle(isOn: Binding(get: { model.easyTierIPv6 }, set: model.setEasyTierIPv6)) {
                Label(model.tr("允许 IPv6 直连", "Allow direct IPv6"), systemImage: "network")
            }

            Button(action: onEditNodes) {
                LabeledContent {
                    Text(model.tr("\(peers.count) 个节点", "\(peers.count) nodes"))
                        .foregroundStyle(.secondary)
                } label: {
                    Label(model.tr("公共与自定义节点", "Public & Custom Nodes"), systemImage: "server.rack")
                }
            }
            .foregroundStyle(.primary)

            HStack(spacing: Theme.Spacing.s) {
                Button(action: onScanQR) {
                    Label(model.tr("扫码导入", "Scan QR"), systemImage: "qrcode.viewfinder")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                PasteButton(payloadType: String.self) { strings in
                    guard let first = strings.first else { return }
                    DispatchQueue.main.async {
                        importRoomCode(first)
                    }
                }
                .labelStyle(.titleAndIcon)
                .controlSize(.small)

                Spacer(minLength: 0)

                Button(model.tr("保存", "Save")) {
                    feedback = model.saveEasyTierRoom(draftRoom)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(roomName.isEmpty || roomSecret.isEmpty || peers.isEmpty)
            }

            Button {
                do {
                    let code = try model.bridge.rooms.encode(draftRoom)
                    feedback = nil
                    onShareCode(code)
                } catch let error as EasyTierRoomRPC.Failure where error.field == "code" {
                    feedback = Feedback(ok: false, message: model.tr(
                        "房间分享码超过 512 字符，无法生成二维码。仍可在本机保存完整房间。",
                        "The share code exceeds 512 characters. You can still save the full room on this device."
                    ))
                } catch {
                    feedback = Feedback(ok: false, message: model.tr("请检查房间名称、密码和节点", "Check the room name, password, and nodes."))
                }
            } label: {
                Label(model.tr("显示房间分享码", "Show room share code"), systemImage: "qrcode")
            }

            if model.easyTierRoomUnavailable {
                Text(model.tr("无法读取已保存的房间，请解锁设备后重试", "Cannot read the saved room. Unlock the device and try again."))
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            if let feedback {
                Label(feedback.message, systemImage: feedback.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(feedback.ok ? Color.green : Color.orange)
            }
        } header: {
            Text(model.tr("EasyTier 组网（内置）", "EasyTier Mesh (Built-in)"))
        } footer: {
            Text(model.tr(
                "已内置 EasyTier 核心，无需下载插件。填好与电脑端相同的房间名称和密码，或扫描电脑端 EasyTier 房间二维码（rcet1:…）即可组网直连。公共节点只用于发现设备，画面仍需直连或自建中转；关闭时不影响正常中转与直连。",
                "EasyTier is built in — no plugin download needed. Enter the same room name and password as your computer, or scan its rcet1:… room QR code to establish a direct mesh link. Public peers only discover devices, so video still needs a direct path or a self-hosted relay. Turning it off leaves normal routes unaffected."
            ))
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            syncFromModel()
        }
        .onChange(of: model.easyTierRoom) { _ in
            syncFromModel()
        }
        .onChange(of: pendingScannedCode) { code in
            guard let code else { return }
            pendingScannedCode = nil
            importRoomCode(code)
        }
    }

    private func syncFromModel() {
        roomName = model.easyTierRoom.name
        roomSecret = model.easyTierRoom.secret
        peers = model.easyTierRoom.peers
        secureMode = model.easyTierRoom.secureMode
    }

    private func importRoomCode(_ raw: String) {
        let result = model.applyEasyTierRoomCode(raw, enable: true)
        feedback = result
        if result.ok {
            syncFromModel()
        }
    }
}

/// Manages preset public EasyTier nodes and user-added custom nodes.
struct EasyTierNodesSheet: View {
    @ObservedObject var model: AppModel
    @Binding var peers: [EasyTierRoom.Peer]
    @Environment(\.dismiss) private var dismiss
    @State private var customURL = ""
    @State private var errorText: String?

    private var customPeers: [EasyTierRoom.Peer] {
        let publicURIs = Set(model.easyTierPublicPeers.map(\.uri))
        return peers.filter { $0.publicKey != nil || !publicURIs.contains($0.uri) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(model.tr("内置公共节点", "Built-in Public Nodes")) {
                    ForEach(model.easyTierPublicPeers) { preset in
                        Toggle(isOn: Binding(
                            get: { peers.contains(EasyTierRoom.Peer(uri: preset.uri)) },
                            set: { on in togglePreset(preset.uri, enabled: on) }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.isEnglish ? preset.labelEn : preset.labelZh)
                                Text(preset.uri)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section {
                    ForEach(customPeers, id: \.self) { peer in
                        HStack {
                            Text(peer.line)
                                .font(.system(.footnote, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button(role: .destructive) {
                                peers.removeAll { $0 == peer }
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }

                    HStack(spacing: Theme.Spacing.s) {
                        TextField("tcp://host:11010", text: $customURL)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .font(.system(.body, design: .monospaced))
                            .onSubmit(addCustomPeer)
                        Button(model.tr("添加", "Add"), action: addCustomPeer)
                            .buttonStyle(.bordered)
                            .disabled(customURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if let errorText {
                        Text(errorText)
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                } header: {
                    Text(model.tr("自定义节点", "Custom Nodes"))
                } footer: {
                    Text(model.tr("支持 tcp、udp、ws、wss、wg、quic；可在地址末尾加 #pubkey=<base64>。", "Use tcp, udp, ws, wss, wg, or quic. Append #pubkey=<base64> to pin a public key."))
                }
            }
            .navigationTitle(model.tr("EasyTier 节点", "EasyTier Nodes"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(model.tr("完成", "Done")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func togglePreset(_ url: String, enabled: Bool) {
        if enabled {
            addPeer(url)
        } else {
            peers.removeAll { $0 == EasyTierRoom.Peer(uri: url) }
            errorText = nil
        }
    }

    private func addCustomPeer() {
        addPeer(customURL.trimmingCharacters(in: .whitespacesAndNewlines))
        if errorText == nil { customURL = "" }
    }

    private func addPeer(_ line: String) {
        do {
            peers = try model.bridge.rooms.parsePeers(peers.map(\.line) + [line])
            errorText = nil
        } catch let error as EasyTierRoomRPC.Failure where error.field == "secure_mode" {
            errorText = model.tr("固定节点公钥前请先开启安全模式", "Enable Secure mode before pinning peer public keys.")
        } catch let error as EasyTierRoomRPC.Failure where error.field == "peers.public_key" {
            errorText = model.tr("公钥无效，或该节点已有不同的公钥", "Invalid public key or conflicting key for this node.")
        } catch {
            errorText = model.tr("节点地址格式无效", "Invalid node URL.")
        }
    }
}

struct EasyTierRoomShareSheet: View {
    let model: AppModel
    let code: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: Theme.Spacing.l) {
                if let image = qrImage {
                    Image(decorative: image, scale: 1)
                        .interpolation(.none).resizable().scaledToFit()
                        .padding(24).background(.white)
                        .frame(maxWidth: 320, maxHeight: 320)
                }
                Text(model.tr("分享码包含房间密码，仅分享给受信任的人。", "This code includes the room password. Share it only with people you trust."))
                    .font(.footnote).foregroundStyle(.secondary)
                ShareLink(item: code) {
                    Label(model.tr("分享房间码", "Share room code"), systemImage: "square.and.arrow.up")
                }
            }
            .padding()
            .navigationTitle(model.tr("房间二维码", "Room QR code"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(model.tr("完成", "Done")) { dismiss() }
                }
            }
        }
    }

    private var qrImage: CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(code.utf8)
        guard let output = filter.outputImage else { return nil }
        return CIContext().createCGImage(output, from: output.extent)
    }
}
