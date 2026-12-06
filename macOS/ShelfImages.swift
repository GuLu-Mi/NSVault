import SwiftUI

enum CartridgeThumbnailSize {
  static let listHeight: CGFloat = 54

  static func width(forHeight height: CGFloat) -> CGFloat { height * 21 / 31 }

  static func fit(in slot: CGRect) -> CGRect {
    let height = min(slot.height, slot.width * 31 / 21)
    let width = width(forHeight: height)
    return CGRect(x: slot.midX - width / 2, y: slot.midY - height / 2, width: width, height: height)
  }
}

struct CartridgeThumbnail: View {
  let artwork: CardArtwork
  var height = CartridgeThumbnailSize.listHeight
  @State private var image: NSImage?
  @State private var job: Operation?

  var body: some View {
    Group {
      if let image { Image(nsImage: image).resizable().interpolation(.high) }
      else { Color.clear }
    }
    .frame(width: CartridgeThumbnailSize.width(forHeight: height), height: height)
    .accessibilityHidden(true)
    .onAppear { load(artwork) }
    .onChange(of: artwork, perform: load)
    .onDisappear { job?.cancel() }
  }

  private func load(_ art: CardArtwork) {
    job?.cancel()
    image = nil
    job = ShelfImages.loadThumbnail(art) { image = $0 }
  }
}

// Keep WebP decoding and label composition off the event loop. Only the assignment
// to a visible AppKit view or Core Animation layer happens on the main thread.
enum ShelfImages {
  private static func decodingQueue() -> OperationQueue {
    let queue = OperationQueue()
    queue.maxConcurrentOperationCount = 2
    queue.qualityOfService = .userInitiated
    return queue
  }

  private static let faces = decodingQueue()
  private static let thumbnails = decodingQueue()

  static func loadThumbnail(_ art: CardArtwork, completion: @escaping (NSImage) -> Void) -> Operation? {
    if let image = art.cachedImage(thumbnail: true) {
      completion(image)
      return nil
    }
    let job = BlockOperation()
    job.addExecutionBlock { [weak job] in
      guard let job, !job.isCancelled else { return }
      let image = autoreleasepool { art.render(thumbnail: true) }
      OperationQueue.main.addOperation {
        if !job.isCancelled { completion(image) }
      }
    }
    thumbnails.addOperation(job)
    return job
  }

  private static let reflections: NSCache<NSString, CGImage> = {
    let cache = NSCache<NSString, CGImage>()
    cache.totalCostLimit = 6 * 1024 * 1024
    return cache
  }()
  static let reflectionFraction: CGFloat = 0.28

  private static func reflection(of face: CGImage) -> CGImage? {
    let fraction = reflectionFraction
    let stripHeight = max(1, Int(ceil(CGFloat(face.height) * fraction)))
    guard let strip = face.cropping(to: CGRect(x: 0, y: face.height - stripHeight, width: face.width, height: stripHeight)) else { return nil }
    let width = min(256, strip.width)
    let height = max(1, strip.height * width / strip.width)
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                              space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
          let fade = CGGradient(colorsSpace: colorSpace, colors: [NSColor.white.withAlphaComponent(0.19).cgColor,
                                                                  NSColor.clear.cgColor] as CFArray, locations: [0, 1]) else { return nil }
    ctx.draw(strip, in: CGRect(x: 0, y: 0, width: width, height: height))
    ctx.setBlendMode(.destinationIn)
    ctx.drawLinearGradient(fade, start: .zero, end: CGPoint(x: 0, y: height), options: [])
    return ctx.makeImage()
  }

  static func loadFace(_ art: CardArtwork, completion: @escaping (CGImage, CGImage?) -> Void) -> Operation? {
    let key = art.cacheKey
    if let image = art.cachedImage(thumbnail: false),
       let mirror = reflections.object(forKey: key),
       let face = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
      completion(face, mirror)
      return nil
    }
    let job = BlockOperation()
    job.addExecutionBlock { [weak job] in
      guard let job, !job.isCancelled else { return }
      autoreleasepool {
        let image = art.render(thumbnail: false)
        guard !job.isCancelled, let face = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let mirror = reflections.object(forKey: key) ?? reflection(of: face)
        if let mirror { reflections.setObject(mirror, forKey: key, cost: mirror.bytesPerRow * mirror.height) }
        OperationQueue.main.addOperation {
          if !job.isCancelled { completion(face, mirror) }
        }
      }
    }
    faces.addOperation(job)
    return job
  }
}
