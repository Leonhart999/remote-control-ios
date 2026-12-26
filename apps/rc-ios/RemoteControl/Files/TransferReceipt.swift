import Foundation

struct TransferJob: Decodable, Identifiable, Equatable {
    let jobId, peerId, direction, phase, title, progressLine: String
    let bytesDone, bytesTotal: UInt64
    let primarySavedPath, errorMessage: String?
    let savedFilePaths: [String]?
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
        case bytesDone = "bytes_done", bytesTotal = "bytes_total"
        case savedFilePaths = "saved_file_paths"
        case primarySavedPath = "primary_saved_path"
        case errorMessage = "error_message", canRetry = "can_retry", canCancel = "can_cancel"
        case progressLine = "progress_line"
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

enum TransferEntry: Identifiable {
    case job(TransferJob)
    case text(ReceivedText)

    var id: String {
        switch self {
        case .job(let job): return "job-\(job.jobId)"
        case .text(let item): return "text-\(item.id)"
        }
    }
}

extension TransferEntry {
    static func ordered(_ rows: [[String]], jobs: [String: TransferJob], texts: [ReceivedText]) -> [Self] {
        let messages = Dictionary(uniqueKeysWithValues: texts.map { ($0.id, $0) })
        return rows.compactMap { row in
            guard row.count == 2 else { return nil }
            switch row[0] {
            case "job": return jobs[row[1]].map(Self.job)
            case "text": return messages[row[1]].map(Self.text)
            default: return nil
            }
        }
    }
}

extension TransferJob {
    func takeSavedFiles(consumed: inout Set<String>) -> [URL]? {
        guard isReceive, phase == "Completed", let savedFilePaths, consumed.insert(jobId).inserted else { return nil }
        return savedFilePaths.map { URL(fileURLWithPath: $0) }
    }
}
