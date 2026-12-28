import XCTest

final class EasyTierRoomTests: XCTestCase {
    private let vector = "rcet1:eyJuIjoiYSIsInMiOiJiIiwicCI6WyJ0Y3A6Ly94OjEiXX0"
    private let room = EasyTierRoom(name: "a", secret: "b", peers: [.init(uri: "tcp://x:1")])

    func testCanonicalExchangeUsesRustForDecodeAndEncode() throws {
        var ops: [String] = []
        let rpc = EasyTierRoomRPC { request in
            let op = request["op"] as? String
            ops.append(op ?? "")
            if op == "decode_room" {
                XCTAssertEqual(request["code"] as? String, self.vector)
                return ["ok": true, "room": self.room.object]
            }
            XCTAssertEqual(op, "encode_room")
            XCTAssertEqual(request["room"] as? NSDictionary, self.room.object as NSDictionary)
            return ["ok": true, "code": self.vector]
        }
        let qr = PairingQR(decodeRoom: rpc.decode)
        XCTAssertEqual(qr.candidate("  \(vector)\n"), vector)
        XCTAssertEqual(try rpc.encode(rpc.decode(vector)), vector)
        XCTAssertEqual(ops, ["decode_room", "decode_room", "encode_room"])
    }

    func testOptionalRelayStoragePreservesPinWithoutAddingDiscoveryPeer() throws {
        let decoder = JSONDecoder()
        XCTAssertNil(room.object["relay_peer"])
        XCTAssertNil(try decoder.decode(EasyTierRoom.self, from: Data(room.storageJSON.utf8)).relayPeer)

        var json = room.object
        json["relay_peer"] = NSNull()
        XCTAssertNil(try decoder.decode(EasyTierRoom.self, from: JSONSerialization.data(withJSONObject: json)).relayPeer)

        let key = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="
        json["secure_mode"] = true
        json["relay_peer"] = ["uri": "tcp://relay.example:11010", "public_key": key]
        let imported = try decoder.decode(EasyTierRoom.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(imported.relayPeer?.line, "tcp://relay.example:11010#pubkey=\(key)")
        XCTAssertEqual(imported.peers, room.peers)
        XCTAssertEqual(imported.object as NSDictionary, json as NSDictionary)
        XCTAssertEqual(try decoder.decode(EasyTierRoom.self, from: Data(imported.storageJSON.utf8)), imported)
    }

    func testMalformedRoomCodesDoNotFinishScan() {
        var seen: [String] = []
        let qr = PairingQR(decodeRoom: { code in
            seen.append(code)
            throw EasyTierRoomRPC.Failure(field: "code")
        })
        let malformed = ["rcet1:", vector + "=", vector + "A", "rcet1:" + String(repeating: "x", count: 507)]
        for code in ["", "rc1:x"] + malformed { XCTAssertNil(qr.candidate(code)) }
        XCTAssertEqual(seen, malformed)
    }

    func testCatalogAndPeerLinesPreservePinsAndRustOrdering() throws {
        let key = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="
        let lines = ["tcp://x:1#pubkey=\(key)", "tcp://x:1#pubkey=\(key)", "wss://example.com"]
        let rpc = EasyTierRoomRPC { request in
            if request["op"] as? String == "public_peers" {
                return ["ok": true, "peers": [["id": "fixture", "uri": "tcp://x:1", "label_zh": "节点", "label_en": "Node"]]]
            }
            XCTAssertEqual(request["op"] as? String, "parse_room_peers")
            XCTAssertEqual(request["peers"] as? [String], lines)
            return ["ok": true, "peers": [["uri": "tcp://x:1", "public_key": key],
                                          ["uri": "wss://example.com:443", "public_key": NSNull()]]]
        }
        let catalog = try XCTUnwrap(rpc.publicPeers().first)
        XCTAssertEqual([catalog.id, catalog.uri, catalog.labelZh, catalog.labelEn], ["fixture", "tcp://x:1", "节点", "Node"])
        let peers = try rpc.parsePeers(lines)
        XCTAssertEqual(peers.map(\.line), [lines[0], "wss://example.com:443"])
        XCTAssertEqual(peers.first?.publicKey, key)
    }

    func testLongRoomNormalizesAndPersistsWithoutCallingEncode() throws {
        var draft = room
        draft.name = "房间"
        draft.secret = String(repeating: "字", count: 513)
        draft.secureMode = true
        var ops: [String] = []
        let rpc = EasyTierRoomRPC { request in
            let op = request["op"] as? String
            ops.append(op ?? "")
            XCTAssertEqual(request["room"] as? NSDictionary, draft.object as NSDictionary)
            return op == "normalize_room" ? ["ok": true, "room": draft.object] : ["ok": false, "field": "code"]
        }
        let stored = try rpc.normalize(draft)
        XCTAssertEqual(stored, draft)
        let data = Data(stored.storageJSON.utf8)
        XCTAssertGreaterThan(data.count, 512)
        XCTAssertEqual(try JSONDecoder().decode(EasyTierRoom.self, from: data), draft)
        XCTAssertEqual(ops, ["normalize_room"])
        XCTAssertThrowsError(try rpc.encode(draft)) { XCTAssertEqual(($0 as? EasyTierRoomRPC.Failure)?.field, "code") }
        XCTAssertEqual(ops, ["normalize_room", "encode_room"])
    }

    func testRejectedPeerFieldsReachEditorUnchanged() {
        for field in ["peers.uri", "peers.public_key"] {
            let rpc = EasyTierRoomRPC { _ in ["ok": false, "field": field] }
            XCTAssertThrowsError(try rpc.parsePeers(["bad"])) {
                XCTAssertEqual(($0 as? EasyTierRoomRPC.Failure)?.field, field)
            }
        }
    }
}
