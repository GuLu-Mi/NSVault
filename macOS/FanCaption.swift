import AppKit
import CoreText

struct FanCaption: Hashable {
  let language: GameTitleLanguage
  let upper: String
  let main: String

  // Short editorial titles for these illustrations, independent of the catalog's release metadata.
  private static let coverNames: [String: [String: String]] = {
    guard let url = Bundle.main.url(forResource: "fan-titles", withExtension: "json", subdirectory: "Catalog"),
          let data = try? Data(contentsOf: url),
          let titles = try? JSONDecoder().decode([String: [String: String]].self, from: data) else { return [:] }
    return titles
  }()

  init(game: Game, language: GameTitleLanguage) {
    self.language = language
    let names = Self.coverNames[game.id] ?? [:]
    func title(_ locale: GameTitleLanguage) -> String {
      if locale == .japanese || locale == .korean, let official = game.titles[locale.rawValue] { return official }
      if let name = names[locale.rawValue] { return name }
      if locale == .traditional, game.titles[locale.rawValue] == nil, let short = names["zh-Hans"] {
        return short.applyingTransform(StringTransform("Simplified-Traditional"), reverse: false) ?? short
      }
      return game.displayTitle(in: locale)
    }
    upper = language == .english ? title(.japanese) : game.english.uppercased()
    main = title(language)
  }

  func draw(in ctx: CGContext) {
    let mainLines = lines(main, language: language, size: 64, weight: .semibold, width: 524)
    let topLines = lines(upper, language: language == .english ? .japanese : .english,
                         size: 23, weight: .medium, width: 523)
    ctx.saveGState()
    ctx.textMatrix = .identity
    var y: CGFloat = 225
    for line in mainLines.reversed() {
      y = draw(line, x: 74, bottom: y, in: ctx) + 2
    }
    y += 8
    for line in topLines.reversed() {
      y = draw(line, x: 76, bottom: y, in: ctx) + 2
    }
    ctx.restoreGState()
  }

  private func draw(_ line: CTLine, x: CGFloat, bottom: CGFloat, in ctx: CGContext) -> CGFloat {
    var ascent: CGFloat = 0, descent: CGFloat = 0
    CTLineGetTypographicBounds(line, &ascent, &descent, nil)
    ctx.textPosition = CGPoint(x: x, y: bottom + descent)
    CTLineDraw(line, ctx)
    return bottom + ascent + descent
  }

  private func lines(_ name: String, language: GameTitleLanguage, size: CGFloat,
                     weight: NSFont.Weight, width: CGFloat) -> [CTLine] {
    let text = name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    guard !text.isEmpty else { return [] }
    func make(_ pointSize: CGFloat) -> NSAttributedString {
      NSAttributedString(string: text, attributes: [
        .font: NSFont.systemFont(ofSize: pointSize, weight: weight),
        .foregroundColor: NSColor(srgbRed: 1, green: 0.97, blue: 0.9, alpha: 1),
        NSAttributedString.Key(kCTLanguageAttributeName as String): language.rawValue
      ])
    }
    let natural = CTLineCreateWithAttributedString(make(size))
    let advance = CGFloat(CTLineGetTypographicBounds(natural, nil, nil, nil))
    if advance <= width { return [natural] }
    let singleSize = size * width / advance
    if singleSize >= size * 0.67 { return [CTLineCreateWithAttributedString(make(singleSize))] }

    var pointSize = min(size * 0.74, max(14, singleSize * 2))
    while pointSize > singleSize {
      let string = make(pointSize)
      let setter = CTTypesetterCreateWithAttributedString(string)
      let first = CTTypesetterSuggestLineBreak(setter, 0, Double(width))
      if first > 0 && first < string.length {
        let second = CTTypesetterSuggestLineBreak(setter, first, Double(width))
        if first + second >= string.length {
          return [CTTypesetterCreateLine(setter, CFRangeMake(0, first)),
                  CTTypesetterCreateLine(setter, CFRangeMake(first, string.length - first))]
        }
      }
      pointSize -= 1
    }
    return [CTLineCreateWithAttributedString(make(singleSize))]
  }
}
