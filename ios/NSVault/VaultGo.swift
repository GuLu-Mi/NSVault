import Foundation

enum VaultGo {
    static func read(_ pointer: UnsafeMutablePointer<CChar>?) throws -> [String: Any] {
        guard let pointer else { throw VaultError("go-no-response") }
        defer { VaultFree(pointer) }
        guard let text = String(validatingUTF8: pointer),
              let result = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
        else { throw VaultError("go-invalid-response") }
        if let code = result["error"] as? String, !code.isEmpty {
            throw VaultError(VaultGo.publicErrors.contains(code) ? code : "sync-failed")
        }
        return result
    }

    private static let publicErrors: Set<String> = [
        "address", "code", "identity", "expired", "denied", "busy", "offline", "paused",
        "invalid", "invalid-media", "invalid-library", "network", "protocol", "not-paired",
        "bad-request", "pin", "waiting", "refused", "old-peer", "foreground-required",
        "http-400", "http-403", "http-409", "http-429"
    ]

    static func discard(_ pointer: UnsafeMutablePointer<CChar>?) {
        if let pointer { VaultFree(pointer) }
    }
}

final class VaultWeb {
    let handle: UInt64
    let entry: URL

    init(root: URL) throws {
        let info = try root.path.withCString { path in
            // cgo exports char* even when the C-side input is read-only.
            try VaultGo.read(VaultWebStart(UnsafeMutablePointer(mutating: path)))
        }
        guard let handle = (info["handle"] as? NSNumber)?.uint64Value,
              let entry = (info["entryURL"] as? String).flatMap(URL.init(string:))
        else { throw VaultError("web-start-failed") }
        self.handle = handle
        self.entry = entry
    }

    deinit { VaultGo.discard(VaultWebStop(handle)) }

    func fileURL(_ file: URL) throws -> String {
        let result = try file.path.withCString {
            try VaultGo.read(VaultWebFile(handle, UnsafeMutablePointer(mutating: $0)))
        }
        guard let url = result["url"] as? String else { throw VaultError("invalid-path") }
        return url
    }
}
