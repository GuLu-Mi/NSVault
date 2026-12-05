import AVFoundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

struct PickedDocument {
    let file: URL
    let name: String
    let type: UTType?
    let date: Date
}

@MainActor
final class DocumentCoordinator: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
    static let soundNames = ["shelf-step", "open-card", "close-card"]
    private weak var presenter: UIViewController?
    private var selection: CheckedContinuation<[URL], Error>?
    private let root: URL
    private let temporary: URL
    private let web: VaultWeb

    init(presenter: UIViewController, root: URL, temporary: URL, web: VaultWeb) {
        self.presenter = presenter
        self.root = root
        self.temporary = temporary
        self.web = web
    }

    func importBackup() async throws -> String {
        let picked = try await pickOne(types: [.json], limit: LibraryStore.maxBytes)
        defer { try? FileManager.default.removeItem(at: picked.file) }
        let data = try Data(contentsOf: picked.file)
        guard let text = String(data: data, encoding: .utf8) else { throw VaultError("invalid-backup") }
        return text
    }

    func exportBackup(_ text: String) async throws {
        let payload = Data(text.utf8)
        guard payload.count <= LibraryStore.maxBytes,
              let object = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any],
              let version = object["version"] as? Int, (1...6).contains(version),
              object["rows"] is [[String: Any]], version < 3 || object["wishes"] is [[String: Any]]
        else { throw VaultError("invalid-backup") }
        let folder = try Self.makeFolder(inside: temporary)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("NSVault-Collection.json")
        try payload.write(to: file, options: .atomic)
        try await share(file)
    }

    func pickCover() async throws -> String {
        let picked = try await pickOne(types: [.image], limit: 30 * 1024 * 1024)
        defer { try? FileManager.default.removeItem(at: picked.file) }
        guard let image = Self.image(picked.file, size: 1800) else { throw VaultError("invalid-cover") }
        let size = CGSize(width: 768, height: 957)
        let rect = CGRect(origin: .zero, size: size)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let cover = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(white: 0.16, alpha: 1).setFill()
            context.fill(rect)
            let scale = max(size.width / image.size.width, size.height / image.size.height)
            let width = image.size.width * scale, height = image.size.height * scale
            image.draw(in: CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2,
                                  width: width, height: height))
        }
        for quality in [CGFloat(0.90), 0.80, 0.70] {
            if let encoded = cover.jpegData(compressionQuality: quality)?.base64EncodedString(),
               encoded.count <= 900_000 {
                return "data:image/jpeg;base64," + encoded
            }
        }
        throw VaultError("invalid-cover")
    }

    func pickSound(_ name: String) async throws -> String {
        guard Self.soundNames.contains(name) else { throw VaultError("invalid") }
        let picked = try await pickOne(types: [.audio], limit: 12 * 1024 * 1024)
        defer { try? FileManager.default.removeItem(at: picked.file) }
        let extensions: Set<String> = ["wav", "mp3", "m4a", "aac", "aiff", "caf"]
        let ext = picked.file.pathExtension.lowercased()
        let asset = AVURLAsset(url: picked.file)
        guard extensions.contains(ext), (try? await asset.load(.isPlayable)) == true,
              let duration = try? await asset.load(.duration), (0...60).contains(duration.seconds)
        else { throw VaultError("invalid-sound") }
        let folder = root.appendingPathComponent("sounds", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent(name + "." + ext)
        try Data(contentsOf: picked.file).write(to: destination, options: .atomic)
        for old in soundFiles(name: name) where old != destination {
            try? FileManager.default.removeItem(at: old)
        }
        return try web.fileURL(destination)
    }

    func sounds() -> [String: String] {
        var result = [String: String]()
        for name in Self.soundNames {
            if let file = soundFiles(name: name).first, let url = try? web.fileURL(file) {
                result[name] = url
            }
        }
        return result
    }

    func resetSounds() throws {
        for name in Self.soundNames {
            for file in soundFiles(name: name) { try FileManager.default.removeItem(at: file) }
        }
    }

    private func soundFiles(name: String) -> [URL] {
        let folder = root.appendingPathComponent("sounds", isDirectory: true)
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.deletingPathExtension().lastPathComponent == name }.sorted { $0.path < $1.path }
    }

    func pick(types: [UTType], multiple: Bool, destination: URL, limit: Int? = nil) async throws -> [PickedDocument] {
        guard let presenter, presenter.presentedViewController == nil, selection == nil else {
            throw VaultError("busy")
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: false)
        picker.delegate = self
        picker.allowsMultipleSelection = multiple
        let urls = try await withCheckedThrowingContinuation { continuation in
            selection = continuation
            presenter.present(picker, animated: true)
            picker.presentationController?.delegate = self
        }
        return try await Task.detached(priority: .userInitiated) {
            var documents: [PickedDocument] = []
            do {
                for url in urls {
                    try Task.checkCancellation()
                    documents.append(try Self.copyProviderFile(url, to: destination, limit: limit))
                }
                return documents
            } catch {
                for document in documents { try? FileManager.default.removeItem(at: document.file) }
                throw error
            }
        }.value
    }

    private func pickOne(types: [UTType], limit: Int) async throws -> PickedDocument {
        guard let result = try await pick(types: types, multiple: false, destination: temporary, limit: limit).first
        else { throw VaultError("cancelled") }
        return result
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        finish(urls.isEmpty ? .failure(VaultError("cancelled")) : .success(urls))
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        finish(.failure(VaultError("cancelled")))
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        finish(.failure(VaultError("cancelled")))
    }

    private func finish(_ result: Result<[URL], Error>) {
        let pending = selection
        selection = nil
        pending?.resume(with: result)
    }

    func share(_ file: URL) async throws {
        guard let presenter, presenter.presentedViewController == nil else { throw VaultError("busy") }
        let controller = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        controller.popoverPresentationController?.sourceView = presenter.view
        controller.popoverPresentationController?.sourceRect = CGRect(x: presenter.view.bounds.midX,
                                                                      y: presenter.view.bounds.midY,
                                                                      width: 1, height: 1)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            controller.completionWithItemsHandler = { _, completed, _, error in
                if let error { continuation.resume(throwing: error) }
                else if completed { continuation.resume() }
                else { continuation.resume(throwing: VaultError("cancelled")) }
            }
            presenter.present(controller, animated: true)
        }
    }

    nonisolated static func makeFolder(inside root: URL) throws -> URL {
        let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    nonisolated private static func copyProviderFile(_ source: URL, to folder: URL, limit: Int?) throws -> PickedDocument {
        let granted = source.startAccessingSecurityScopedResource()
        defer { if granted { source.stopAccessingSecurityScopedResource() } }
        let coordinator = NSFileCoordinator()
        var coordinationError: NSError?
        var result: Result<PickedDocument, Error>?
        coordinator.coordinate(readingItemAt: source, options: [], error: &coordinationError) { url in
            result = Result {
                let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentTypeKey, .creationDateKey])
                guard values.isRegularFile == true, let size = values.fileSize, size > 0 else {
                    throw VaultError("unreadable")
                }
                if let limit, size > limit { throw VaultError("too-large") }
                return try copy(url, to: folder, name: source.lastPathComponent,
                                type: values.contentType, date: values.creationDate ?? .now)
            }
        }
        if coordinationError != nil { throw VaultError("unreadable") }
        guard let result else { throw VaultError("unreadable") }
        return try result.get()
    }

    nonisolated static func copy(_ url: URL, to folder: URL, name: String, type: UTType?, date: Date) throws -> PickedDocument {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let ext = URL(fileURLWithPath: name).pathExtension
        var file = folder.appendingPathComponent(UUID().uuidString)
        if !ext.isEmpty { file.appendPathExtension(ext) }
        do {
            try FileManager.default.copyItem(at: url, to: file)
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw VaultError("copy-failed")
        }
        return PickedDocument(file: file, name: name, type: type, date: date)
    }

    static func image(_ file: URL, size: Int) -> UIImage? {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: size,
            kCGImageSourceShouldCacheImmediately: true
        ] as [CFString: Any]
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        return UIImage(cgImage: image)
    }
}
