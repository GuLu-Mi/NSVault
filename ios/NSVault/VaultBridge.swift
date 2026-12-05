import CoreFoundation
import OSLog
import UIKit
import WebKit

@MainActor
final class VaultBridge: NSObject, WKScriptMessageHandlerWithReply {
    private static let logger = Logger(subsystem: "app.nsvault.ios", category: "bridge")
    private static let preferences: [String: Set<String>] = [
        "sort-key": ["added", "price", "purchased", "name"], "sort-dir": ["1", "-1"],
        "vault-language": ["zh-Hans", "zh-Hant", "en", "ja", "ko"],
        "vault-fan": ["true", "false"], "vault-cover-layout": ["crop", "overlay"],
        "vault-sounds": ["true", "false"], "vault-theme": ["light", "dark", "system"]
    ]

    private weak var controller: VaultWebViewController?
    private let library: LibraryStore
    private let documents: DocumentCoordinator
    private let media: MediaCoordinator?
    private let sync: SyncCoordinator?
    private let releases = ReleaseChecker()
    private let defaults = UserDefaults.standard
    private let entry: URL
    private let probe: Bool
    private var foreground = true
    private var wantsSync = false
    private var mayResumeAutoSync = true
    private var writing = false
    private var acknowledging = false
    private var transition: Task<Void, Never>?
    private var syncEpoch = 0

    init(controller: VaultWebViewController, library: LibraryStore, documents: DocumentCoordinator,
         media: MediaCoordinator?, sync: SyncCoordinator?, entry: URL, probe: Bool) {
        self.controller = controller
        self.library = library
        self.documents = documents
        self.media = media
        self.sync = sync
        self.entry = entry
        self.probe = probe
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let controller, let webView = controller.webView,
              message.webView === webView, message.frameInfo.isMainFrame,
              Self.isEntry(message.frameInfo.request.url, entry: entry),
              message.frameInfo.securityOrigin.protocol == entry.scheme,
              message.frameInfo.securityOrigin.host == entry.host,
              message.frameInfo.securityOrigin.port == entry.port,
              let request = message.body as? [String: Any],
              Set(request.keys) == Set(["v", "id", "op", "payload"]),
              Self.integer(request["v"]) == 1,
              let id = request["id"] as? String, !id.isEmpty, id.utf8.count <= 64,
              let op = request["op"] as? String, op.utf8.count <= 64,
              let payload = request["payload"] as? [String: Any]
        else {
            replyHandler(nil, "invalid-bridge-message")
            return
        }

        Task {
            do {
                var result: Any = NSNull()
                if probe {
                    result = try await runProbe(op, payload)
                } else {
                    result = try await run(op, payload)
                }
                replyHandler(["id": id, "ok": true, "result": result], nil)
            } catch {
                let code = (error as? VaultError)?.code ?? "operation-failed"
                if code == "corrupt-library" { controller.showRecovery() }
                replyHandler(["id": id, "ok": false, "code": code], nil)
            }
        }
    }

    func setForeground(_ active: Bool) {
        guard foreground != active else { return }
        foreground = active
        syncEpoch += 1
        guard let sync else { return }
        let previous = transition
        let epoch = syncEpoch
        transition = Task { [weak self] in
            await previous?.value
            if !active {
                await sync.suspend()
            } else if let self, self.wantsSync, self.foreground, self.syncEpoch == epoch {
                do { _ = try await self.startSync(sync, epoch: epoch) }
                catch {
                    if self.syncEpoch == epoch { self.wantsSync = false }
                }
            }
        }
    }

    private func runProbe(_ op: String, _ payload: [String: Any]) async throws -> Any {
        switch op {
        case "probe.ping":
            guard let sync, try await sync.call(["Op": "ping"])["pong"] as? Bool == true else {
                throw VaultError("go-ping-failed")
            }
            return "pong"
        case "probe.report":
            guard let passed = payload["passed"] as? Bool,
                  let checks = payload["checks"] as? [String: String], !checks.isEmpty, checks.count <= 20,
                  checks.allSatisfy({ $0.key.utf8.count <= 72 && $0.value.utf8.count <= 360 })
            else { throw VaultError("invalid-probe-report") }
            let detail = checks.keys.sorted().map { "\($0): \(checks[$0] ?? "")" }.joined(separator: "\n")
            Self.logger.notice("WKWebView probe passed=\(passed, privacy: .public)\n\(detail, privacy: .public)")
            controller?.showProbe(passed: passed, detail: detail)
            return NSNull()
        default:
            throw VaultError("unavailable")
        }
    }

    private func run(_ op: String, _ payload: [String: Any]) async throws -> Any {
        switch op {
        case "bootstrap":
            let snapshot = try await library.read()
            let settings = Dictionary(uniqueKeysWithValues: Self.preferences.keys.compactMap { key in
                defaults.string(forKey: key).map { (key, $0) }
            })
            return [
                "records": try JSONSerialization.jsonObject(with: snapshot.records), "revision": snapshot.revision,
                "preferences": settings, "sounds": documents.sounds(), "version": releases.current,
                "build": Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1",
                "systemTheme": controller?.systemDark ?? false,
                "capabilities": ["media": media != nil, "sync": sync != nil, "documents": true]
            ] as [String: Any]
        case "library.replace":
            guard !acknowledging, !writing else { throw VaultError("busy") }
            guard let base = Self.integer(payload["baseRevision"]),
                  let records = payload["records"] as? [[String: Any]] else { throw VaultError("invalid-library") }
            writing = true
            defer { writing = false }
            let data = try JSONSerialization.data(withJSONObject: records, options: [.sortedKeys])
            return ["revision": try await library.replace(base: base, records: data)]
        case "preferences.set":
            let key = try Self.text(payload, "key", limit: 48)
            let value = try Self.text(payload, "value", limit: 32)
            guard Self.preferences[key]?.contains(value) == true else { throw VaultError("invalid-preference") }
            defaults.set(value, forKey: key)
            if key == "vault-theme" { controller?.setTheme(value) }
        case "documents.importBackup":
            return try await documents.importBackup()
        case "documents.exportBackup":
            try await documents.exportBackup(Self.text(payload, "text", limit: LibraryStore.maxBytes))
        case "documents.pickCover":
            return ["dataURL": try await documents.pickCover()]
        case "documents.pickSound":
            return ["url": try await documents.pickSound(Self.text(payload, "name", limit: 32))]
        case "documents.resetSounds":
            try documents.resetSounds()
        case "documents.sounds":
            return documents.sounds()
        case "media.pick", "media.list", "media.preview", "media.remove", "media.share", "media.thumbnail":
            return try await runMedia(op, payload)
        case "sync.request":
            do { return try await runSync(payload) }
            catch let error as VaultError { return ["error": error.code] }
        case "links.ready":
            if let link = controller?.readyForLinks() { return link }
        case "links.openSource":
            let raw = try Self.text(payload, "url", limit: 4096)
            guard let url = URL(string: raw), Self.externalURL(url) else { throw VaultError("invalid-url") }
            _ = await UIApplication.shared.open(url, options: [:])
        case "version.check":
            return await releases.check()
        case "version.releases":
            _ = await UIApplication.shared.open(releases.releases, options: [:])
        default:
            throw VaultError("unknown-operation")
        }
        return NSNull()
    }

    private func runMedia(_ op: String, _ payload: [String: Any]) async throws -> Any {
        guard let media else { throw VaultError("unavailable") }
        let game = try Self.text(payload, "gameID", limit: 100)
        if op == "media.list" { return try await media.list(game: game) }
        if op == "media.pick" {
            return try await media.pick(game: game, source: payload["source"] as? String ?? "photos")
        }
        let id = try Self.text(payload, "id", limit: 64)
        switch op {
        case "media.thumbnail": return ["thumbnailURL": try await media.thumbnail(game: game, id: id)]
        case "media.preview": try await media.preview(game: game, id: id)
        case "media.remove": try await media.remove(game: game, id: id)
        case "media.share": try await media.share(game: game, id: id)
        default: throw VaultError("unknown-operation")
        }
        return NSNull()
    }

    private func runSync(_ payload: [String: Any]) async throws -> [String: Any] {
        guard let sync else { throw VaultError("unavailable") }
        let op = try Self.text(payload, "Op", limit: 20)
        let epoch = syncEpoch
        await transition?.value
        var go: [String: Any] = ["Op": op]
        switch op {
        case "status":
            let status = try await sync.call(go)
            if foreground, epoch == syncEpoch, !wantsSync, mayResumeAutoSync,
               status["auto"] as? Bool == true,
               let peers = status["peers"] as? [[String: Any]], !peers.isEmpty {
                return try await startSync(sync, epoch: epoch)
            }
            return status
        case "wake", "invite", "pair", "manual", "auto", "updateAddress":
            guard foreground, epoch == syncEpoch else { throw VaultError("offline") }
            if op == "pair" || op == "updateAddress" {
                let address = (payload["Address"] as? String ?? "").trimmingCharacters(in: .whitespaces)
                guard address.utf8.count <= 32, EntryLink.localEndpoint(address) else { throw VaultError("address") }
                go["Address"] = address
            }
            if op == "pair" {
                let raw = (payload["Code"] as? String ?? "").uppercased()
                let clean = raw.replacingOccurrences(of: "-", with: "").replacingOccurrences(of: " ", with: "")
                guard clean.count == 16 else { throw VaultError("code") }
                let code = String(clean.prefix(10)) + "-" + String(clean.suffix(6))
                guard EntryLink.validCode(code) else { throw VaultError("code") }
                go["Code"] = code
            }
            if op == "invite" {
                guard let address = SyncCoordinator.wifiAddress() else { throw VaultError("offline") }
                go["LocalIP"] = address
            }
            if op == "auto" {
                guard let enabled = payload["Enabled"] as? Bool else { throw VaultError("invalid") }
                go["Enabled"] = enabled
            }
            if op == "updateAddress" { go["ID"] = try Self.peerID(payload) }
            if op == "wake" || !wantsSync {
                let result = try await startSync(sync, epoch: epoch)
                if op == "wake" { return result }
            }
        case "sleep":
            wantsSync = false
            mayResumeAutoSync = false
            await sync.suspend()
            return [:]
        case "forget":
            go["ID"] = try Self.peerID(payload)
        case "resolve":
            go["ID"] = try Self.text(payload, "ID", limit: 80)
            go["Field"] = try Self.text(payload, "Field", limit: 80)
            go["Choice"] = try Self.text(payload, "Choice", limit: 1024 * 1024)
        case "view", "ack":
            guard let doc = payload["Doc"] as? [String: Any] else { throw VaultError("invalid-library") }
            go["Doc"] = doc
            if op == "ack" {
                guard !acknowledging, !writing else { throw VaultError("busy") }
                acknowledging = true
                defer { acknowledging = false }
                let snapshot = try await library.read()
                guard Self.integer(payload["baseRevision"]) == snapshot.revision
                else { throw VaultError("stale-revision") }
                return try await sync.call(go)
            }
        default:
            throw VaultError("invalid")
        }
        return try await sync.call(go)
    }

    private func startSync(_ sync: SyncCoordinator, epoch: Int) async throws -> [String: Any] {
        let state = try await sync.call(["Op": "wake"])
        guard foreground, syncEpoch == epoch else {
            if !foreground { await sync.suspend() }
            throw VaultError("offline")
        }
        wantsSync = true
        mayResumeAutoSync = true
        return state
    }

    static func externalURL(_ url: URL) -> Bool {
        url.scheme == "https" && url.host != nil && url.user == nil && url.password == nil
    }

    nonisolated static func isEntry(_ url: URL?, entry: URL) -> Bool {
        guard let url, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        parts.fragment = nil
        return parts.url == entry
    }

    private static func text(_ payload: [String: Any], _ key: String, limit: Int) throws -> String {
        guard let text = payload[key] as? String, !text.isEmpty, text.utf8.count <= limit else {
            throw VaultError("invalid")
        }
        return text
    }

    private static func integer(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let int = Int(exactly: number.doubleValue), int >= 0, int < 9_007_199_254_740_992
        else { return nil }
        return int
    }

    private static func peerID(_ payload: [String: Any]) throws -> String {
        let id = try text(payload, "ID", limit: 52)
        guard id.range(of: #"^[A-Z2-7]{52}$"#, options: .regularExpression) != nil
        else { throw VaultError("invalid") }
        return id
    }
}
