import XCTest
@testable import NSVault

final class LibraryStoreTests: XCTestCase {
    func testCommitRejectsExpiredRevisionAndRecoversPreviousSnapshot() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LibraryStore(root: root)
        let initial = try await store.read()
        let first = try await store.replace(base: initial.revision, records: Self.library("First"))
        _ = try await store.replace(base: first, records: Self.library("Second"))
        do {
            _ = try await store.replace(base: first, records: Data("[]".utf8))
            XCTFail("An old revision replaced a committed library")
        } catch let error as VaultError {
            XCTAssertEqual(error.code, "stale-revision")
        }
        let reopened = LibraryStore(root: root)
        let saved = try await reopened.read()
        XCTAssertEqual(saved.records, Self.library("Second"))
        let main = root.appendingPathComponent("library.json")
        try Data("broken".utf8).write(to: main)
        let broken = LibraryStore(root: root)
        do {
            _ = try await broken.read()
            XCTFail("Invalid data was accepted")
        } catch let error as VaultError {
            XCTAssertEqual(error.code, "corrupt-library")
        }
        try await broken.recover(usePrevious: true)
        let restored = try await broken.read()
        XCTAssertEqual(restored.records, Self.library("First"))
        XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent("library.damaged.json")), Data("broken".utf8))
    }

    func testInvalidAndDuplicateRecordsDoNotChangeStore() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = LibraryStore(root: root)
        let initial = try await store.read()
        let item = try XCTUnwrap(String(data: Self.library("First"), encoding: .utf8))
        let element = item.dropFirst().dropLast()
        for payload in ["{}", "[\(element),\(element)]"] {
            do {
                _ = try await store.replace(base: initial.revision, records: Data(payload.utf8))
                XCTFail("Invalid data was committed")
            } catch let error as VaultError {
                XCTAssertEqual(error.code, "invalid-library")
            }
        }
        let current = try await store.read()
        XCTAssertEqual(current.revision, initial.revision)
    }

    static func library(_ note: String) -> Data {
        Data(#"[{"id":"F1F0BF90-2E49-4CDF-8EC5-BFEC91F47DF2","release":"g-test.1","wish":false,"note":"\#(note)"}]"#.utf8)
    }
}
