import PhotosUI
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

final class FileTransfers: ObservableObject {
    static let shared = FileTransfers()

    private struct PendingText: Decodable {
        let type, peer, text: String
        let updatedAtMs: UInt64
        enum CodingKeys: String, CodingKey { case type, peer, text, updatedAtMs = "updated_at_ms" }
    }

    private var jobs: [String: TransferJob] = [:]
    private(set) var texts: [ReceivedText] = []
    @Published private(set) var entries: [TransferEntry] = []
    var visibleJobs: [TransferJob] { entries.compactMap { if case .job(let j) = $0 { return j }; return nil } }
    var activeCount: Int { visibleJobs.filter(\.isActive).count }
    var finishedDismissibleCount: Int { visibleJobs.filter { !$0.isActive && !$0.canCancel }.count + texts.count }
    var hasActivity: Bool { !entries.isEmpty }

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
        syncTexts()
        let name = model.devices.first { $0.id == p.peer }?.displayName ?? String(p.peer.prefix(8))
        model.showToast(model.tr("\(name) 发来文字", "Text from \(name)"))
    }

    private func syncTexts() {
        _ = bridge.dispatchResponse(["op": "ui_file_texts", "texts": texts.map { ["id": $0.id, "updated_at_ms": $0.updatedAtMs] as [String: Any] }])
    }

    func dismissText(_ item: ReceivedText) { texts.removeAll { $0.id == item.id }; syncTexts() }

    func dismissJob(_ jobId: String) { _ = bridge.dispatchResponse(["op": "ui_hide_job", "id": jobId]) }

    func clearFinished() {
        for job in visibleJobs where !job.isActive && !job.canCancel { dismissJob(job.jobId) }
        texts.removeAll()
        syncTexts()
    }

    func refreshRows() {
        // A queued callback can predate a local hide. Use the current index, not the patch's rows.
        guard let rows = bridge.dispatchResponse(["op": "ui_snapshot"])?["rows"] as? [[String]] else { return }
        entries = TransferEntry.ordered(rows, jobs: jobs, texts: texts)
    }

    func update(_ json: String, model: AppModel) {
        guard let decoded = try? JSONDecoder().decode([TransferJob].self, from: Data(json.utf8)) else { return }
        jobs = Dictionary(uniqueKeysWithValues: decoded.map { ($0.jobId, $0) })
        refreshRows()
        let candidates = uploads.keys.filter { jobs[$0].map { !$0.isActive && !$0.canRetry } ?? true }
        // An old snapshot can omit a new upload; only the queue knows which sources are still needed.
        if !candidates.isEmpty,
           let ids = bridge.dispatchResponse(["op": "retained_file_uploads"])?["ids"] as? [String] {
            let retained = Set(ids)
            for id in candidates where !retained.contains(id) {
                if let files = uploads.removeValue(forKey: id) {
                    Task.detached { files.forEach { $0.discard() } }
                }
            }
        }
        for job in decoded {
            guard let urls = job.takeSavedFiles(consumed: &savedReceives), !urls.isEmpty else { continue }
            let previous = albumImport
            albumImport = Task { @MainActor in
                await previous?.value
                do { try await LocalMediaSaver.save(urls) }
                catch {
                    model.showToast(model.tr("相册写入失败，已保存至文件 · RemoteControl",
                                             "Photos unavailable. Saved in Files · RemoteControl."))
                }
            }
        }
    }

    func openReceiveFolder(model: AppModel) {
        let dir = URL.documentsDirectory.appendingPathComponent("RemoteControl", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let raw = dir.absoluteString
        let urlString = raw.hasPrefix("file://")
            ? "shareddocuments://" + raw.dropFirst("file://".count)
            : "shareddocuments://" + dir.path
        guard let url = URL(string: urlString) else {
            model.showToast(model.tr("无法打开接收目录", "Couldn't open folder"))
            return
        }
        UIApplication.shared.open(url) { ok in
            if !ok {
                model.showToast(model.tr("无法打开接收目录", "Couldn't open folder"))
            }
        }
    }

    func sendText(_ text: String, to peer: String, model: AppModel) -> Bool {
        guard model.devices.contains(where: { $0.id == peer && $0.isOnline }) else {
            model.showToast(model.tr("目标电脑未在线，请开机后再发", "Computer offline. Turn it on before sending."))
            return false
        }
        let failure = model.tr("未能发送文字", "Couldn't send text.")
        return post(bridge.sendText, ["peer": peer, "text": text], failure: failure, model: model)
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

private func transferPhaseLabel(_ phase: String, model: AppModel) -> String {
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

struct FileTransfersBanner: View {
    let model: AppModel
    let onOpen: () -> Void
    @ObservedObject private var files = FileTransfers.shared
    @Environment(\.colorScheme) private var colorScheme

    private static let maxVisibleRows = 3

    private var stripFill: Color {
        colorScheme == .dark ? Color.white.opacity(0.06) : Color.primary.opacity(0.04)
    }

    private var stripBorder: Color {
        colorScheme == .dark ? Color.white.opacity(0.10) : Color.primary.opacity(0.10)
    }

    private var rowDivider: Color {
        colorScheme == .dark ? Color.white.opacity(0.06) : Color.primary.opacity(0.06)
    }

    var body: some View {
        let all = files.entries
        if !all.isEmpty {
            let shown = Array(all.prefix(Self.maxVisibleRows))
            let hasOverflow = all.count > Self.maxVisibleRows
            let showClear = files.finishedDismissibleCount >= 2

            VStack(spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { idx, entry in
                    if idx > 0 {
                        Rectangle()
                            .fill(rowDivider)
                            .frame(height: 0.5)
                            .padding(.horizontal, 10)
                    }
                    switch entry {
                    case .job(let job):
                        jobStripRow(job)
                    case .text(let item):
                        textStripRow(item)
                    }
                }
                if hasOverflow || showClear {
                    Rectangle()
                        .fill(rowDivider)
                        .frame(height: 0.5)
                        .padding(.horizontal, 10)
                    HStack(spacing: 8) {
                        if hasOverflow {
                            Button(action: onOpen) {
                                Text(model.tr("查看全部（\(all.count)）", "View all (\(all.count))"))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer(minLength: 0)
                        if showClear {
                            Button {
                                withAnimation(Theme.Motion.quick) { files.clearFinished() }
                            } label: {
                                Text(model.tr("清空", "Clear"))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(model.tr("清空已完成记录", "Clear finished transfers"))
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(stripFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(stripBorder, lineWidth: 0.5)
            )
        }
    }

    private func jobStripRow(_ job: TransferJob) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                Button(action: onOpen) {
                    HStack(spacing: 6) {
                        Image(systemName: job.phase == "Failed" ? "exclamationmark.circle" : (job.isReceive ? "arrow.down" : "arrow.up"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(statusColor(job.phase))
                        Text(job.title.isEmpty ? model.tr("文件传输", "File Transfer") : job.title)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.primary.opacity(0.82))
                            .lineLimit(1)
                        Text(statusText(job))
                            .font(.system(size: 12))
                            .monospacedDigit()
                            .foregroundStyle(statusColor(job.phase))
                            .lineLimit(1)
                            .layoutPriority(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if !job.isActive && !job.canCancel {
                    Button {
                        withAnimation(Theme.Motion.quick) { files.dismissJob(job.jobId) }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(model.tr("清除此条记录", "Dismiss transfer"))
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.tertiary)
                }
            }

            if job.isActive {
                GeometryReader { geo in
                    let fraction = job.bytesTotal > 0 ? job.progressFraction : 0.25
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(colorScheme == .dark ? Color.white.opacity(0.10) : Color.primary.opacity(0.10))
                        Capsule()
                            .fill(colorScheme == .dark ? Color.white.opacity(0.55) : Color.primary.opacity(0.45))
                            .frame(width: max(4, geo.size.width * fraction))
                    }
                }
                .frame(height: 2)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
    }

    private func textStripRow(_ item: ReceivedText) -> some View {
        HStack(spacing: 7) {
            Button(action: onOpen) {
                HStack(spacing: 6) {
                    Image(systemName: "text.alignleft")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(verbatim: item.text)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.primary.opacity(0.82))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(Theme.Motion.quick) { files.dismissText(item) }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.tr("关闭", "Dismiss"))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
    }

    private func statusText(_ job: TransferJob) -> String {
        if job.isActive, !job.progressLine.isEmpty {
            return job.progressLine
        }
        return transferPhaseLabel(job.phase, model: model)
    }

    private func statusColor(_ phase: String) -> Color {
        switch phase {
        case "Failed": return Color.red.opacity(0.85)
        case "Reconnecting": return Color.orange.opacity(0.85)
        default: return .secondary
        }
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
                    Button { files.openReceiveFolder(model: model) } label: { Label(model.tr("打开目录", "Folder"), systemImage: "folder") }
                }
            } else {
                Section {
                    Button { files.openReceiveFolder(model: model) } label: { Label(model.tr("打开目录", "Folder"), systemImage: "folder") }
                }
            }
            Section(model.tr("传输记录", "Transfers")) {
                if files.entries.isEmpty {
                    Text(model.tr("暂无传输记录", "No transfers yet")).foregroundStyle(.secondary)
                } else {
                    ForEach(files.entries) { entry in
                        switch entry {
                        case .job(let job): jobRow(job)
                        case .text(let item): ReceivedTextRow(item: item, model: model)
                        }
                    }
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
        transferPhaseLabel(phase, model: model)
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

struct ReceivedTextRow: View {
    let item: ReceivedText
    let model: AppModel

    var body: some View {
        let name = model.devices.first { $0.id == item.peer }?.displayName ?? String(item.peer.prefix(8))
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(model.tr("\(name) 发来文字", "Text from \(name)"))
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button { FileTransfers.shared.dismissText(item) } label: { Image(systemName: "xmark") }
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
}
