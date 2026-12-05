import Foundation

struct ReleaseChecker {
    struct Version: Comparable {
        let parts: [Int]

        init?(_ value: String) {
            let components = value.split(separator: ".", omittingEmptySubsequences: false)
            let parts = components.compactMap { part -> Int? in
                guard !part.isEmpty, part.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
                return Int(part)
            }
            guard components.count == 3, parts.count == 3 else { return nil }
            self.parts = parts
        }

        static func < (lhs: Self, rhs: Self) -> Bool {
            lhs.parts.lexicographicallyPrecedes(rhs.parts)
        }
    }

    private struct Release: Decodable {
        struct Asset: Decodable { let name: String }
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]
    }

    let owner: String
    let repository: String
    let current: String

    init(bundle: Bundle = .main) {
        owner = Self.component(bundle.object(forInfoDictionaryKey: "NSVaultReleaseOwner")) ?? "ZYXWVU1"
        repository = Self.component(bundle.object(forInfoDictionaryKey: "NSVaultReleaseRepo")) ?? "NSVault"
        current = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.4.0"
    }

    var releases: URL {
        URL(string: "https://github.com/\(owner)/\(repository)/releases")!
    }

    func check() async -> [String: String] {
        let api = URL(string: "https://api.github.com/repos/\(owner)/\(repository)/releases?per_page=100")!
        var request = URLRequest(url: api, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if (response as? HTTPURLResponse)?.statusCode == 404 { return ["status": "unpublished"] }
            guard (response as? HTTPURLResponse)?.statusCode == 200, data.count < 16 * 1024 * 1024
            else { return ["status": "offline"] }
            return try Self.evaluate(data, installed: current)
        } catch {
            return ["status": "offline"]
        }
    }

    static func evaluate(_ data: Data, installed: String) throws -> [String: String] {
        let releases = try JSONDecoder().decode([Release].self, from: data)
        let versions: [(Version, String)] = releases.compactMap { release in
            guard !release.draft, !release.prerelease else { return nil }
            let value = release.tag_name.hasPrefix("v") ? String(release.tag_name.dropFirst()) : release.tag_name
            guard let version = Version(value),
                  release.assets.contains(where: { $0.name == "NSVault-iOS-\(value)-arm64-unsigned.ipa" })
            else { return nil }
            return (version, value)
        }
        guard let latest = versions.max(by: { $0.0 < $1.0 }) else { return ["status": "unpublished"] }
        guard let version = Version(installed), version < latest.0 else { return ["status": "current"] }
        return ["status": "available", "version": latest.1]
    }

    private static func component(_ raw: Any?) -> String? {
        guard let part = raw as? String,
              part.range(of: #"^[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,99}$"#, options: .regularExpression) != nil
        else { return nil }
        return part
    }
}
