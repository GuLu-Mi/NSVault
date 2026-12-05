import Darwin
import Foundation

struct EntryLink {
    let url: URL

    init?(_ url: URL) {
        guard url.absoluteString.utf8.count <= 1024,
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == "nsvault", parts.user == nil, parts.password == nil,
              parts.port == nil, parts.fragment == nil, let items = parts.queryItems,
              Set(items.map(\.name)).count == items.count,
              items.allSatisfy({ $0.value != nil })
        else { return nil }
        let values = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        switch (parts.host, parts.percentEncodedPath) {
        case ("collection", "/add"):
            guard Set(values.keys) == Set(["game", "gen", "region"]),
                  let game = values["game"],
                  game.range(of: #"^[A-Za-z0-9-]{1,100}$"#, options: .regularExpression) != nil,
                  let gen = values["gen"], ["1", "2"].contains(gen),
                  let region = values["region"],
                  ["HK", "TW", "ASI", "AUS", "CHN", "CHT", "EUR", "JPN", "KOR", "USA"].contains(region)
            else { return nil }
        case ("sync", "/pair"):
            guard Set(values.keys).isSubset(of: ["code", "address"]),
                  let code = values["code"], Self.validCode(code),
                  values["address"].map({ $0.isEmpty || Self.localEndpoint($0) }) ?? true
            else { return nil }
        default:
            return nil
        }
        self.url = url
    }

    static func validCode(_ code: String) -> Bool {
        code.range(of: #"^[A-Z2-7]{10}-[0-9]{6}$"#, options: .regularExpression) != nil
    }

    static func localEndpoint(_ address: String) -> Bool {
        let parts = address.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 1 || parts.count == 2 else { return false }
        var input = in_addr()
        guard inet_pton(AF_INET, String(parts[0]), &input) == 1 else { return false }
        if parts.count == 2 {
            guard let port = UInt16(parts[1]), port > 0, String(port) == parts[1] else { return false }
        }
        let bytes = UInt32(bigEndian: input.s_addr)
        let first = bytes >> 24
        let second = (bytes >> 16) & 255
        return first == 10 || first == 127 || (first == 172 && (16...31).contains(second))
            || (first == 192 && second == 168) || (first == 169 && second == 254)
    }
}

final class SyncCoordinator: Sendable {
    private let queue = DispatchQueue(label: "app.nsvault.go", qos: .userInitiated)
    let root: URL
    private let handle: UInt64

    init(root: URL, name: String) throws {
        self.root = root
        let result = try root.path.withCString { path in
            try name.withCString { name in
                try "{}".withCString { options in
                    try VaultGo.read(VaultSyncStart(
                        UnsafeMutablePointer(mutating: path), UnsafeMutablePointer(mutating: name),
                        UnsafeMutablePointer(mutating: options)))
                }
            }
        }
        guard let handle = (result["handle"] as? NSNumber)?.uint64Value else {
            throw VaultError("sync-start-failed")
        }
        self.handle = handle
    }

    deinit {
        let handle = handle
        queue.async { VaultGo.discard(VaultSyncStop(handle)) }
    }

    func call(_ request: [String: Any]) async throws -> [String: Any] {
        let text = String(decoding: try JSONSerialization.data(withJSONObject: request), as: UTF8.self)
        return try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                do { continuation.resume(returning: try invoke(text)) }
                catch { continuation.resume(throwing: error) }
            }
        }
    }

    // Sleep can cancel a pair request that is still waiting on network I/O.
    func suspend() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { [self] in
                _ = try? invoke(#"{"Op":"sleep"}"#)
                continuation.resume()
            }
        }
    }

    private func invoke(_ text: String) throws -> [String: Any] {
        try text.withCString { try VaultGo.read(VaultSyncRequest(handle, UnsafeMutablePointer(mutating: $0))) }
    }

    static func wifiAddress() -> String? {
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let first = interfaces else { return nil }
        defer { freeifaddrs(first) }
        var current: UnsafeMutablePointer<ifaddrs>? = first
        while let node = current {
            let entry = node.pointee
            current = entry.ifa_next
            guard let address = entry.ifa_addr, address.pointee.sa_family == UInt8(AF_INET),
                  String(cString: entry.ifa_name) == "en0" else { continue }
            let inet = UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_in.self)
            var ip = inet.pointee.sin_addr
            var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &ip, &text, socklen_t(INET_ADDRSTRLEN)) != nil else { continue }
            let result = String(cString: text)
            if EntryLink.localEndpoint(result) { return result }
        }
        return nil
    }
}
