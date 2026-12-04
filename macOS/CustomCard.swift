import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

struct CustomCard: Codable, Hashable {
  let name: String
  let cover: String?

  func game(id: String, generation: Int) -> Game {
    Game(id: id, name: name, english: name, aliases: "",
         editions: [generation: CardEdition(cover: "c\(generation)-\(id)", format: generation == 1 ? .original : .switch2)],
         custom: self)
  }

  func valid(for id: String, generation: Int) -> Bool {
    guard id.hasPrefix("custom-"), UUID(uuidString: String(id.dropFirst(7))) != nil,
          [1, 2].contains(generation), !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
    guard let cover else { return true }
    return cover.utf8.count <= 900_000 && cover.hasPrefix("/9j/") && Data(base64Encoded: cover) != nil
  }

  static func sticker(from url: URL) -> Data? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1920
          ] as CFDictionary) else { return nil }
    let nativeWidth = min(image.width, Int(CGFloat(image.height)*576/718))
    let preferredWidth = min(1152, max(1, nativeWidth))
    let widths = preferredWidth > 768 ? [preferredWidth, 768] : [preferredWidth]
    for width in widths {
      let height = Int((CGFloat(width)*718/576).rounded())
      guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
      let bounds = CGRect(x: 0, y: 0, width: width, height: height)
      ctx.setFillColor(red: 0.16, green: 0.17, blue: 0.17, alpha: 1)
      ctx.fill(bounds)
      let scale = max(bounds.width / CGFloat(image.width), bounds.height / CGFloat(image.height))
      let w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
      ctx.interpolationQuality = .high
      ctx.draw(image, in: CGRect(x: bounds.midX-w/2, y: bounds.midY-h/2, width: w, height: h))
      guard let raster = ctx.makeImage() else { return nil }
      let bitmap = NSBitmapImageRep(cgImage: raster)
      for quality in [0.93, 0.86, 0.8] {
        if let jpeg = bitmap.representation(using: .jpeg, properties: [.compressionFactor: quality]),
           jpeg.count <= 675_000 { return jpeg }
      }
    }
    return nil
  }
}

struct CustomCardEntry: View {
  let language: GameTitleLanguage
  @State var name: String
  @State var generation: Int
  let choose: (Game) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var jpeg: Data?
  @State private var error = false

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(language.text("自定义卡带")).font(.title2.bold())
      TextField(language.text("游戏名称"), text: $name).textFieldStyle(.roundedBorder)
      Picker(language.text("卡带世代"), selection: $generation) {
        Text("NS1").tag(1)
        Text("NS2").tag(2)
      }.pickerStyle(.segmented)
      HStack {
        if let jpeg, let image = NSImage(data: jpeg) {
          Image(nsImage: image).resizable().scaledToFit().frame(height: 96).cornerRadius(5)
        }
        Button(language.text("选择封面")) {
          let panel = NSOpenPanel()
          panel.allowedContentTypes = [.image]
          guard panel.runModal() == .OK, let url = panel.url else { return }
          if let image = CustomCard.sticker(from: url) { jpeg = image; error = false } else { error = true }
        }
      }
      if error { Text(language.text("无法读取封面图片")).foregroundStyle(.red) }
      HStack {
        Spacer()
        Button(language.text("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(language.text("下一步")) {
          let card = CustomCard(name: name.trimmingCharacters(in: .whitespacesAndNewlines), cover: jpeg?.base64EncodedString())
          choose(card.game(id: "custom-" + UUID().uuidString.lowercased(), generation: generation))
          dismiss()
        }.keyboardShortcut(.defaultAction).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
    }.padding(24).frame(width: 400)
  }
}
