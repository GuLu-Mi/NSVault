import CoreFoundation
import Foundation

struct VaultError: Error {
    let code: String
    init(_ code: String) { self.code = code }
}

actor LibraryStore {
    struct Snapshot {
        let records: Data
        let revision: Int
    }

    static let maxBytes = 24 * 1024 * 1024
    private let root: URL
    private var current: Snapshot?
    private var main: URL { root.appendingPathComponent("library.json") }
    private var previous: URL { root.appendingPathComponent("library.previous.json") }

    init(root: URL) { self.root = root }

    func read() throws -> Snapshot {
        if let current { return current }
        let records: Data
        do {
            records = try Self.readFile(main)
            try Self.validate(records)
        } catch let error as CocoaError where [.fileNoSuchFile, .fileReadNoSuchFile].contains(error.code) {
            if FileManager.default.fileExists(atPath: previous.path) {
                throw VaultError("corrupt-library")
            }
            return remember(Data("[]".utf8))
        } catch {
            throw VaultError("corrupt-library")
        }
        return remember(records)
    }

    func replace(base: Int, records: Data) throws -> Int {
        let old = try read()
        guard base == old.revision else { throw VaultError("stale-revision") }
        try Self.validate(records)
        if old.records == records { return old.revision }
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try old.records.write(to: previous, options: .atomic)
            try records.write(to: main, options: .atomic)
        } catch {
            throw VaultError("write-failed")
        }
        return remember(records).revision
    }

    func recover(usePrevious: Bool) throws {
        let replacement = usePrevious ? try Self.readFile(previous) : Data("[]".utf8)
        try Self.validate(replacement)
        var destination = root.appendingPathComponent("library.damaged.json")
        if FileManager.default.fileExists(atPath: destination.path) {
            destination = root.appendingPathComponent("library.damaged-\(UUID().uuidString).json")
        }
        if FileManager.default.fileExists(atPath: main.path) {
            try FileManager.default.copyItem(at: main, to: destination)
        }
        try replacement.write(to: main, options: .atomic)
        _ = remember(replacement)
    }

    func damagedFile() -> URL { main }

    private func remember(_ data: Data) -> Snapshot {
        let revision = current.map { $0.revision + 1 } ?? Int.random(in: 1..<(1 << 50))
        let snapshot = Snapshot(records: data, revision: revision)
        current = snapshot
        return snapshot
    }

    private static func readFile(_ url: URL) throws -> Data {
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true, let size = values.fileSize, size <= maxBytes else {
            throw VaultError("invalid-library")
        }
        return try Data(contentsOf: url)
    }

    private static func validate(_ data: Data) throws {
        guard data.count <= maxBytes else { throw VaultError("too-large") }
        guard let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]],
              rows.count <= 100_000 else { throw VaultError("invalid-library") }
        var ids = Set<UUID>()
        for row in rows {
            guard let id = (row["id"] as? String).flatMap(UUID.init(uuidString:)),
                  ids.insert(id).inserted,
                  let release = row["release"] as? String,
                  release.range(of: #"^[A-Za-z0-9-]{1,100}\.[12]$"#, options: .regularExpression) != nil
            else { throw VaultError("invalid-library") }
            if let wish = row["wish"] {
                guard let value = wish as? NSNumber, CFGetTypeID(value) == CFBooleanGetTypeID()
                else { throw VaultError("invalid-library") }
            }
        }
    }
}
