import Foundation

/// Native storage/runtime DTO. Only Rust knows the compact QR representation.
struct EasyTierRoom: Decodable, Equatable {
    struct Peer: Decodable, Hashable {
        let uri: String
        var publicKey: String? = nil
        enum CodingKeys: String, CodingKey { case uri, publicKey = "public_key" }
        var object: [String: Any] { ["uri": uri, "public_key": (publicKey as Any?) ?? NSNull()] }
        var line: String { publicKey.map { "\(uri)#pubkey=\($0)" } ?? uri }
    }

    var name: String
    var secret: String
    var peers: [Peer]
    var secureMode = false
    var relayPeer: Peer? = nil
    enum CodingKeys: String, CodingKey {
        case name, secret, peers, secureMode = "secure_mode", relayPeer = "relay_peer"
    }

    var object: [String: Any] {
        var room: [String: Any] = ["name": name, "secret": secret, "secure_mode": secureMode,
                                   "peers": peers.map(\.object)]
        if let relayPeer { room["relay_peer"] = relayPeer.object }
        return room
    }

    var storageJSON: String {
        String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }
}

struct EasyTierPublicPeer: Decodable, Identifiable {
    let id: String
    let uri: String
    let labelZh: String
    let labelEn: String
    enum CodingKeys: String, CodingKey { case id, uri, labelZh = "label_zh", labelEn = "label_en" }
}

/// Pre-init calls use the same rc_dispatch_json entry point as live settings.
struct EasyTierRoomRPC {
    struct Failure: Error { let field: String? }
    let dispatch: ([String: Any]) -> [String: Any]?

    private func value<T: Decodable>(_ request: [String: Any], _ key: String) throws -> T {
        let response = dispatch(request)
        guard response?["ok"] as? Bool == true, let value = response?[key] else {
            throw Failure(field: response?["field"] as? String)
        }
        let data = try JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed)
        return try JSONDecoder().decode(T.self, from: data)
    }

    func publicPeers() throws -> [EasyTierPublicPeer] {
        try value(["op": "public_peers"], "peers")
    }

    func decode(_ code: String) throws -> EasyTierRoom {
        try value(["op": "decode_room", "code": code], "room")
    }

    func normalize(_ room: EasyTierRoom) throws -> EasyTierRoom {
        try value(["op": "normalize_room", "room": room.object], "room")
    }

    func parsePeers(_ lines: [String]) throws -> [EasyTierRoom.Peer] {
        try value(["op": "parse_room_peers", "peers": lines], "peers")
    }

    func encode(_ room: EasyTierRoom) throws -> String {
        try value(["op": "encode_room", "room": room.object], "code")
    }
}
