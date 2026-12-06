import UIKit
import UniformTypeIdentifiers
import WebKit
import Network
import PhotosUI
import ImageIO
import OSLog

@main
final class App: UIResponder, UIApplicationDelegate {}

@objc(VaultScene)
final class VaultScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var vault: VaultController?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let controller = VaultController()
        vault = controller
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        self.window = window
        window.makeKeyAndVisible()
        if let url = options.urlContexts.first?.url { controller.openEntry(url) }
    }

    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        if let url = contexts.first?.url { vault?.openEntry(url) }
    }

    func sceneDidBecomeActive(_ scene: UIScene) { vault?.activateWebContent() }

    func sceneDidEnterBackground(_ scene: UIScene) { vault?.suspendWebContent() }
}

final class VaultController: UIViewController, WKNavigationDelegate, WKUIDelegate,
                             WKScriptMessageHandler, WKScriptMessageHandlerWithReply, UIDocumentPickerDelegate, PHPickerViewControllerDelegate,
                             UIImagePickerControllerDelegate, UINavigationControllerDelegate,
                             UIAdaptivePresentationControllerDelegate {
    private var web: WKWebView!
    private var port = 0
    private var ready = false
    private var foreground = false
    private var activeNavigation: WKNavigation?
    private var webCheck: Task<Void, Never>?
    private var webRetry: Task<Void, Never>?
    private var bridgeSource = ""
    private var reloadReason: String? = "initial-load"
    private var retryCount = 0
    private var webStatus: UIView?
    private var webStatusLabel: UILabel?
    private var webRetryButton: UIButton?
    private var webSpinner: UIActivityIndicatorView?
    private var pendingEntry: URL?
    private var dark = false
    private var keyboardVisible = false
    private var soundCue: String?
    private var exportURL: URL?
    private struct MediaPick: Decodable {
        let id, source, game: String
        var cover: Bool { game.isEmpty }
    }
    private var mediaPick: MediaPick?
    private let mediaQueue = DispatchQueue(label: "app.nsvault.media", qos: .userInitiated)
    private let assetsQueue = DispatchQueue(label: "app.nsvault.assets", qos: .userInitiated)
    private let queue = DispatchQueue(label: "app.nsvault.sync")
    private let lanPaths = [NWPathMonitor(requiredInterfaceType: .wifi),
                            NWPathMonitor(requiredInterfaceType: .wiredEthernet)]
    private var backGestures: [UIScreenEdgePanGestureRecognizer] = []
    private let files = FileManager.default
    private static let cues = ["shelf-step", "open-card", "close-card"]
    private static let bundledArt = #"\A(shell[12]|(thumbs/)?(art|fan-art|templates)/[a-zA-Z0-9_-]+)\.webp\z"#
    private static let webLogger = Logger(subsystem: "app.nsvault.ios", category: "WebContent")
    private static let webLogKey = "web-content-diagnostics"
    private static let logLifetime: TimeInterval = 72 * 60 * 60
    private let site = Bundle.main.bundleURL.appendingPathComponent("Web", isDirectory: true)
    private let dataFolder = URL.applicationSupportDirectory.appendingPathComponent("NSVault", isDirectory: true)
    private static var serverPort = 0

    override var preferredStatusBarStyle: UIStatusBarStyle { dark ? .lightContent : .darkContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        for monitor in lanPaths { monitor.start(queue: queue) }
        view.backgroundColor = .systemBackground
        do {
            try files.createDirectory(at: dataFolder, withIntermediateDirectories: true)
            bridgeSource = try String(contentsOf: site.appendingPathComponent("ios-bridge.js"), encoding: .utf8)
            if Self.serverPort == 0 {
                let preferred = UserDefaults.standard.integer(forKey: "webPort")
                Self.serverPort = Int(VaultStart(site.path, dataFolder.appendingPathComponent("sync").path,
                                                UIDevice.current.model, Int32(preferred)))
            }
            port = Self.serverPort
            guard port > 0 else { throw CocoaError(.fileReadUnknown) }
            UserDefaults.standard.set(port, forKey: "webPort")
            installWebView()
        } catch {
            let message = UILabel()
            message.text = "NS Vault · " + error.localizedDescription
            message.numberOfLines = 0
            message.frame = view.bounds.insetBy(dx: 24, dy: 30)
            message.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(message)
        }
    }

    private func installWebView() {
        if let web {
            web.navigationDelegate = nil
            web.uiDelegate = nil
            web.stopLoading()
            let messages = web.configuration.userContentController
            messages.removeScriptMessageHandler(forName: "vault")
            messages.removeScriptMessageHandler(forName: "vaultAsset", contentWorld: .page)
            web.removeFromSuperview()
        }
        backGestures.removeAll()
        let config = WKWebViewConfiguration()
        // Recreated views keep the same local origin and WebKit storage as the previous view.
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        // The album resolves the selected video asynchronously after a tap.
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.addUserScript(WKUserScript(source: bridgeSource, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController.add(self, name: "vault")
        config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "vaultAsset")
        web = WKWebView(frame: .zero, configuration: config)
            #if targetEnvironment(simulator)
        web.isInspectable = true
            #endif
        web.uiDelegate = self
        web.navigationDelegate = self
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.bounces = false
        web.translatesAutoresizingMaskIntoConstraints = false
        view.insertSubview(web, at: 0)
        for edge in [UIRectEdge.left, .right] {
            let pan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(edgeBack(_:)))
            pan.edges = edge
            pan.isEnabled = false
            web.addGestureRecognizer(pan)
            web.scrollView.panGestureRecognizer.require(toFail: pan)
            backGestures.append(pan)
        }
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([web.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
                                     web.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
                                     web.topAnchor.constraint(equalTo: safe.topAnchor),
                                     web.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor)])
    }

    func activateWebContent() {
        let returningFromBackground = !foreground
        foreground = true
        guard let web else { return }
        if webRetryButton?.isHidden == false {
            guard returningFromBackground else { return }
            retryCount = 0
            installWebView()
            loadWebContent("foreground-retry")
            return
        }
        if let reason = reloadReason {
            if reason == "initial-load" { loadWebContent(reason) }
            else { retryWebContent(reason) }
        } else if !ready {
            watchWebContent(seconds: 6, reason: "start-timeout")
        } else {
            watchWebContent(seconds: 3, reason: "foreground-timeout")
            let navigation = activeNavigation
            web.evaluateJavaScript("document.documentElement.dataset.vaultReady === 'true'") { [weak self] value, error in
                guard let self, self.foreground, self.ready, self.activeNavigation === navigation else { return }
                if error == nil && (value as? Bool) == true {
                    self.webCheck?.cancel()
                } else {
                    self.recoverWebContent("foreground-incomplete", error: error)
                }
            }
        }
    }

    func suspendWebContent() {
        foreground = false
        webCheck?.cancel()
        webRetry?.cancel()
        webRetry = nil
    }

    private func watchWebContent(seconds: Int, reason: String) {
        webCheck?.cancel()
        webCheck = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, self.foreground else { return }
            self.recoverWebContent(reason)
        }
    }

    private func loadWebContent(_ reason: String) {
        guard let url = URL(string: "http://127.0.0.1:\(port)/"), port > 0 else { return }
        activeNavigation = nil
        ready = false
        reloadReason = nil
        for gesture in backGestures { gesture.isEnabled = false }
        showWebStatus(failed: false)
        web.stopLoading()
        activeNavigation = web.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData))
        recordWebEvent("started", reason)
        if foreground { watchWebContent(seconds: 8, reason: "start-timeout") }
    }

    private func recoverWebContent(_ reason: String, error: Error? = nil) {
        webCheck?.cancel()
        ready = false
        activeNavigation = nil
        reloadReason = reason
        recordWebEvent("failed", reason, error as NSError?)
        guard foreground else { return }
        retryWebContent(reason)
    }

    private func retryWebContent(_ reason: String) {
        guard retryCount < 2 else { showWebStatus(failed: true); return }
        guard webRetry == nil else { return }
        showWebStatus(failed: false)
        webRetry = Task { [weak self] in
            // Give WebKit time to restart its processes after returning to the foreground.
            try? await Task.sleep(for: .milliseconds(self?.retryCount == 0 ? 300 : 1_000))
            guard !Task.isCancelled, let self, self.foreground else { return }
            self.webRetry = nil
            self.retryCount += 1
            if reason == "renderer-terminated" || self.retryCount == 2 {
                self.installWebView()
                self.recordWebEvent("started", "renderer-recreated")
            }
            self.loadWebContent(reason)
        }
    }

    private func showWebStatus(failed: Bool) {
        if webStatus == nil {
            let label = UILabel()
            label.textAlignment = .center
            label.numberOfLines = 0
            let spinner = UIActivityIndicatorView(style: .medium)
            let button = UIButton(configuration: .borderedProminent())
            button.setTitle(webStatusText("重试", "重試", "Retry", "再試行", "다시 시도"), for: .normal)
            button.addAction(UIAction { [weak self] _ in
                guard let self else { return }
                self.retryCount = 0
                self.installWebView()
                self.loadWebContent("manual-retry")
            }, for: .touchUpInside)
            let status = UIStackView(arrangedSubviews: [spinner, label, button])
            status.axis = .vertical
            status.alignment = .center
            status.spacing = 16
            status.translatesAutoresizingMaskIntoConstraints = false
            let backdrop = UIView(frame: view.bounds)
            backdrop.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            backdrop.backgroundColor = .systemBackground
            backdrop.addSubview(status)
            view.addSubview(backdrop)
            NSLayoutConstraint.activate([status.centerXAnchor.constraint(equalTo: backdrop.centerXAnchor),
                                         status.centerYAnchor.constraint(equalTo: backdrop.centerYAnchor),
                                         status.widthAnchor.constraint(lessThanOrEqualTo: backdrop.widthAnchor, constant: -48)])
            webStatus = backdrop
            webStatusLabel = label
            webRetryButton = button
            webSpinner = spinner
        }
        webStatus?.isHidden = false
        web.accessibilityElementsHidden = true
        webRetryButton?.isHidden = !failed
        webStatusLabel?.text = failed
            ? webStatusText("页面暂时无法打开", "頁面暫時無法開啟", "Unable to open the page", "ページを開けません", "페이지를 열 수 없습니다")
            : webStatusText("正在打开收藏室…", "正在開啟收藏室…", "Opening your collection…", "コレクションを開いています…", "컬렉션을 여는 중…")
        if failed { webSpinner?.stopAnimating() } else { webSpinner?.startAnimating() }
    }

    private func webStatusText(_ simplified: String, _ traditional: String, _ english: String, _ japanese: String, _ korean: String) -> String {
        let language = Locale.preferredLanguages.first ?? "en"
        if language.hasPrefix("zh-Hant") { return traditional }
        if language.hasPrefix("zh") { return simplified }
        if language.hasPrefix("ja") { return japanese }
        if language.hasPrefix("ko") { return korean }
        return english
    }

    private func recordWebEvent(_ result: String, _ phase: String, _ error: NSError? = nil) {
        let now = Date().timeIntervalSince1970
        let defaults = UserDefaults.standard
        var entries = (defaults.array(forKey: Self.webLogKey) as? [[String: Any]] ?? []).filter {
            ($0["time"] as? TimeInterval ?? 0) >= now - Self.logLifetime
        }
        var event: [String: Any] = ["time": now, "event": "app.web-content", "result": result, "phase": phase, "mode": "ios"]
        if let error {
            event["errorDomain"] = error.domain
            event["errorCode"] = error.code
            if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
                event["underlyingErrorDomain"] = underlying.domain
                event["underlyingErrorCode"] = underlying.code
            }
        }
        entries.append(event)
        defaults.set(Array(entries.suffix(80)), forKey: Self.webLogKey)
        Self.webLogger.info("Web content \(result, privacy: .public): \(phase, privacy: .public)")
    }

    private func withWebDiagnostics(_ json: String) -> String {
        guard var report = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any],
              var events = report["events"] as? [[String: Any]] else { return json }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let minimum = Date().timeIntervalSince1970 - Self.logLifetime
        for var entry in UserDefaults.standard.array(forKey: Self.webLogKey) as? [[String: Any]] ?? [] {
            guard let time = entry["time"] as? TimeInterval, time >= minimum else { continue }
            entry["time"] = formatter.string(from: Date(timeIntervalSince1970: time))
            events.append(entry)
        }
        report["events"] = events.sorted { ($0["time"] as? String ?? "") < ($1["time"] as? String ?? "") }
        report["build"] = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion")
        guard let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) else { return json }
        return String(decoding: data, as: UTF8.self)
    }

    @objc private func edgeBack(_ pan: UIScreenEdgePanGestureRecognizer) {
        guard pan.state == .ended else { return }
        let direction: CGFloat = pan.edges == .left ? 1 : -1
        let distance = pan.translation(in: web).x * direction
        let speed = pan.velocity(in: web).x * direction
        if distance >= 48 || (distance >= 22 && speed > 450) { callback("vaultBack") }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let visible = view.keyboardLayoutGuide.layoutFrame.minY < view.safeAreaLayoutGuide.layoutFrame.maxY - 1
        guard keyboardVisible != visible else { return }
        keyboardVisible = visible
        updateKeyboardVisibility()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        updateKeyboardVisibility()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if navigation === activeNavigation, (error as NSError).code != NSURLErrorCancelled {
            recoverWebContent("navigation-provisional", error: error)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if navigation === activeNavigation, (error as NSError).code != NSURLErrorCancelled {
            recoverWebContent("navigation-failed", error: error)
        }
    }

    private func updateKeyboardVisibility() {
        web?.evaluateJavaScript("document.documentElement.toggleAttribute('data-ime', \(keyboardVisible))")
    }

    private func trusted(_ frame: WKFrameInfo) -> Bool {
        let origin = frame.securityOrigin
        return frame.isMainFrame && origin.protocol == "http" && origin.host == "127.0.0.1" && origin.port == port
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        let local = url.scheme == "http" && url.host == "127.0.0.1" && url.port == port
        let blankFrame = ["about:blank", "about:srcdoc"].contains(url.absoluteString) && action.targetFrame?.isMainFrame == false
        if local || blankFrame { decisionHandler(.allow); return }
        if action.navigationType == .linkActivated { openExternal(url) }
        decisionHandler(.cancel)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.webView === web, trusted(message.frameInfo), let path = message.body as? String, path.utf8.count <= 160,
              ["calendar.html", "locales.json", "releases.json"].contains(path) || path.range(of: Self.bundledArt, options: .regularExpression) != nil else {
            replyHandler(nil, "Unavailable bundle asset")
            return
        }
        let url = site.appendingPathComponent(path)
        assetsQueue.async {
            let value: String?
            if !path.hasSuffix(".webp") {
                value = try? String(contentsOf: url, encoding: .utf8)
            } else {
                value = (try? Data(contentsOf: url))?.base64EncodedString()
            }
            DispatchQueue.main.async { replyHandler(value, value == nil ? "Missing bundle asset" : nil) }
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        guard webView === web, trusted(frame) else { completionHandler(nil); return }
        let library = dataFolder.appendingPathComponent("library.json")
        var result: String?
        switch prompt {
        case "NSVault.version":
            result = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        case "NSVault.read":
            if !files.fileExists(atPath: library.path) { result = "" }
            else { result = (try? String(contentsOf: library, encoding: .utf8)) ?? "invalid" }
        case "NSVault.write":
            if let text = defaultText, (try? text.write(to: library, atomically: true, encoding: .utf8)) != nil { result = "ok" }
        case "NSVault.sound":
            if let cue = defaultText, Self.cues.contains(cue),
               let data = try? Data(contentsOf: dataFolder.appendingPathComponent(cue)),
               let mime = UserDefaults.standard.string(forKey: cue) {
                result = "data:\(mime);base64," + data.base64EncodedString()
            }
        default: break
        }
        completionHandler(result)
    }

    private func callback(_ name: String, _ value: String = "") {
        web.callAsyncJavaScript("return window[callbackName]?.(value)", arguments: ["callbackName": name, "value": value], in: nil, in: .page) { _ in }
    }

    func openEntry(_ url: URL) {
        guard url.scheme == "nsvault", (url.host == "collection" && url.path == "/add") ||
                (url.host == "sync" && url.path == "/pair") else { return }
        if ready { callback("receiveEntryLink", url.absoluteString) } else { pendingEntry = url }
    }

    private func openExternal(_ url: URL) {
        guard url.scheme == "https", let host = url.host, !host.isEmpty else { return }
        UIApplication.shared.open(url)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.webView === web, trusted(message.frameInfo), let data = message.body as? [String: String],
              let op = data["op"], let value = data["value"] else { return }
        switch op {
        case "pickMedia":
            if let pick = try? JSONDecoder().decode(MediaPick.self, from: Data(value.utf8)) { showMediaPicker(pick) }
        case "backAvailable":
            for gesture in backGestures { gesture.isEnabled = value == "true" }
        case "sync":
            queue.async { [weak self] in
                guard let self else { return }
                let interfaces = self.lanPaths.map(\.currentPath).filter { $0.status == .satisfied }
                    .flatMap(\.availableInterfaces).filter { $0.type == .wifi || $0.type == .wiredEthernet }
                    .map(\.name).joined(separator: ",")
                guard let buffer = VaultRequest(value, interfaces) else { return }
                let reply = String(cString: buffer)
                free(buffer)
                DispatchQueue.main.async { self.callback("vaultSyncReply", reply) }
            }
        case "ready":
            guard !ready, reloadReason == nil else { return }
            ready = true
            reloadReason = nil
            webCheck?.cancel()
            webStatus?.isHidden = true
            webSpinner?.stopAnimating()
            web.accessibilityElementsHidden = false
            recordWebEvent("ok", retryCount > 0 ? "recovered" : "ready")
            retryCount = 0
            if let url = pendingEntry { pendingEntry = nil; openEntry(url) }
        case "appearance":
            dark = value == "dark"
            view.backgroundColor = dark ? UIColor(white: 0.12, alpha: 1) : UIColor(white: 0.98, alpha: 1)
            setNeedsStatusBarAppearanceUpdate()
        case "openSource":
            if let url = URL(string: value) { openExternal(url) }
        case "export", "exportDiagnostics":
            do {
                let dir = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try files.createDirectory(at: dir, withIntermediateDirectories: true)
                let file = dir.appendingPathComponent(op == "exportDiagnostics" ? "NSVault-diagnostics.json" : "NSVault-backup.json")
                let contents = op == "exportDiagnostics" ? withWebDiagnostics(value) : value
                try contents.write(to: file, atomically: true, encoding: .utf8)
                exportURL = file
                showPicker(UIDocumentPickerViewController(forExporting: [file], asCopy: true))
            } catch { callback("backupNotice", op == "exportDiagnostics" ? "无法导出诊断日志" : "读写备份失败") }
        case "import":
            soundCue = nil
            showPicker(UIDocumentPickerViewController(forOpeningContentTypes: [.json, .plainText], asCopy: true))
        case "chooseSound":
            guard Self.cues.contains(value) else { return }
            soundCue = value
            showPicker(UIDocumentPickerViewController(forOpeningContentTypes: [.audio], asCopy: true))
        case "resetSounds":
            for cue in Self.cues {
                try? files.removeItem(at: dataFolder.appendingPathComponent(cue))
                UserDefaults.standard.removeObject(forKey: cue)
            }
            callback("soundChanged")
        default: break
        }
    }

    private func showPicker(_ picker: UIDocumentPickerViewController) {
        picker.delegate = self
        present(picker, animated: true)
    }

    private func showMediaPicker(_ pick: MediaPick) {
        guard mediaPick == nil, presentedViewController == nil else {
            mediaEvent(pick, ["finished": true, "failed": true]); return
        }
        let controller: UIViewController
        switch pick.source {
        case "photos":
            var configuration = PHPickerConfiguration()
            configuration.filter = pick.cover ? .images : .any(of: [.images, .videos])
            configuration.selectionLimit = pick.cover ? 1 : 0
            configuration.preferredAssetRepresentationMode = .current
            let picker = PHPickerViewController(configuration: configuration)
            picker.delegate = self
            controller = picker
        case "files":
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: pick.cover ? [.image] : [.image, .movie], asCopy: false)
            picker.allowsMultipleSelection = !pick.cover
            picker.delegate = self
            controller = picker
        case "camera":
            guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
                mediaEvent(pick, ["finished": true, "failed": true]); return
            }
            let picker = UIImagePickerController()
            picker.sourceType = .camera
            picker.mediaTypes = pick.cover ? [UTType.image.identifier] : [UTType.image.identifier, UTType.movie.identifier]
            picker.delegate = self
            controller = picker
        default:
            mediaEvent(pick, ["finished": true, "failed": true]); return
        }
        mediaPick = pick
        controller.presentationController?.delegate = self
        present(controller, animated: true)
    }

    private func mediaEvent(_ pick: MediaPick, _ values: [String: Any]) {
        var data = values
        data["id"] = pick.id
        if let bytes = try? JSONSerialization.data(withJSONObject: data) {
            callback("vaultMediaEvent", String(decoding: bytes, as: UTF8.self))
        }
    }
    private func finishMedia(_ pick: MediaPick, result: [String: Any] = [:]) {
        guard mediaPick?.id == pick.id else { return }
        mediaPick = nil
        mediaEvent(pick, result.merging(["finished": true]) { _, new in new })
    }

    private func importMedia(_ url: URL, pick: MediaPick, hint: UTType? = nil, index: Int, count: Int) -> [String: Any] {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let attributes = try? url.resourceValues(forKeys: [.contentTypeKey, .creationDateKey, .contentModificationDateKey])
        let inferred = UTType(filenameExtension: url.pathExtension)
        let type = [inferred, attributes?.contentType, hint].compactMap { $0 }.first { $0.conforms(to: .image) || $0.conforms(to: .movie) }
        if pick.cover {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 1440
                  ] as CFDictionary),
                  let bytes = UIImage(cgImage: image).jpegData(compressionQuality: 0.9) else { return ["failed": true] }
            return ["cover": bytes.base64EncodedString()]
        }
        guard let mime = type?.preferredMIMEType else { return ["failed": true] }
        let date = attributes?.creationDate ?? attributes?.contentModificationDate ?? Date()
        let report: (Int64, Int64) -> Void = { [weak self] done, total in
            DispatchQueue.main.async {
                self?.mediaEvent(pick, ["done": done, "total": total, "index": index, "count": count, "name": url.lastPathComponent])
            }
        }
        let context = Unmanaged.passRetained(MediaProgress(report))
        defer { context.release() }
        report(0, 0)
        let result = VaultImport(url.path, pick.game, url.lastPathComponent, mime, Int64(date.timeIntervalSince1970 * 1000), { pointer, done, total in
            guard let pointer else { return }
            Unmanaged<MediaProgress>.fromOpaque(pointer).takeUnretainedValue().report(done, total)
        }, context.toOpaque())
        return ["failed": result != 1]
    }
    private final class MediaProgress {
        let report: (Int64, Int64) -> Void
        init(_ report: @escaping (Int64, Int64) -> Void) { self.report = report }
    }

    private func importURLs(_ urls: [URL], for pick: MediaPick) {
        mediaQueue.async {
            var failed = false
            var result: [String: Any] = [:]
            for (index, url) in urls.enumerated() {
                result = self.importMedia(url, pick: pick, index: index, count: urls.count)
                failed = failed || (result["failed"] as? Bool == true)
            }
            result["failed"] = failed
            let outcome = result
            DispatchQueue.main.async { self.finishMedia(pick, result: outcome) }
        }
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let pick = mediaPick else { return }
        guard !results.isEmpty else { finishMedia(pick); return }
        importPhotos(results, index: 0, for: pick, failed: false)
    }
    private func importPhotos(_ results: [PHPickerResult], index: Int, for pick: MediaPick, failed: Bool) {
        let provider = results[index].itemProvider
        let type = UTType(pick.cover || !provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier)
                          ? UTType.image.identifier : UTType.movie.identifier)!
        mediaEvent(pick, ["done": 0, "total": 0, "index": index, "count": results.count])
        provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { [weak self] url, _ in
            guard let self else { return }
            let result = url.map { self.importMedia($0, pick: pick, hint: type, index: index, count: results.count) } ?? ["failed": true]
            let anyFailed = failed || (result["failed"] as? Bool == true)
            DispatchQueue.main.async {
                if index + 1 < results.count { self.importPhotos(results, index: index + 1, for: pick, failed: anyFailed) }
                else { self.finishMedia(pick, result: result.merging(["failed": anyFailed]) { _, new in new }) }
            }
        }
    }
    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
        if let pick = mediaPick { finishMedia(pick) }
    }
    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        picker.dismiss(animated: true)
        guard let pick = mediaPick else { return }
        if let url = info[.mediaURL] as? URL { importURLs([url], for: pick); return }
        if let bytes = (info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.92) {
            let url = files.temporaryDirectory.appendingPathComponent("Photo-(UUID().uuidString).jpg")
            mediaQueue.async {
                defer { try? self.files.removeItem(at: url) }
                let result: [String: Any]
                do {
                    try bytes.write(to: url)
                    result = self.importMedia(url, pick: pick, index: 0, count: 1)
                } catch { result = ["failed": true] }
                DispatchQueue.main.async { self.finishMedia(pick, result: result) }
            }
        } else { finishMedia(pick, result: ["failed": true]) }
    }
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        if let pick = mediaPick { finishMedia(pick) }
    }
    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        if let pick = mediaPick { finishMedia(pick) }
        else { finishPicker() }
    }

    private func finishPicker() {
        if let file = exportURL { try? files.removeItem(at: file.deletingLastPathComponent()) }
        exportURL = nil
        soundCue = nil
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        if let pick = mediaPick { importURLs(urls, for: pick); return }
        defer { finishPicker() }
        guard exportURL == nil, let url = urls.first else { return }
        do {
            if let cue = soundCue {
                try Data(contentsOf: url).write(to: dataFolder.appendingPathComponent(cue), options: .atomic)
                UserDefaults.standard.set(UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "audio/mpeg", forKey: cue)
                callback("soundChanged")
            } else {
                callback("receiveBackup", try String(contentsOf: url, encoding: .utf8))
            }
        } catch { callback("backupNotice", error.localizedDescription) }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === web else { return }
        recoverWebContent("renderer-terminated")
    }
}
