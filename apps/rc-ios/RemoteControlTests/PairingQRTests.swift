import XCTest

extension PairingQR {
    static let invitesOnly = PairingQR(decodeRoom: { _ in
        XCTFail("Non-room scans must not dispatch a room RPC")
        throw EasyTierRoomRPC.Failure(field: "code")
    })
}

final class PairingQRTests: XCTestCase {
    func testBothPrefixesPreservePayloadCase() {
        XCTAssertEqual(PairingQR.invitesOnly.candidate("  rc1Aaz29\n"), "rc1Aaz29")
        XCTAssertEqual(PairingQR.invitesOnly.candidate("rcr1zZA19"), "rcr1zZA19")
    }

    func testUnrelatedAndMalformedPayloadsAreRejected() {
        for value in ["", "rc1", "rcr1", "RC1abc", "rc1a0", "rc1OIl", "rc1a\u{0}b",
                      "https://example.com/?code=rc1abc", "rc1abc?x=1", "rcr1abc rc1abc", "rc1字"] {
            XCTAssertNil(PairingQR.invitesOnly.candidate(value))
        }
    }
}
