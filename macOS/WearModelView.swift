import SwiftUI
import WebKit

struct WearModelView: NSViewRepresentable {
  let id: UUID
  let generation: Int
  let number: String?
  let artwork: CardArtwork
  let title: String
  let level: Int

  private struct BoardSample: Decodable { let front: String }
  private static let greenBoards: Set<String> = {
    guard let url = Bundle.main.url(forResource: "green-pcb", withExtension: "json", subdirectory: "Catalog"),
          let data = try? Data(contentsOf: url),
          let entries = try? JSONDecoder().decode([BoardSample].self, from: data) else { return [] }
    return Set(entries.map(\.front))
  }()

  func makeCoordinator() -> Coordinator { Coordinator() }

  func makeNSView(context: Context) -> WKWebView {
    let web = WKWebView()
    web.underPageBackgroundColor = .clear
    web.setValue(false, forKey: "drawsBackground")
    web.navigationDelegate = context.coordinator
    context.coordinator.load(web)
    return web
  }

  func updateNSView(_ web: WKWebView, context: Context) {
    web.setAccessibilityLabel(title)
    let green = generation == 1 && number.map(Self.greenBoards.contains) == true
    context.coordinator.update(web, card: self, model: green ? "ns1-green" : "ns\(generation)")
  }

  final class Coordinator: NSObject, WKNavigationDelegate {
    private var ready = false
    private var pending: (card: WearModelView, model: String)?
    private var lastArtwork: CardArtwork?
    private var lastModel: String?
    private var lastLevel: Int?
    private var revision = 0
    private var cachedModel: String?
    private var recovering = false

    func load(_ web: WKWebView) {
      guard let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "WearWeb") else { return }
      web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
      ready = false
      lastArtwork = nil
      lastModel = nil
      lastLevel = nil
      cachedModel = nil
      revision += 1
      guard !recovering else { return }
      recovering = true
      load(webView)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
      ready = true
      recovering = false
      guard let pending else { return }
      update(webView, card: pending.card, model: pending.model)
    }

    func update(_ web: WKWebView, card: WearModelView, model: String) {
      pending = (card, model)
      guard ready else { return }

      if lastArtwork == card.artwork && lastModel == model {
        guard lastLevel != card.level else { return }
        lastLevel = card.level
        web.callAsyncJavaScript("window.vaultSetWear(level)", arguments: ["level":card.level], in: nil, in: .page, completionHandler: nil)
        return
      }

      guard let image = card.artwork.image.cgImage(forProposedRect: nil, context: nil, hints: nil),
            let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return }
      var modelData = ""
      if cachedModel != model {
        guard let url = Bundle.main.url(forResource: model, withExtension: "glb", subdirectory: "WearWeb/models"),
              let data = try? Data(contentsOf: url) else { return }
        modelData = data.base64EncodedString()
      }
      let values: [String: Any] = ["id":card.id.uuidString, "generation":card.generation, "wear":card.level]
      revision += 1
      let currentRevision = revision
      lastArtwork = card.artwork
      lastModel = model
      lastLevel = card.level
      web.callAsyncJavaScript("return await window.vaultPresentWear(card, model, modelData, artwork)", arguments: [
        "card":values, "model":model, "modelData":modelData, "artwork":png.base64EncodedString(),
      ], in: nil, in: .page) { [weak self] result in
        guard let self, currentRevision == self.revision else { return }
        switch result {
        case .success: self.cachedModel = model
        case .failure: self.lastArtwork = nil
        }
      }
    }
  }
}
