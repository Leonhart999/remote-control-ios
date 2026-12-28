import XCTest

final class EasyTierRoomPreferencesTests: XCTestCase {
    private enum Failure: Error { case locked }
    private let domain = "EasyTierRoomTests." + UUID().uuidString
    private lazy var defaults = UserDefaults(suiteName: domain)!
    private let room = EasyTierRoom(name: "房间", secret: String(repeating: "字", count: 520),
                                    peers: [.init(uri: "tcp://test.invalid:1")], secureMode: true)
    private let legacyKey = "easytier_room_code"
    // Fixed vector produced by Rust encode_room, not a second implementation of its codec.
    private let legacy = "rcet1:eyJuIjoiZml4dHVyZSIsInMiOiJY" + String(repeating: "WFhY", count: 109)
        + "IiwicCI6WyJ0Y3A6Ly90ZXN0LmludmFsaWQ6MSJdfQ"
    private let legacyRoom = EasyTierRoom(name: "fixture", secret: String(repeating: "X", count: 328),
                                         peers: [.init(uri: "tcp://test.invalid:1")])
    private var item: String?
    private var writes = 0
    private var locked = false

    private func decode(_ raw: String) throws -> EasyTierRoom {
        if raw == legacy { return legacyRoom }
        return try JSONDecoder().decode(EasyTierRoom.self, from: Data(raw.utf8))
    }

    private var prefs: EasyTierRoomPreferences {
        EasyTierRoomPreferences(defaults: defaults, readItem: {
            if self.locked { throw Failure.locked }
            return self.item
        }, writeItem: { json in
            if self.locked { throw Failure.locked }
            self.writes += 1
            self.item = json
        }, removeItem: {
            if self.locked { throw Failure.locked }
            self.item = nil
        })
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: domain)
        super.tearDown()
    }

    func testMigratesLegacyCodeAsFullUTF8JSONOnlyAfterSuccessfulWrite() throws {
        XCTAssertEqual(legacy.utf8.count, 512)
        defaults.set(legacy, forKey: legacyKey)
        prefs.enabled = true
        let failing = EasyTierRoomPreferences(defaults: defaults, readItem: { nil },
                                              writeItem: { _ in throw Failure.locked }, removeItem: {})
        XCTAssertThrowsError(try failing.load(decode: decode))
        XCTAssertEqual(defaults.string(forKey: legacyKey), legacy)
        XCTAssertEqual(try prefs.load(decode: decode), legacyRoom)
        let json = try XCTUnwrap(item)
        XCTAssertNotEqual(json, legacy)
        XCTAssertEqual(try JSONDecoder().decode(EasyTierRoom.self, from: Data(json.utf8)), legacyRoom)
        XCTAssertNil(defaults.object(forKey: legacyKey))
        XCTAssertTrue(prefs.enabled)
        XCTAssertEqual(try prefs.load(decode: decode), legacyRoom)
        XCTAssertEqual(writes, 1)
    }

    func testExistingKeychainCodeWinsWithoutRewritingIt() throws {
        item = legacy
        defaults.set("old-fixture", forKey: legacyKey)
        XCTAssertEqual(try prefs.load(decode: decode), legacyRoom)
        XCTAssertNil(defaults.object(forKey: legacyKey))
        XCTAssertEqual(writes, 0)
    }

    func testLockedReadKeepsLegacyAndPreference() throws {
        defaults.set(legacy, forKey: legacyKey)
        prefs.enabled = true
        locked = true
        XCTAssertThrowsError(try prefs.load(decode: decode))
        XCTAssertEqual(writes, 0)
        XCTAssertEqual(defaults.string(forKey: legacyKey), legacy)
        XCTAssertTrue(prefs.enabled)
    }

    func testInvalidKeychainDoesNotDiscardLegacyOrGetOverwritten() throws {
        defaults.set(legacy, forKey: legacyKey)
        item = "invalid-fixture"
        XCTAssertThrowsError(try prefs.load(decode: decode))
        XCTAssertEqual(writes, 0)
        XCTAssertEqual(defaults.string(forKey: legacyKey), legacy)
    }

    func testDisableRetainsRoomAndClearCommitsOnlyOnSuccess() throws {
        try prefs.save(room)
        let json = try XCTUnwrap(item)
        XCTAssertGreaterThan(json.utf8.count, 512)
        XCTAssertEqual(try JSONDecoder().decode(EasyTierRoom.self, from: Data(json.utf8)), room)
        XCTAssertNil(defaults.object(forKey: legacyKey))
        prefs.enabled = true
        prefs.enabled = false
        XCTAssertEqual(try prefs.load(decode: decode), room)
        prefs.enabled = true
        defaults.set(legacy, forKey: legacyKey)
        locked = true
        XCTAssertThrowsError(try prefs.clear())
        XCTAssertTrue(prefs.enabled)
        XCTAssertEqual(item, json)
        XCTAssertEqual(defaults.string(forKey: legacyKey), legacy)
        locked = false
        try prefs.clear()
        XCTAssertNil(try prefs.load(decode: decode))
        XCTAssertFalse(prefs.enabled)
        XCTAssertNil(defaults.object(forKey: legacyKey))
    }
}
