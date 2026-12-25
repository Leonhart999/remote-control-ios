import PhotosUI
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

struct TransferJob: Decodable, Identifiable, Equatable {
    let jobId, peerId, direction, phase, title, progressLine: String
    let filesDone, filesTotal: UInt32
    let bytesDone, bytesTotal, updatedAtMs: UInt64
    let speedBps: Double
    let etaSecs: UInt64?
    let primarySavedPath, savedDir, errorMessage: String?
    let canRetry, canCancel: Bool

    var id: String { jobId }
    var isReceive: Bool { direction == "Receive" }
    var isActive: Bool { phase == "Preparing" || phase == "Transferring" || phase == "Reconnecting" }
    var savedURL: URL? { primarySavedPath.map { URL(fileURLWithPath: $0) } }
    var progressFraction: Double {
        bytesTotal > 0 ? min(1, max(0, Double(bytesDone) / Double(bytesTotal))) : (phase == "Completed" ? 1 : 0)
    }

    enum CodingKeys: String, CodingKey {
        case jobId = "job_id", peerId = "peer_id", direction, phase, title
        case filesDone = "files_done", filesTotal = "files_total"
        case bytesDone = "bytes_done", bytesTotal = "bytes_total"
        case speedBps = "speed_bps", etaSecs = "eta_secs"
        case primarySavedPath = "primary_saved_path", savedDir = "saved_dir"
        case errorMessage = "error_message", canRetry = "can_retry", canCancel = "can_cancel"
        case updatedAtMs = "updated_at_ms", progressLine = "progress_line"
    }
}

struct ReceivedText: Identifiable, Equatable {
    let id, peer, text: String
    let updatedAtMs: UInt64

    var link: URL? {
        guard !text.contains("\\"), text.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil else { return nil }
        let encoded = text.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "\u{0021}"..."\u{007E}")) ?? text
        guard let parts = URLComponents(string: encoded), let scheme = parts.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"), let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, (1...65535).contains(parts.port ?? 1) else { return nil }
        return parts.url
    }
}

final class FileTransfers: ObservableObject {
    static let shared = FileTransfers()

    private struct PendingText: Decodable {
        let type, peer, text: String
        let updatedAtMs: UInt64
        enum CodingKeys: String, CodingKey { case type, peer, text, updatedAtMs = "updated_at_ms" }
    }

    @Published private(set) var jobs: [TransferJob] = []
    @Published private(set) var texts: [ReceivedText] = []
    @Published private(set) var dismissedJobIds: Set<String> = []

    var visibleJobs: [TransferJob] { jobs.filter { !dismissedJobIds.contains($0.jobId) } }
    var activeCount: Int { visibleJobs.filter(\.isActive).count }
    var hasActivity: Bool { !visibleJobs.isEmpty || !texts.isEmpty }

    private var uploads: [String: [PickedFile]] = [:]
    private var savedReceives: Set<String> = []
    private var albumImport: Task<Void, Never>?
    private let bridge = RcBridge.shared

    private func post(_ action: (String) -> Bool, _ fields: [String: Any], failure: String, model: AppModel) -> Bool {
        do {
            let data = try JSONSerialization.data(withJSONObject: fields)
            if action(String(decoding: data, as: UTF8.self)) { return true }
            model.showToast(failure)
        } catch { model.showToast(error.localizedDescription) }
        return false
    }

    func receivePending(_ json: String, model: AppModel) {
        guard let p = try? JSONDecoder().decode(PendingText.self, from: Data(json.utf8)),
              p.type == "text", !p.text.isEmpty else { return }
        let item = ReceivedText(id: "\(p.peer)-\(p.updatedAtMs)-\(UUID().uuidString.prefix(6))",
                                peer: p.peer, text: p.text, updatedAtMs: p.updatedAtMs)
        texts.insert(item, at: 0)
        if texts.count > 20 { texts.removeLast(texts.count - 20) }
        let name = model.devices.first { $0.id == p.peer }?.displayName ?? String(p.peer.prefix(8))
        model.showToast(model.tr("\(name) 发来文字", "Text from \(name)"))
    }

    func dismissText(_ item: ReceivedText) { texts.removeAll { $0.id == item.id } }

    func dismissJob(_ jobId: String) {
        dismissedJobIds.insert(jobId)
    }

    func update(_ json: String, model: AppModel) {
        guard let decoded = try? JSONDecoder().decode([TransferJob].self, from: Data(json.utf8)) else { return }
        jobs = decoded
        let byId = Dictionary(uniqueKeysWithValues: decoded.map { ($0.jobId, $0) })
        // Keep local dismiss state clean: drop stale IDs or jobs that became active again (e.g. retried).
        dismissedJobIds = dismissedJobIds.filter { id in
            guard let job = byId[id] else { return false }
            return !job.isActive
        }
        for jobId in Array(uploads.keys) {
            let keepForRetry = byId[jobId].map { $0.isActive || $0.canRetry } ?? false
            if !keepForRetry, let files = uploads.removeValue(forKey: jobId), !files.isEmpty {
                Task.detached { files.forEach { $0.discard() } }
            }
        }
        for job in decoded where job.isReceive && job.phase == "Completed" && !savedReceives.contains(job.jobId) {
            savedReceives.insert(job.jobId)
            guard let url = job.savedURL else { continue }
            let previous = albumImport
            albumImport = Task { @MainActor in
                await previous?.value
                do { try await LocalMediaSaver.save([url]) }
                catch {
                    model.showToast(model.tr("相册写入失败，已保存至文件 · RemoteControl",
                                             "Photos unavailable. Saved in Files · RemoteControl."))
                }
            }
        }
    }

    func sendText(_ text: String, to peer: String, model: AppModel) -> Bool {
        guard model.devices.contains(where: { $0.id == peer && $0.isOnline }) else {
            model.showToast(model.tr("目标电脑未在线，请开机后再发", "Computer offline. Turn it on before sending."))
            return false
        }
        let failure = model.tr("未能发送文字", "Couldn't send text.")
        guard post(bridge.sendText, ["peer": peer, "text": text], failure: failure, model: model) else { return false }
        model.showToast(model.tr("已发送文字", "Text sent"))
        return true
    }

    func send(to peer: String, urls: [URL] = [], photos: [PhotosPickerItem] = [], model: AppModel) {
        Task { @MainActor in
            var copies: [PickedFile] = []
            do {
                for url in urls { copies.append(try await Task.detached { try PickedFile(copying: url) }.value) }
                for item in photos {
                    guard let copy = try await item.loadTransferable(type: PickedFile.self) else { throw CocoaError(.fileReadUnknown) }
                    copies.append(copy)
                }
                guard !copies.isEmpty else { return }
                let jobId = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
                let failure = model.devices.first(where: { $0.id == peer })?.isOnline == false
                    ? model.tr("目标电脑未在线，请开机后再发", "Computer offline. Turn it on before sending.")
                    : model.tr("未能开始发送文件，请重试", "Couldn't start sending files. Try again.")
                if post(bridge.sendFiles, ["peer": peer, "job_id": jobId, "sources": copies.map { $0.url.path }],
                        failure: failure, model: model) {
                    uploads[jobId] = copies
                    model.showToast(model.tr("正在发送…", "Sending…"))
                    return
                }
            } catch { model.showToast(error.localizedDescription) }
            Task.detached { [copies] in copies.forEach { $0.discard() } }
        }
    }

    func cancel(_ jobId: String, model: AppModel) {
        _ = post(bridge.cancelFileTransfer, ["job_id": jobId],
                 failure: model.tr("无法取消传输", "Couldn't cancel transfer."), model: model)
    }

    func retry(_ jobId: String, model: AppModel) {
        _ = post(bridge.retryFileTransfer, ["job_id": jobId],
                 failure: model.tr("无法重试传输", "Couldn't retry transfer."), model: model)
    }
}

struct FileTransfersBanner: View {
    let model: AppModel
    let onOpen: () -> Void
    @ObservedObject private var files = FileTransfers.shared

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: Theme.Spacing.m) {
                Image(systemName: files.activeCount > 0 ? "arrow.up.arrow.down.circle.fill" : "tray.full")
                    .font(.title3).foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                    if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(Theme.Spacing.m)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).fill(Theme.Colors.surface))
        }
        .buttonStyle(.plain)
    }

    private var title: String {
        if files.activeCount > 0 { return model.tr("正在传输 \(files.activeCount) 项", "\(files.activeCount) transfer(s) in progress") }
        if !files.texts.isEmpty { return model.tr("收到 \(files.texts.count) 条文字", "\(files.texts.count) received text(s)") }
        return model.tr("文件传输（\(files.visibleJobs.count)）", "File Transfers (\(files.visibleJobs.count))")
    }

    private var subtitle: String? {
        if let active = files.visibleJobs.first(where: \.isActive) {
            return active.progressLine.isEmpty ? active.title : "\(active.title) · \(active.progressLine)"
        }
        return files.texts.first?.text ?? files.visibleJobs.first?.title
    }
}

struct FileTransfersSheet: View {
    let model: AppModel
    var peerId: String? = nil
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            FileTransfersList(model: model, peerId: peerId)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(model.tr("完成", "Done")) { dismiss() }
                    }
                }
        }
    }
}

struct FileTransfersList: View {
    let model: AppModel
    var peerId: String? = nil
    @ObservedObject private var files = FileTransfers.shared
    @State private var preview: URL?
    @State private var importing = false
    @State private var pickingPhotos = false
    @State private var photos: [PhotosPickerItem] = []

    var body: some View {
        List {
            if peerId != nil {
                Section(model.tr("发送到当前电脑", "Send to Computer")) {
                    Button { importing = true } label: { Label(model.tr("发文件", "Send Files"), systemImage: "doc") }
                    Button { pickingPhotos = true } label: { Label(model.tr("发照片或视频", "Send Photos or Videos"), systemImage: "photo") }
                }
            }
            if !files.texts.isEmpty {
                Section(model.tr("收到的文字", "Received Text")) { ForEach(files.texts) { textRow($0) } }
            }
            Section(model.tr("传输记录", "Transfers")) {
                if files.visibleJobs.isEmpty {
                    Text(model.tr("暂无传输记录", "No transfers yet")).foregroundStyle(.secondary)
                } else {
                    ForEach(files.visibleJobs) { jobRow($0) }
                }
            }
        }
        .navigationTitle(model.tr("文件传输", "File Transfers"))
        .navigationBarTitleDisplayMode(.inline)
        .quickLookPreview($preview)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data, .folder], allowsMultipleSelection: true) { result in
            guard let peerId else { return }
            do { files.send(to: peerId, urls: try result.get(), model: model) }
            catch { model.showToast(error.localizedDescription) }
        }
        .photosPicker(isPresented: $pickingPhotos, selection: $photos, matching: .any(of: [.images, .videos]))
        .onChange(of: photos) { items in
            guard let peerId, !items.isEmpty else { return }
            photos = []
            files.send(to: peerId, photos: items, model: model)
        }
    }

    private func peerName(_ id: String) -> String {
        model.devices.first { $0.id == id }?.displayName ?? String(id.prefix(8))
    }

    @ViewBuilder
    private func textRow(_ item: ReceivedText) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(model.tr("\(peerName(item.peer)) 发来文字", "Text from \(peerName(item.peer))"))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button { files.dismissText(item) } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless).accessibilityLabel(model.tr("关闭", "Dismiss"))
            }
            Text(verbatim: item.text).font(.subheadline).lineLimit(4)
            HStack(spacing: 12) {
                if let link = item.link {
                    Button(model.tr("打开链接", "Open Link")) {
                        UIApplication.shared.open(link) { ok in
                            if !ok { model.showToast(model.tr("无法打开链接", "Couldn't open link")) }
                        }
                    }
                    .buttonStyle(.borderedProminent).controlSize(.small)
                }
                Button(model.tr("复制", "Copy")) {
                    UIPasteboard.general.string = item.text
                    model.showToast(model.tr("已复制", "Copied"))
                }
                .buttonStyle(.bordered).controlSize(.small)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func jobRow(_ job: TransferJob) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: job.isReceive ? "arrow.down.circle" : "arrow.up.circle").foregroundStyle(phaseColor(job.phase))
                Text(job.title.isEmpty ? model.tr("文件传输", "File Transfer") : job.title)
                    .font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer()
                Text(phaseLabel(job.phase)).font(.caption.weight(.medium)).foregroundStyle(phaseColor(job.phase))
                if !job.isActive && !job.canCancel {
                    Button { files.dismissJob(job.jobId) } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                            .background(Color.secondary.opacity(0.14), in: Circle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(model.tr("清除此条记录", "Dismiss transfer"))
                }
            }
            if job.isActive || job.phase == "Completed" {
                if job.isActive && job.bytesTotal == 0 {
                    ProgressView().progressViewStyle(.linear).tint(phaseColor(job.phase))
                } else {
                    ProgressView(value: job.progressFraction).tint(phaseColor(job.phase))
                }
            }
            let detail = (job.phase == "Failed" ? job.errorMessage : nil)
                ?? (job.progressLine.isEmpty ? phaseLabel(job.phase) : job.progressLine)
            Text("\(peerName(job.peerId)) · \(detail)")
                .font(.caption).foregroundStyle(job.phase == "Failed" ? .red : .secondary).lineLimit(2)
            HStack(spacing: 10) {
                if job.canRetry {
                    Button(model.tr("重试", "Retry")) { files.retry(job.jobId, model: model) }
                        .buttonStyle(.borderedProminent).controlSize(.small)
                }
                if job.canCancel {
                    Button(model.tr("取消", "Cancel"), role: .destructive) { files.cancel(job.jobId, model: model) }
                        .buttonStyle(.bordered).controlSize(.small)
                }
                if job.isReceive, job.phase == "Completed", let url = job.savedURL {
                    Button(model.tr("打开", "Open")) { preview = url }.buttonStyle(.bordered).controlSize(.small)
                    ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }
                        .buttonStyle(.bordered).controlSize(.small)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func phaseLabel(_ phase: String) -> String {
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

    private func phaseColor(_ phase: String) -> Color {
        switch phase {
        case "Reconnecting": return .orange
        case "Completed": return .green
        case "Failed": return .red
        default: return .accentColor
        }
    }
}
