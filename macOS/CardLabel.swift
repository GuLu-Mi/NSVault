import AppKit
import CoreText
import ImageIO
import CoreImage

private enum CatalogArtwork {
  private static let aliases: [String:String] = {
    guard let url = Bundle.main.url(forResource: "aliases", withExtension: "json", subdirectory: "Catalog"),
          let data = try? Data(contentsOf: url),
          let map = try? JSONDecoder().decode([String:String].self, from: data) else { return [:] }
    return map
  }()

  static func url(for cover: String, fan: Bool) -> URL? {
    let folder = fan ? "fan-art" : "art"
    let path = folder + "/" + cover + ".webp"
    let canonical = aliases[path] ?? path
    return Bundle.main.url(forResource: canonical, withExtension: nil, subdirectory: "Catalog")
  }
}

enum CardRegion: String, Codable, CaseIterable {
  case japan = "JPN", america = "USA", europe = "EUR"
  case hongKong = "HK", taiwan = "TW", hongKongTaiwan = "CHT", korea = "KOR", asia = "ASI", australia = "AUS", china = "CHN"

  var name: String {
    switch self {
    case .japan: return "日版"
    case .america: return "美版"
    case .europe: return "欧版"
    case .hongKong: return "港版"
    case .taiwan: return "台版"
    case .hongKongTaiwan: return "港台版"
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
  var physicalEditions: [PhysicalEdition] = []

  func regionalPresentation(for region: CardRegion?) -> RegionalPresentation? {
    region.flatMap { presentation[$0.market] }
  }

  func cover(for region: CardRegion?) -> String {
    regionalPresentation(for: region)?.cover ?? cover
  }

  func hasFanCover(for region: CardRegion?) -> Bool {
    let cover = cover(for: region)
    if cover.hasPrefix("c1-") || cover.hasPrefix("c2-") {
      return CatalogArtwork.url(for: cover, fan: true) != nil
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
  var custom: CustomCard?

  // Coordinates in the 672 × 992 cartridge artwork, measured from the lower left.
  private static let stickerFrame = CGRect(x: 48, y: 203, width: 576, height: 718)

  private static let contentBounds: [String: [Int]] = {
    guard let url = Bundle.main.url(forResource: "content-bounds", withExtension: "json", subdirectory: "Catalog"),
          let data = try? Data(contentsOf: url),
          let bounds = try? JSONDecoder().decode([String: [Int]].self, from: data)
    else { return [:] }
    return bounds
  }()

  private static func cropContent(_ image: CGImage, key: String, sourceWidth: Int, sourceHeight: Int) -> CGImage? {
    guard let edges = contentBounds[key] else { return nil }
    let bounds: CGRect
    switch edges.count {
    case 2:
      bounds = CGRect(x: 0, y: edges[0], width: sourceWidth, height: edges[1] - edges[0])
    case 4:
      bounds = CGRect(x: edges[0], y: edges[1], width: edges[2] - edges[0], height: edges[3] - edges[1])
    default:
      return nil
    }
    guard !bounds.isEmpty,
          CGRect(x: 0, y: 0, width: sourceWidth, height: sourceHeight).contains(bounds) else { return nil }
    return image.cropping(to: bounds.applying(CGAffineTransform(
      scaleX: CGFloat(image.width) / CGFloat(sourceWidth), y: CGFloat(image.height) / CGFloat(sourceHeight))))
  }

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

  func cachedImage(thumbnail: Bool) -> NSImage? {
    (thumbnail ? Self.thumbnails : Self.cache).object(forKey: cacheKey)
  }

  var image: NSImage { render(thumbnail: false) }

  private struct Bitmap {
    let pixels: CGImage
    let width, height: Int

    init?(url: URL, maxPixels: Int?) {
      guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
      self.init(source: source, maxPixels: maxPixels)
    }

    init?(source: CGImageSource, maxPixels: Int?) {
      guard let metadata = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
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

  private static let printContext = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])

  private func printImage(_ image: CGImage, thumbnail: Bool) -> CGImage {
    guard !thumbnail, image.width <= 720 else { return image }
    let input = CIImage(cgImage: image)
    let weights: [CGFloat] = [0, -0.10, 0, -0.10, 1.40, -0.10, 0, -0.10, 0]
    let filtered = input.clampedToExtent().applyingFilter("CIConvolutionRGB3X3", parameters: [
      "inputWeights": CIVector(values: weights, count: weights.count)
    ]).cropped(to: input.extent)
    return Self.printContext.createCGImage(filtered, from: input.extent) ?? image
  }

  private func drawCustomCover(_ image: CGImage, in target: CGRect, context: CGContext) {
    let w = CGFloat(image.width), h = CGFloat(image.height)
    let fill = max(target.width / w, target.height / h)
    let fit = min(target.width / w, target.height / h)
    func frame(_ scale: CGFloat) -> CGRect {
      CGRect(x: target.midX - w * scale / 2, y: target.midY - h * scale / 2,
             width: w * scale, height: h * scale)
    }
    if layout == .overlay, fill > fit * 1.005 {
      let input = CIImage(cgImage: image)
      let blurred = input.clampedToExtent().applyingGaussianBlur(sigma: 22 / fill).cropped(to: input.extent)
      if let background = Self.printContext.createCGImage(blurred, from: input.extent) {
        context.draw(background, in: frame(fill))
      }
      context.setFillColor(gray: 0, alpha: 0.32)
      context.fill(target)
    }
    context.draw(image, in: frame(layout == .fullBleed ? fill : fit))
  }

  func render(thumbnail: Bool) -> NSImage {
    let cache = thumbnail ? Self.thumbnails : Self.cache
    let keyForCache = cacheKey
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
    // Sticker, caption and serial coordinates share the 672 × 992 cartridge template.
    let w = 672, h = 992
    let source: Bitmap?
    if paired, let custom {
      source = custom.cover.flatMap { Data(base64Encoded: $0) }
          .flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }
          .flatMap { Bitmap(source: $0, maxPixels: thumbnail ? 256 : 1792) }
    } else if paired {
      source = CatalogArtwork.url(for: key, fan: parody).flatMap { Bitmap(url: $0, maxPixels: thumbnail ? 256 : nil) }
    } else {
      source = nil
    }
    let stickerWidth = source.map { custom == nil && $0.width == 672 && $0.height == 419 ? 336 : $0.width } ?? 0
    let outputScale: CGFloat = thumbnail ? 0.125 : min(2, max(CGFloat(base.width)/CGFloat(w), CGFloat(stickerWidth)/Self.stickerFrame.width))
    let outputWidth = max(1, Int((CGFloat(w) * outputScale).rounded()))
    let outputHeight = max(1, Int((CGFloat(h) * outputScale).rounded()))
    guard let ctx = CGContext(data: nil, width: outputWidth, height: outputHeight, bitsPerComponent: 8,
                              bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return NSImage(cgImage: base.pixels, size: .zero) }
    ctx.scaleBy(x: CGFloat(outputWidth) / CGFloat(w), y: CGFloat(outputHeight) / CGFloat(h))
    ctx.interpolationQuality = .high
    ctx.draw(paired ? base.pixels : printImage(base.pixels, thumbnail: thumbnail), in: CGRect(x: 0, y: 0, width: w, height: h))
    if paired {
      if let custom {
        if source == nil {
          NSGraphicsContext.saveGraphicsState()
          NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
          (custom.name as NSString).draw(in: Self.stickerFrame.insetBy(dx: 28, dy: 90),
            withAttributes: [.font: NSFont.systemFont(ofSize: 48, weight: .semibold), .foregroundColor: NSColor.white])
          NSGraphicsContext.restoreGraphicsState()
        }
      }
      if let source {
        let image = printImage(source.pixels, thumbnail: thumbnail)
        // Earlier catalog files hold two 336 × 419 stickers side by side.
        let sticker = custom == nil && source.width == 672 && source.height == 419
          ? image.cropping(to: CGRect(x: 0, y: 0, width: image.width / 2, height: image.height)) : image
        if let sticker {
          ctx.saveGState()
          ctx.addPath(CGPath(roundedRect: CGRect(x: 48, y: 117, width: 576, height: 804),
                             cornerWidth: 27, cornerHeight: 27, transform: nil))
          ctx.clip()
          ctx.interpolationQuality = .high
          let target = Self.stickerFrame
          ctx.clip(to: target)
          if custom != nil {
            drawCustomCover(sticker, in: target, context: ctx)
          } else if layout == .fullBleed, !parody,
                    let face = Self.cropContent(sticker, key: key, sourceWidth: source.width, sourceHeight: source.height) {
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
