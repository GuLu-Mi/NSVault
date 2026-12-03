import AppKit
import CoreText

enum CardRegion: String, Codable, CaseIterable {
  case japan = "JPN", america = "USA", europe = "EUR"
  case hongKong = "HK", taiwan = "TW", korea = "KOR", asia = "ASI", australia = "AUS", china = "CHN"

  var name: String {
    switch self {
    case .japan: return "日版"
    case .america: return "美版"
    case .europe: return "欧版"
    case .hongKong: return "港版"
    case .taiwan: return "台版"
    case .korea: return "韩版"
    case .asia: return "亚洲版"
    case .australia: return "澳版"
    case .china: return "国行"
    }
  }

  var market: String { self == .hongKong || self == .taiwan ? "CHT" : rawValue }
  var displayName: String { name }

}

enum CardFormat: String, Decodable {
  case original, switch2, enhanced, gameKey, varies

  var name: String {
    switch self {
    case .original, .switch2: return "实体游戏卡"
    case .enhanced: return "实体游戏卡（含二代升级内容）"
    case .gameKey: return "游戏钥匙卡"
    case .varies: return "卡带类型因发行版而异"
    }
  }

  func printedCode(product: String, region: CardRegion?) -> String {
    let market = region?.market ?? "XXX"
    let revision = product == "XXXXX" ? "X" : "0"
    switch self {
    case .original: return "LA-H-\(product)-\(market)"
    case .switch2: return "LB-\(product)-\(market)-\(revision)"
    case .enhanced: return "LN-\(product)-\(market)-\(revision)"
    case .varies: return "LX-XXXXX-\(market)-X"
    case .gameKey: return "LP-\(product)-\(market)-\(revision)"
    }
  }
}

struct RegionalPresentation: Decodable {
  let cover: String?
  let package: String?
}

struct CardEdition {
  let cover: String
  let format: CardFormat

  var releases: [String: [Pressing]] = [:]
  var presentation: [String: RegionalPresentation] = [:]

  func regionalPresentation(for region: CardRegion?) -> RegionalPresentation? {
    region.flatMap { presentation[$0.market] }
  }

  func cover(for region: CardRegion?) -> String {
    regionalPresentation(for: region)?.cover ?? cover
  }

  func hasFanCover(for region: CardRegion?) -> Bool {
    let cover = cover(for: region)
    if cover.hasPrefix("c1-") || cover.hasPrefix("c2-") {
      return Bundle.main.url(forResource: cover, withExtension: "webp", subdirectory: "Catalog/fan-art") != nil
    }
    return Bundle.main.url(forResource: "parody-" + cover, withExtension: "webp") != nil
  }

  func pressings(for region: CardRegion?) -> [Pressing] {
    guard let region else { return [] }
    return releases[region.market] ?? []
  }

  func type(for region: CardRegion?, code: String? = nil) -> CardFormat {
    let records = pressings(for: region)
    if let code {
      if let match = records.first(where: { $0.code == code }) { return match.format }
      if format == .original { return .original }
      if code.hasPrefix("LP-") { return .gameKey }
      if code.hasPrefix("LN-") { return .enhanced }
      if code.hasPrefix("LB-") { return .switch2 }
    }
    let formats = Set(records.map(\.format))
    return formats.count == 1 ? formats.first! : format
  }

  func label(for region: CardRegion?) -> String {
    let codes = Set(pressings(for: region).compactMap(\.code))
    if codes.count == 1 { return codes.first! }
    return type(for: region).printedCode(product: "XXXXX", region: region)
  }

}

enum CoverLayout: String, CaseIterable {
  case fullBleed, overlay

  var title: String { self == .fullBleed ? "平铺" : "蒙层" }
}

struct CardArtwork: Hashable {
  let resource: String
  let number: String
  var layout: CoverLayout = .overlay

  var caption: FanCaption?
  var fallbackTitle = ""

  private static let contentBounds: [String: [Int]] = {
    guard let url = Bundle.main.url(forResource: "content-bounds", withExtension: "json", subdirectory: "Catalog"),
          let data = try? Data(contentsOf: url),
          let bounds = try? JSONDecoder().decode([String: [Int]].self, from: data)
    else { return [:] }
    return bounds
  }()

  private static let cache: NSCache<NSString, NSImage> = {
    let images = NSCache<NSString, NSImage>()
    images.totalCostLimit = 96 * 1024 * 1024
    return images
  }()

  private var textLabel: NSImage {
    let size = NSSize(width: 336, height: 496)
    return NSImage(size: size, flipped: false) { bounds in
      let shell = number.hasPrefix("LA-") ? NSColor.darkGray : NSColor.systemRed
      shell.setFill()
      NSBezierPath(roundedRect: bounds, xRadius: 24, yRadius: 24).fill()
      NSColor(calibratedRed: 0.11, green: 0.19, blue: 0.23, alpha: 1).setFill()
      NSBezierPath(roundedRect: bounds.insetBy(dx: 16, dy: 32), xRadius: 14, yRadius: 14).fill()
      (fallbackTitle as NSString).draw(in: NSRect(x: 32, y: 94, width: 272, height: 228),
        withAttributes: [.font: NSFont.systemFont(ofSize: 33, weight: .semibold), .foregroundColor: NSColor.white])
      (number as NSString).draw(at: NSPoint(x: 32, y: 54),
        withAttributes: [.font: NSFont.monospacedSystemFont(ofSize: 17, weight: .medium), .foregroundColor: NSColor.lightGray])
      return true
    }
  }

  var image: NSImage {
    let parts = [fallbackTitle, resource, number, layout.rawValue, caption?.language.rawValue ?? "", caption?.upper ?? "", caption?.main ?? ""]
    let cacheKey = parts.joined(separator: "\u{1F}") as NSString
    if let image = Self.cache.object(forKey: cacheKey) { return image }
    let parody = resource.hasPrefix("parody-")
    let key = parody ? String(resource.dropFirst(7)) : resource
    let paired = key.hasPrefix("c1-") || key.hasPrefix("c2-")
    let shell = paired ? (key.hasPrefix("c2-") ? "catalog-shell2" : "catalog-shell1") : resource
    let overlayShell = !paired && !parody && layout == .overlay
      ? Bundle.main.url(forResource: "overlay-" + key, withExtension: "webp") : nil
    guard let url = overlayShell ?? Bundle.main.url(forResource: shell, withExtension: "webp"),
          let base = NSImage(contentsOf: url),
          let original = base.cgImage(forProposedRect: nil, context: nil, hints: nil)
    else {
      let image = textLabel
      Self.cache.setObject(image, forKey: cacheKey, cost: 336 * 496 * 4)
      return image
    }
    let w = original.width, h = original.height
    guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                              bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return base }
    ctx.draw(original, in: CGRect(x: 0, y: 0, width: w, height: h))
    if paired {
      let directory = parody ? "Catalog/fan-art" : "Catalog/art"
      if let url = Bundle.main.url(forResource: key, withExtension: "webp", subdirectory: directory),
         let image = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
        // Earlier catalog files hold two 336 × 419 stickers side by side.
        let sticker = image.width == 672 && image.height == 419
          ? image.cropping(to: CGRect(x: 0, y: 0, width: 336, height: 419)) : image
        if let sticker {
          ctx.saveGState()
          ctx.addPath(CGPath(roundedRect: CGRect(x: 48, y: 117, width: 576, height: 804),
                             cornerWidth: 27, cornerHeight: 27, transform: nil))
          ctx.clip()
          ctx.interpolationQuality = .high
          let target = CGRect(x: 48, y: 203, width: 576, height: 718)
          ctx.clip(to: target)
          if layout == .fullBleed, !parody, let edges = Self.contentBounds[key],
             edges.count == 2, edges[0] >= 0, edges[1] <= sticker.height, edges[0] < edges[1],
             let face = sticker.cropping(to: CGRect(x: 0, y: edges[0], width: sticker.width, height: edges[1] - edges[0])) {
            let scale = max(target.width / CGFloat(face.width), target.height / CGFloat(face.height))
            let size = CGSize(width: CGFloat(face.width) * scale, height: CGFloat(face.height) * scale)
            ctx.draw(face, in: CGRect(x: target.midX - size.width / 2, y: target.midY - size.height / 2, width: size.width, height: size.height))
          } else {
            ctx.draw(sticker, in: target)
          }
          ctx.restoreGState()
        }
      }
    }
    caption?.draw(in: ctx)
    let text = NSAttributedString(string: number, attributes: [
      .font: NSFont.monospacedSystemFont(ofSize: 35, weight: .medium),
      .foregroundColor: NSColor(white: 0.94, alpha: 1),
      .kern: 1.2,
    ])
    let line = CTLineCreateWithAttributedString(text)
    let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    // Center the printed code in the sticker's black band (y=789...875 from the top).
    ctx.textPosition = CGPoint(x: CGFloat(w)/2 - ink.midX, y: CGFloat(h) - 832 - ink.midY)
    CTLineDraw(line, ctx)
    guard let cg = ctx.makeImage() else { return base }
    let image = NSImage(cgImage: cg, size: NSSize(width: w, height: h))
    Self.cache.setObject(image, forKey: cacheKey, cost: w*h*4)
    return image
  }
}
