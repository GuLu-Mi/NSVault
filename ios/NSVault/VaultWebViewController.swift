import OSLog
import UIKit
import WebKit

@MainActor
final class VaultWebViewController: UIViewController, WKNavigationDelegate {
    private var web: VaultWeb?
    private var library: LibraryStore?
    private var documents: DocumentCoordinator?
    private var bridge: VaultBridge?
    private var entry: URL?
    private var overlay: UIView?
    private var diagnostic: UILabel?
    private var pendingLink: URL?
    private var lastLink: (URL, Date)?
    private var acceptsLinks = false
    private var foreground = true
    private(set) var webView: WKWebView?
    private static let logger = Logger(subsystem: "app.nsvault.ios", category: "web")

    var systemDark: Bool {
        (view.window?.windowScene?.traitCollection.userInterfaceStyle ?? traitCollection.userInterfaceStyle) == .dark
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        setTheme(UserDefaults.standard.string(forKey: "vault-theme") ?? "system")
        start()
    }

    func setTheme(_ theme: String) {
        overrideUserInterfaceStyle = theme == "dark" ? .dark : theme == "light" ? .light : .unspecified
    }

    func setForeground(_ active: Bool) {
        foreground = active
        bridge?.setForeground(active)
        if active { deliverLink() }
    }

    func receive(_ url: URL) {
        guard let verified = EntryLink(url) else { return }
        if let lastLink, lastLink.0 == verified.url, Date().timeIntervalSince(lastLink.1) < 2 { return }
        lastLink = (verified.url, .now)
        pendingLink = verified.url
        deliverLink()
    }

    func readyForLinks() -> String? {
        acceptsLinks = true
        let pending = pendingLink
        pendingLink = nil
        return pending?.absoluteString
    }

    private func deliverLink() {
        guard acceptsLinks, foreground, let webView, let link = pendingLink else { return }
        pendingLink = nil
        Task {
            do {
                _ = try await webView.callAsyncJavaScript("window.receiveEntryLink(link)",
                                                         arguments: ["link": link.absoluteString],
                                                         in: nil, contentWorld: .page)
            } catch {
                if pendingLink == nil { pendingLink = link }
            }
        }
    }

    private func start() {
        do {
            let manager = FileManager.default
            guard let webRoot = Bundle.main.url(forResource: "Web", withExtension: nil),
                  let support = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
                  let caches = manager.urls(for: .cachesDirectory, in: .userDomainMask).first
            else { throw VaultError("missing-resources") }
            let root = support.appendingPathComponent("NSVault", isDirectory: true)
            let cache = caches.appendingPathComponent("NSVault", isDirectory: true)
            let scratch = manager.temporaryDirectory.appendingPathComponent("NSVault", isDirectory: true)
            try manager.createDirectory(at: root, withIntermediateDirectories: true)
            try manager.createDirectory(at: cache, withIntermediateDirectories: true)
            if manager.fileExists(atPath: scratch.path) { try manager.removeItem(at: scratch) }
            try manager.createDirectory(at: scratch, withIntermediateDirectories: true)

            let web = try VaultWeb(root: webRoot)
            let library = LibraryStore(root: root)
            let documents = DocumentCoordinator(presenter: self, root: root, temporary: scratch, web: web)
            let sync = try? SyncCoordinator(root: root.appendingPathComponent("sync", isDirectory: true),
                                            name: UIDevice.current.model)
            let media = sync.map {
                MediaCoordinator(presenter: self, documents: documents, sync: $0, web: web,
                                 cache: cache, temporary: scratch)
            }
            let defaults = UserDefaults.standard
            let probe = ProcessInfo.processInfo.arguments.contains("--web-probe") || defaults.bool(forKey: "nsvault-web-probe")
            if probe { defaults.set(false, forKey: "nsvault-web-probe") }
            let entry = probe ? web.entry.deletingLastPathComponent().appendingPathComponent("probe.html") : web.entry
            let bridge = VaultBridge(controller: self, library: library, documents: documents,
                                     media: media, sync: sync, entry: entry, probe: probe)
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            config.allowsInlineMediaPlayback = true
            config.mediaTypesRequiringUserActionForPlayback = .all
            config.userContentController.addScriptMessageHandler(bridge, contentWorld: .page, name: "vault")
            let webView = WKWebView(frame: .zero, configuration: config)
            webView.navigationDelegate = self
            webView.scrollView.contentInsetAdjustmentBehavior = .never
            webView.isOpaque = false
            webView.backgroundColor = .systemBackground
            #if DEBUG
            if #available(iOS 16.4, *) { webView.isInspectable = true }
            #endif
            webView.translatesAutoresizingMaskIntoConstraints = false
            self.web = web
            self.library = library
            self.documents = documents
            self.bridge = bridge
            self.entry = entry
            self.webView = webView
            let safe = view.safeAreaLayoutGuide
            view.insertSubview(webView, at: 0)
            let bottom = webView.bottomAnchor.constraint(equalTo: safe.bottomAnchor)
            bottom.priority = .defaultHigh
            NSLayoutConstraint.activate([
                webView.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
                webView.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
                webView.topAnchor.constraint(equalTo: safe.topAnchor),
                webView.bottomAnchor.constraint(lessThanOrEqualTo: view.keyboardLayoutGuide.topAnchor),
                bottom
            ])
            bridge.setForeground(foreground)
            loadEntry()
        } catch {
            Self.logger.error("Could not prepare the NS Vault WebView")
            showFailure("NS Vault couldn’t start.")
        }
    }

    private func loadEntry() {
        overlay?.removeFromSuperview()
        overlay = nil
        diagnostic?.removeFromSuperview()
        diagnostic = nil
        acceptsLinks = false
        if let entry, let webView {
            webView.load(URLRequest(url: entry, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15))
        } else {
            start()
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let entry, let url = action.request.url else { decisionHandler(.cancel); return }
        let sameOrigin = url.scheme == entry.scheme && url.host == entry.host && url.port == entry.port
        if webView === self.webView && sameOrigin {
            if action.targetFrame?.isMainFrame == true && VaultBridge.isEntry(url, entry: entry) {
                decisionHandler(.allow)
                return
            }
            if action.targetFrame?.isMainFrame == false && url == entry.deletingLastPathComponent().appendingPathComponent("calendar.html") {
                decisionHandler(.allow)
                return
            }
        }
        if action.targetFrame?.isMainFrame == false && url.absoluteString == "about:blank" {
            decisionHandler(.allow)
            return
        }
        if action.navigationType == .linkActivated && VaultBridge.externalURL(url) {
            UIApplication.shared.open(url)
        }
        decisionHandler(.cancel)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        acceptsLinks = false
        showFailure("The NS Vault page closed. Reload to open your saved collection.")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { showFailure("NS Vault couldn’t open its local page.") }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { showFailure("NS Vault couldn’t open its local page.") }
    }

    func showProbe(passed: Bool, detail: String) {
        diagnostic?.removeFromSuperview()
        let label = UILabel()
        label.text = passed ? "WKWebView probe passed" : "WKWebView probe failed"
        label.accessibilityIdentifier = "web-probe-result"
        label.accessibilityValue = detail
        label.textAlignment = .center
        label.font = .preferredFont(forTextStyle: .headline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .label
        label.backgroundColor = .secondarySystemBackground
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            label.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            label.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor),
            label.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
        diagnostic = label
    }

    func showRecovery() {
        showOverlay("NS Vault couldn’t read the collection file.", actions: [
            ("Restore previous snapshot", { [weak self] in self?.recover(previous: true) }),
            ("Export damaged file", { [weak self] in self?.shareDamaged() }),
            ("Start an empty collection", { [weak self] in self?.confirmReset() }),
            ("Retry", { [weak self] in self?.loadEntry() })
        ])
    }

    private func recover(previous: Bool) {
        guard let library else { return }
        Task {
            do {
                try await library.recover(usePrevious: previous)
                loadEntry()
            } catch {
                let alert = UIAlertController(title: "Recovery couldn’t finish",
                                              message: "The collection file is still in the app’s data folder.",
                                              preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                present(alert, animated: true)
            }
        }
    }

    private func confirmReset() {
        let alert = UIAlertController(title: "Start an empty collection?",
                                      message: "NS Vault will keep a copy of the damaged file.",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Start empty", style: .destructive) { [weak self] _ in
            self?.recover(previous: false)
        })
        present(alert, animated: true)
    }

    private func shareDamaged() {
        guard let library, let documents else { return }
        Task {
            let file = await library.damagedFile()
            try? await documents.share(file)
        }
    }

    private func showFailure(_ message: String) {
        showOverlay(message, actions: [("Retry", { [weak self] in self?.loadEntry() })])
    }

    private func showOverlay(_ message: String, actions: [(String, () -> Void)]) {
        overlay?.removeFromSuperview()
        let cover = UIView()
        cover.backgroundColor = .systemBackground
        cover.translatesAutoresizingMaskIntoConstraints = false
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        let label = UILabel()
        label.text = message
        label.numberOfLines = 0
        label.textAlignment = .center
        label.font = .preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        stack.addArrangedSubview(label)
        for (title, action) in actions {
            var configuration = UIButton.Configuration.tinted()
            configuration.title = title
            let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
            stack.addArrangedSubview(button)
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        }
        cover.addSubview(stack)
        view.addSubview(cover)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            cover.topAnchor.constraint(equalTo: safe.topAnchor),
            cover.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            cover.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            cover.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            stack.centerXAnchor.constraint(equalTo: cover.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: cover.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: cover.widthAnchor, constant: -40)
        ])
        overlay = cover
        UIAccessibility.post(notification: .screenChanged, argument: label)
    }
}
