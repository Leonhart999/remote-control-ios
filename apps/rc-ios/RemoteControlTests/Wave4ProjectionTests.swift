import Foundation
import Photos
import XCTest

final class Wave4ProjectionTests: XCTestCase {
    private func job(_ id: String, paths: [String]? = nil, phase: String = "Completed") throws -> TransferJob {
        var raw: [String: Any] = ["job_id": id, "peer_id": "fixture", "direction": "Receive", "phase": phase,
            "title": id, "files_done": 2, "files_total": 2, "bytes_done": 2, "bytes_total": 2,
            "updated_at_ms": 4, "speed_bps": 0, "progress_line": "", "can_retry": false, "can_cancel": false]
        raw["saved_file_paths"] = paths
        return try JSONDecoder().decode(TransferJob.self, from: JSONSerialization.data(withJSONObject: raw))
    }

    func testTypedRowsKeepRustOrderAndHistory() throws {
        let jobs = try Dictionary(uniqueKeysWithValues: ["1","2","3","4"].map { ($0, try job($0)) })
        let msg = ReceivedText(id: "4", peer: "fixture", text: "latest", updatedAtMs: 5)
        let rows = [["text","4"], ["job","4"], ["job","3"], ["job","2"], ["job","1"]]
        let entries = TransferEntry.ordered(rows, jobs: jobs, texts: [msg])
        XCTAssertEqual(entries.map(\.id), ["text-4","job-4","job-3","job-2","job-1"])
        XCTAssertEqual(entries.prefix(3).map(\.id), ["text-4","job-4","job-3"])
        XCTAssertEqual(TransferEntry.ordered([["job","3"]], jobs: jobs, texts: []).map(\.id), ["job-3"])
    }

    func testOnlyFirstDeliveredBatchIsConsumedAndDenialRetainsAllFiles() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let urls = ["a (1).jpg", "b.png", "notes.txt"].map { dir.appendingPathComponent($0) }
        let data = Data([1,2,3])
        for url in urls { try data.write(to: url) }
        var consumed = Set<String>()
        XCTAssertNil(try job("4").takeSavedFiles(consumed: &consumed))
        XCTAssertNil(try job("4", paths: urls.map(\.path), phase: "Reconnecting").takeSavedFiles(consumed: &consumed))
        let done = try job("4", paths: urls.map(\.path))
        let batch = try XCTUnwrap(done.takeSavedFiles(consumed: &consumed))
        XCTAssertEqual(batch, urls)
        XCTAssertNil(done.takeSavedFiles(consumed: &consumed))
        XCTAssertEqual(try job("dir", paths: []).takeSavedFiles(consumed: &consumed), [])
        do {
            try await LocalMediaSaver.save(batch) { .denied }
            XCTFail("Photo access was denied")
        } catch { XCTAssertEqual((error as? CocoaError)?.code, .fileWriteNoPermission) }
        for url in urls { XCTAssertEqual(try Data(contentsOf: url), data) }
    }

    func testOnlyProjectedWindowsDevicesOfferCredentialRows() throws {
        let raw = #"[{"id":"pc","unlock_settings":true},{"id":"mac","remembered":true,"unlock_settings":false},{"id":"phone","form":"phone","unlock_settings":false}]"#
        let devices = try JSONDecoder().decode([DeviceItem].self, from: Data(raw.utf8))
        XCTAssertEqual(devices.filter(\.unlockSettings).map(\.id), ["pc"])
    }
}
