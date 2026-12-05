import XCTest
@testable import NSVault

final class EntryLinkTests: XCTestCase {
    func testValidLinksAndMissingPairAddress() {
        for text in [
            "nsvault://collection/add?game=g-abc&gen=2&region=TW",
            "nsvault://sync/pair?code=ABCDEF2345-000001",
            "nsvault://sync/pair?code=ABCDEF2345-000001&address=192.168.1.14%3A47820"
        ] {
            XCTAssertNotNil(EntryLink(URL(string: text)!))
        }
    }

    func testRejectsForeignHostsUnexpectedKeysAndAmbiguousAddresses() {
        for text in [
            "https://sync/pair?code=ABCDEF2345-000001",
            "nsvault://sync/pair?code=ABCDEF2345-000001&address=8.8.8.8",
            "nsvault://sync/pair?code=ABCDEF2345-000001&address=10.0.0.7:65536",
            "nsvault://sync/pair?code=ABCDEF2345-000001&code=ABCDEF2345-000002",
            "nsvault://collection/add?game=g-abc&gen=2&region=TW&save=true"
        ] {
            XCTAssertNil(EntryLink(URL(string: text)!))
        }
    }
}

final class ReleaseCheckerTests: XCTestCase {
    func testFiltersToStableIOSAssetsAndComparesNumericVersions() throws {
        let data = Data("""
        [
          {"tag_name":"v1.0.0","draft":false,"prerelease":true,"assets":[{"name":"NSVault-iOS-1.0.0-arm64-unsigned.ipa"}]},
          {"tag_name":"v0.11.0","draft":true,"prerelease":false,"assets":[{"name":"NSVault-iOS-0.11.0-arm64-unsigned.ipa"}]},
          {"tag_name":"v0.10.0","draft":false,"prerelease":false,"assets":[{"name":"NSVault-iOS-0.10.0-arm64-unsigned.ipa"}]},
          {"tag_name":"v0.9.0","draft":false,"prerelease":false,"assets":[{"name":"NSVault-Android-0.9.0.apk"}]}
        ]
        """.utf8)
        XCTAssertEqual(try ReleaseChecker.evaluate(data, installed: "0.9.0"), ["status": "available", "version": "0.10.0"])
        XCTAssertEqual(try ReleaseChecker.evaluate(data, installed: "0.10.0"), ["status": "current"])
        XCTAssertEqual(try ReleaseChecker.evaluate(Data("[]".utf8), installed: "0.4.0"), ["status": "unpublished"])
    }
}
