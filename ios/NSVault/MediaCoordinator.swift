import AVKit
import CryptoKit
import PhotosUI
import UIKit
import UniformTypeIdentifiers

@MainActor
final class MediaCoordinator: NSObject, PHPickerViewControllerDelegate, UIAdaptivePresentationControllerDelegate {
    private weak var presenter: UIViewController?
    private let documents: DocumentCoordinator
    private let sync: SyncCoordinator
    private let web: VaultWeb
    private let cache: URL
    private let temporary: URL
    private let staging: URL
    private var photos: CheckedContinuation<[PHPickerResult], Error>?
    private var importing = false

    init(presenter: UIViewController, documents: DocumentCoordinator, sync: SyncCoordinator,
         web: VaultWeb, cache: URL, temporary: URL) {
        self.presenter = presenter
        self.documents = documents
        self.sync = sync
        self.web = web
        self.cache = cache
        self.temporary = temporary
        self.staging = sync.root.appendingPathComponent("staging", isDirectory: true)
        super.init()
        // Imports from a terminated process have no picker session to resume.
        if let leftovers = try? FileManager.default.contentsOfDirectory(at: staging, includingPropertiesForKeys: nil) {
            for leftover in leftovers { try? FileManager.default.removeItem(at: leftover) }
        }
    }

    func pick(game: String, source: String) async throws -> [String: Any] {
        guard !importing else { throw VaultError("busy") }
        importing = true
        defer { importing = false }
        let game = try Self.gameKey(game)
        var added = 0
        switch source {
        case "files":
            let files = try await documents.pick(types: [.image, .movie], multiple: true, destination: staging)
            defer { for file in files { try? FileManager.default.removeItem(at: file.file) } }
            for file in files {
                try await importFile(file, game: game)
                added += 1
            }
        case "photos":
            let results = try await pickPhotos()
            for result in results {
                let file = try await photoFile(result.itemProvider)
                defer { try? FileManager.default.removeItem(at: file.file) }
                try await importFile(file, game: game)
                added += 1
            }
        default:
            throw VaultError("invalid")
        }
        return ["added": added]
    }

    func list(game: String) async throws -> [[String: Any]] {
        let game = try Self.gameKey(game)
        let response = try await album(["Op": "list", "Game": game])
        return (response["Items"] as? [[String: Any]] ?? []).compactMap { item in
            guard let id = item["Hash"] as? String,
                  let name = item["Name"] as? String,
                  let mime = item["Mime"] as? String,
                  let date = item["Date"] as? NSNumber else { return nil }
            return ["id": id, "kind": mime.hasPrefix("video/") ? "video" : "image", "name": name, "date": date]
        }
    }

    func thumbnail(game: String, id: String) async throws -> String {
        let (file, mime, _) = try await original(game: game, id: id)
        let cached = cache.appendingPathComponent("album-\(id).jpg")
        if !FileManager.default.fileExists(atPath: cached.path) {
            let image: UIImage?
            if mime.hasPrefix("video/") {
                let directory = try DocumentCoordinator.makeFolder(inside: temporary)
                defer { try? FileManager.default.removeItem(at: directory) }
                let playable = try Self.link(file, to: directory, name: "video", mime: mime)
                let generator = AVAssetImageGenerator(asset: AVURLAsset(url: playable))
                generator.appliesPreferredTrackTransform = true
                generator.maximumSize = CGSize(width: 360, height: 360)
                let frame = try await generator.image(at: .zero)
                image = UIImage(cgImage: frame.image)
            } else {
                image = DocumentCoordinator.image(file, size: 360)
            }
            guard let jpeg = image?.jpegData(compressionQuality: 0.8) else {
                throw VaultError("preview-unavailable")
            }
            try jpeg.write(to: cached, options: .atomic)
        }
        return try web.fileURL(cached)
    }

    func preview(game: String, id: String) async throws {
        let (file, mime, name) = try await original(game: game, id: id)
        guard let presenter, presenter.presentedViewController == nil else { throw VaultError("busy") }
        let directory = try DocumentCoordinator.makeFolder(inside: temporary)
        do {
            let copy = try Self.link(file, to: directory, name: name, mime: mime)
            let controller = NativeMediaPreview(file: copy, mime: mime, name: name, directory: directory)
            presenter.present(UINavigationController(rootViewController: controller), animated: true)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    func share(game: String, id: String) async throws {
        let (file, mime, name) = try await original(game: game, id: id)
        let directory = try DocumentCoordinator.makeFolder(inside: temporary)
        defer { try? FileManager.default.removeItem(at: directory) }
        try await documents.share(Self.link(file, to: directory, name: name, mime: mime))
    }

    func remove(game: String, id: String) async throws {
        _ = try await album(["Op": "remove", "Item": try itemKey(game, id)])
    }

    private func album(_ request: [String: Any], path: String? = nil) async throws -> [String: Any] {
        var envelope: [String: Any] = ["Op": "album", "Media": request]
        if let path { envelope["Path"] = path }
        let result = try await sync.call(envelope)
        return result["Media"] as? [String: Any] ?? [:]
    }

    private func importFile(_ file: PickedDocument, game: String) async throws {
        let mime = try Self.mime(file)
        let name = String(file.name.prefix(120))
        let item: [String: Any] = [
            "Game": game, "Name": name.isEmpty ? "Media" : name, "Mime": mime,
            "Date": Int64(file.date.timeIntervalSince1970 * 1000)
        ]
        _ = try await album(["Op": "importPath", "Item": item], path: file.file.path)
    }

    private func original(game: String, id: String) async throws -> (URL, String, String) {
        let key = try itemKey(game, id)
        let response = try await album(["Op": "list", "Game": key["Game"] ?? ""])
        guard let item = (response["Items"] as? [[String: Any]])?.first(where: { $0["Hash"] as? String == id }),
              let mime = item["Mime"] as? String, let name = item["Name"] as? String,
              let path = try await album(["Op": "path", "Item": key])["Path"] as? String
        else { throw VaultError("invalid-media") }
        let file = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        let directory = sync.root.appendingPathComponent("media", isDirectory: true).resolvingSymlinksInPath()
        guard file.path == directory.appendingPathComponent(id).path,
              try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        else { throw VaultError("invalid-media") }
        return (file, mime, name)
    }

    private func itemKey(_ game: String, _ id: String) throws -> [String: String] {
        guard id.range(of: #"^[a-f0-9]{64}$"#, options: .regularExpression) != nil
        else { throw VaultError("invalid-media") }
        return ["Game": try Self.gameKey(game), "Hash": id]
    }

    static func gameKey(_ game: String) throws -> String {
        guard game.range(of: #"^[A-Za-z0-9-]{1,100}$"#, options: .regularExpression) != nil
        else { throw VaultError("invalid-media") }
        return SHA256.hash(data: Data(game.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func pickPhotos() async throws -> [PHPickerResult] {
        guard let presenter, presenter.presentedViewController == nil, photos == nil else {
            throw VaultError("busy")
        }
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.filter = .any(of: [.images, .videos])
        config.selectionLimit = 0
        config.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        return try await withCheckedThrowingContinuation { continuation in
            photos = continuation
            presenter.present(picker, animated: true)
            picker.presentationController?.delegate = self
        }
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true) { [weak self] in
            self?.finishPhotos(results.isEmpty ? .failure(VaultError("cancelled")) : .success(results))
        }
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        finishPhotos(.failure(VaultError("cancelled")))
    }

    private func finishPhotos(_ result: Result<[PHPickerResult], Error>) {
        let pending = photos
        photos = nil
        pending?.resume(with: result)
    }

    private func photoFile(_ provider: NSItemProvider) async throws -> PickedDocument {
        guard let type = provider.registeredTypeIdentifiers.compactMap({ UTType($0) })
            .first(where: { $0.conforms(to: .image) || $0.conforms(to: .movie) })
        else { throw VaultError("invalid-media") }
        let staging = staging, suggestedName = provider.suggestedName
        return try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, _ in
                continuation.resume(with: Result {
                    guard let url else { throw VaultError("unreadable") }
                    var name = suggestedName ?? url.lastPathComponent
                    if URL(fileURLWithPath: name).pathExtension.isEmpty, let ext = type.preferredFilenameExtension {
                        name += "." + ext
                    }
                    let date = (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .now
                    return try DocumentCoordinator.copy(url, to: staging, name: name, type: type, date: date)
                })
            }
        }
    }

    private static func mime(_ file: PickedDocument) throws -> String {
        let stream = try FileHandle(forReadingFrom: file.file)
        defer { try? stream.close() }
        let bytes = [UInt8](try stream.read(upToCount: 64) ?? Data())
        if bytes.starts(with: [0xff, 0xd8, 0xff]) { return "image/jpeg" }
        if bytes.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) { return "image/png" }
        guard bytes.count >= 12 else { throw VaultError("invalid-media") }
        let box = String(decoding: bytes[4..<8], as: UTF8.self)
        let brand = String(decoding: bytes[8..<12], as: UTF8.self)
        let type = file.type ?? UTType(filenameExtension: file.file.pathExtension)
        if box == "ftyp", ["heic", "heix", "hevc", "hevx", "mif1", "msf1"].contains(brand),
           type?.conforms(to: .movie) != true { return "image/heic" }
        if type?.conforms(to: .movie) == true, ["ftyp", "moov", "mdat", "wide", "free"].contains(box) {
            return type?.conforms(to: .quickTimeMovie) == true || brand == "qt  " ? "video/quicktime" : "video/mp4"
        }
        throw VaultError("invalid-media")
    }

    private static func link(_ source: URL, to directory: URL, name: String, mime: String) throws -> URL {
        let safeName = name.replacingOccurrences(of: #"[^\p{L}\p{N} ._()-]"#, with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let ext = UTType(mimeType: mime)?.preferredFilenameExtension
        var file = directory.appendingPathComponent(safeName.isEmpty ? "Media" : String(safeName.prefix(80)))
        if file.pathExtension.isEmpty, let ext { file.appendPathExtension(ext) }
        // A second name gives AVFoundation and share targets the file type without duplicating the original.
        try FileManager.default.linkItem(at: source, to: file)
        return file
    }
}

@MainActor
private final class NativeMediaPreview: UIViewController {
    private let file: URL
    private let mime: String
    private let directory: URL
    private var playback: AVPlayerViewController?

    init(file: URL, mime: String, name: String, directory: URL) {
        self.file = file
        self.mime = mime
        self.directory = directory
        super.init(nibName: nil, bundle: nil)
        title = name
    }

    required init?(coder: NSCoder) { nil }

    deinit { try? FileManager.default.removeItem(at: directory) }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .action, primaryAction: UIAction { [weak self] _ in
            self?.share()
        })
        if mime.hasPrefix("video/") {
            let controller = AVPlayerViewController()
            controller.player = AVPlayer(url: file)
            addChild(controller)
            embed(controller.view)
            controller.didMove(toParent: self)
            playback = controller
            controller.player?.play()
        } else if let image = DocumentCoordinator.image(file, size: 2400) {
            let imageView = UIImageView(image: image)
            imageView.contentMode = .scaleAspectFit
            imageView.isAccessibilityElement = true
            imageView.accessibilityLabel = title
            embed(imageView)
        } else {
            let message = UILabel()
            message.text = "Preview unavailable. Use Share to open the original."
            message.textAlignment = .center
            message.numberOfLines = 0
            embed(message)
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        playback?.player?.pause()
    }

    private func embed(_ content: UIView) {
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: safe.topAnchor),
            content.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: safe.trailingAnchor)
        ])
    }

    private func share() {
        let activity = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        activity.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
        present(activity, animated: true)
    }
}
