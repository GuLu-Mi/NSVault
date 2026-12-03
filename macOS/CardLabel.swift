import AppKit
import CoreText
import ImageIO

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
  var catalogCover: String?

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

  // Coordinates in the 672 × 992 cartridge artwork, measured from the lower left.
  private static let stickerFrame = CGRect(x: 48, y: 203, width: 576, height: 718)

  static func thumbnail(at url: URL, longestSide: Int) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(source, 0, [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: longestSide
    ] as CFDictionary)
  }

  /// Timeline tiles display the sticker alone. Catalog illustrations are already cropped;
  /// the original hand-drawn set ships with the whole shell around the same sticker frame.
  func fanStickerThumbnail() -> NSImage? {
    guard let caption, resource.hasPrefix("parody-") else { return nil }
    let key = String(resource.dropFirst(7))
    let standalone = key.hasPrefix("c1-") || key.hasPrefix("c2-")
    let url = standalone
      ? Bundle.main.url(forResource: key, withExtension: "webp", subdirectory: "Catalog/fan-art")
      : Bundle.main.url(forResource: resource, withExtension: "webp")
    let width = 144, height = 180
    guard let url, let image = Self.thumbnail(at: url, longestSide: standalone ? height : 250),
          let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    let sticker = Self.stickerFrame
    ctx.scaleBy(x: CGFloat(width) / sticker.width, y: CGFloat(height) / sticker.height)
    ctx.translateBy(x: -sticker.minX, y: -sticker.minY)
    ctx.interpolationQuality = .high
    ctx.draw(image, in: standalone ? sticker : CGRect(x: 0, y: 0, width: 672, height: 992))
    caption.draw(in: ctx)
    guard let face = ctx.makeImage() else { return nil }
    return NSImage(cgImage: face, size: .zero)
  }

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

  private static let thumbnails: NSCache<NSString, NSImage> = {
    let cache = NSCache<NSString, NSImage>()
    cache.totalCostLimit = 12 * 1024 * 1024
    return cache
  }()
  var cacheKey: NSString {
    let parts = [fallbackTitle, resource, number, layout.rawValue, caption?.language.rawValue ?? "", caption?.upper ?? "", caption?.main ?? ""]
    return parts.joined(separator: "\u{1F}") as NSString
  }

  private func renderKey(shelf: Bool) -> NSString {
    shelf ? cacheKey.appending("/shelf") as NSString : cacheKey
  }

  func cachedImage(thumbnail: Bool, shelf: Bool = false) -> NSImage? {
    (thumbnail ? Self.thumbnails : Self.cache).object(forKey: renderKey(shelf: shelf))
  }

  var image: NSImage { render(thumbnail: false) }

  private struct Bitmap {
    let pixels: CGImage
    let width, height: Int

    init?(url: URL, maxPixels: Int?) {
      guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let metadata = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = metadata[kCGImagePropertyPixelWidth] as? Int,
            let height = metadata[kCGImagePropertyPixelHeight] as? Int else { return nil }
      let image: CGImage?
      if let maxPixels {
        image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceShouldCacheImmediately: true,
          kCGImageSourceThumbnailMaxPixelSize: maxPixels
        ] as CFDictionary)
      } else {
        image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
      }
      guard let image else { return nil }
      self.width = width
      self.height = height
      self.pixels = image
    }
  }

  private static func shell(_ name: String, thumbnail: Bool) -> Bitmap? {
    Bundle.main.url(forResource: name, withExtension: "webp").flatMap { Bitmap(url: $0, maxPixels: thumbnail ? 150 : nil) }
  }
  private static let smallShells = ["catalog-shell1": shell("catalog-shell1", thumbnail: true),
                                    "catalog-shell2": shell("catalog-shell2", thumbnail: true)]
  private static let largeShells = ["catalog-shell1": shell("catalog-shell1", thumbnail: false),
                                    "catalog-shell2": shell("catalog-shell2", thumbnail: false)]

  func render(thumbnail: Bool, shelf: Bool = false) -> NSImage {
    let cache = thumbnail ? Self.thumbnails : Self.cache
    let keyForCache = renderKey(shelf: shelf)
    if let image = cache.object(forKey: keyForCache) { return image }
    let parody = resource.hasPrefix("parody-")
    let key = parody ? String(resource.dropFirst(7)) : resource
    let paired = key.hasPrefix("c1-") || key.hasPrefix("c2-")
    let shell = paired ? (key.hasPrefix("c2-") ? "catalog-shell2" : "catalog-shell1") : resource
    let overlayShell = !paired && !parody && layout == .overlay
      ? Bundle.main.url(forResource: "overlay-" + key, withExtension: "webp") : nil
    let bitmap: Bitmap?
    if paired {
      bitmap = (thumbnail ? Self.smallShells : Self.largeShells)[shell] ?? nil
    } else {
      let url = overlayShell ?? Bundle.main.url(forResource: shell, withExtension: "webp")
      bitmap = url.flatMap { Bitmap(url: $0, maxPixels: thumbnail ? 150 : nil) }
    }
    guard let base = bitmap else {
      let image = textLabel
      cache.setObject(image, forKey: keyForCache, cost: 336 * 496 * 4)
      return image
    }
    let w = base.width, h = base.height
    // The tallest shelf card is 330 points. Keep two physical pixels per point plus a margin for tilt.
    let outputScale = thumbnail ? 0.125 : (shelf ? min(1, 704 / CGFloat(h)) : 1)
    let outputWidth = max(1, Int((CGFloat(w) * outputScale).rounded()))
    let outputHeight = max(1, Int((CGFloat(h) * outputScale).rounded()))
    guard let ctx = CGContext(data: nil, width: outputWidth, height: outputHeight, bitsPerComponent: 8,
                              bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return NSImage(cgImage: base.pixels, size: .zero) }
    ctx.scaleBy(x: CGFloat(outputWidth) / CGFloat(w), y: CGFloat(outputHeight) / CGFloat(h))
    ctx.draw(base.pixels, in: CGRect(x: 0, y: 0, width: w, height: h))
    if paired {
      let directory = parody ? "Catalog/fan-art" : "Catalog/art"
      if let url = Bundle.main.url(forResource: key, withExtension: "webp", subdirectory: directory),
         let source = Bitmap(url: url, maxPixels: thumbnail ? 256 : nil) {
        let image = source.pixels
        // Earlier catalog files hold two 336 × 419 stickers side by side.
        let sticker = source.width == 672 && source.height == 419
          ? image.cropping(to: CGRect(x: 0, y: 0, width: image.width / 2, height: image.height)) : image
        if let sticker {
          ctx.saveGState()
          ctx.addPath(CGPath(roundedRect: CGRect(x: 48, y: 117, width: 576, height: 804),
                             cornerWidth: 27, cornerHeight: 27, transform: nil))
          ctx.clip()
          ctx.interpolationQuality = .high
          let target = Self.stickerFrame
          ctx.clip(to: target)
          let pixelScale = CGFloat(sticker.height) / CGFloat(source.height)
          if layout == .fullBleed, !parody, let edges = Self.contentBounds[key],
             edges.count == 2, edges[0] >= 0, edges[1] <= source.height, edges[0] < edges[1],
             let face = sticker.cropping(to: CGRect(x: 0, y: CGFloat(edges[0]) * pixelScale, width: CGFloat(sticker.width), height: CGFloat(edges[1] - edges[0]) * pixelScale)) {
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
    guard let cg = ctx.makeImage() else { return NSImage(cgImage: base.pixels, size: .zero) }
    let image = NSImage(cgImage: cg, size: NSSize(width: outputWidth, height: outputHeight))
    cache.setObject(image, forKey: keyForCache, cost: outputWidth*outputHeight*4)
    return image
  }
}
