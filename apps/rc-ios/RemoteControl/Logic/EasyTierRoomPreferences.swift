import Foundation

struct EasyTierRoomPreferences {
    enum StorageError: Error { case invalidItem }

    let defaults: UserDefaults
    let readItem: () throws -> String?
    let writeItem: (String) throws -> Void
    let removeItem: () throws -> Void

    private static let legacyKey = "easytier_room_code"
    private static let enabledKey = "easytier_enabled"

    var enabled: Bool {
        get { defaults.bool(forKey: Self.enabledKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.enabledKey) }
    }

    func load(decode: (String) throws -> EasyTierRoom) throws -> EasyTierRoom? {
        if let code = try readItem() {
            let room = try decode(code)
            defaults.removeObject(forKey: Self.legacyKey)
            return room
        }
        guard let legacy = defaults.string(forKey: Self.legacyKey) else { return nil }
        let room = try decode(legacy.trimmingCharacters(in: .whitespacesAndNewlines))
        try save(room)
        return room
    }

    func save(_ room: EasyTierRoom) throws {
        try writeItem(room.storageJSON)
        defaults.removeObject(forKey: Self.legacyKey)
    }

    func clear() throws {
        try removeItem()
        defaults.removeObject(forKey: Self.legacyKey)
        enabled = false
    }
}
