import Foundation
import CoreFoundation

enum GameTitleLanguage: String, CaseIterable {
  case simplified = "zh-Hans", traditional = "zh-Hant", english = "en", japanese = "ja", korean = "ko"

  var label: String {
    switch self {
    case .simplified: return "简体中文"
    case .traditional: return "繁體中文"
    case .english: return "English"
    case .japanese: return "日本語"
    case .korean: return "한국어"
    }
  }
}

struct Pressing: Decodable, Equatable {
  let format: CardFormat
  let code: String?
}

struct PhysicalEdition: Decodable {
  let name: String
  let aliases: [String]
  let markets: [String]?

  static func trimmed(_ name: String?) -> String? {
    guard let value = name?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
    return value
  }

  static func key(_ name: String?) -> String {
    (name ?? "").precomposedStringWithCompatibilityMapping.lowercased()
      .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
  }
}

private struct ListedEdition: Decodable {
  let cover: String
  let regions: [String: [Pressing]]
  let presentation: [String: RegionalPresentation]?
}

private struct ListedGame: Decodable {
  let id: String
  let legacyIDs: [String]?
  let name: String
  let zh: String?
  let titles: [String: String]?
  let searchNames: [String]?
  let aliases: String
  let editions: [String: ListedEdition]

  var displayName: String {
    guard let zh,
          zh.range(of: #"\p{script=Han}"#, options: .regularExpression) != nil,
          zh.range(of: #"[\p{script=Hiragana}\p{script=Katakana}]"#, options: .regularExpression) == nil
    else { return name }
    let localized = zh.replacingOccurrences(
      of: #"[\s:：–—-]*Nintendo Switch[™®]?\s*2 Edition\s*$"#,
      with: "", options: [.regularExpression, .caseInsensitive]
    )
    return localized.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? localized
  }
}

extension Game {
  static func loadCatalog() -> [Game] {
    guard let url = Bundle.main.url(forResource: "games", withExtension: "json", subdirectory: "Catalog"),
          let data = try? Data(contentsOf: url),
          let titles = try? JSONDecoder().decode([ListedGame].self, from: data)
    else { return featured }
    let covers = Bundle.main.url(forResource: "featured-covers", withExtension: "json", subdirectory: "Catalog")
      .flatMap { try? Data(contentsOf: $0) }
      .flatMap { try? JSONDecoder().decode([String:[String:String]].self, from: $0) }
    let physicalEditions = Bundle.main.url(forResource: "physical-editions", withExtension: "json", subdirectory: "Catalog")
      .flatMap { try? Data(contentsOf: $0) }
      .flatMap { try? JSONDecoder().decode([String: [String: [PhysicalEdition]]].self, from: $0) }
    let originals = Dictionary(uniqueKeysWithValues: featured.map { ($0.id,$0) })
    return titles.map { title in
      let original = originals[title.id]
      var editions: [Int: CardEdition] = [:]
      for (key, entry) in title.editions {
        guard let generation = Int(key) else { continue }
        let types = Set(entry.regions.values.flatMap { $0.map(\.format) })
        let known = original?.editions[generation]
        editions[generation] = CardEdition(
          cover: covers?[title.id]?[key] ?? (covers == nil ? known?.cover : nil) ?? entry.cover,
          format: types.count == 1 ? types.first! : .varies,
          releases: entry.regions, presentation: entry.presentation ?? [:],
          physicalEditions: physicalEditions?[title.id]?[key] ?? [])
      }
      let names = title.titles ?? [:]
      let name = names["zh-Hans"] ?? original?.name ?? (title.titles == nil ? title.displayName : title.name)
      return Game(id: title.id, name: name, english: original?.english ?? title.name,
                  aliases: [title.aliases, title.zh, original?.aliases].compactMap { $0 }.joined(separator: " "),
                  editions: editions, titles: names, searchNames: title.searchNames ?? [], legacyIDs: title.legacyIDs ?? [])
    }
  }
}

enum CatalogSearch {
  private final class Entry {
    let game: Game
    let titles: Set<String>
    let aliases: Set<String>
    let text: String
    let compactFields: [String]

    init(_ game: Game) {
      self.game = game
      titles = Set(([game.name, game.english] + game.titles.values).map(CatalogSearch.fold))
      aliases = Set(game.searchNames.map(CatalogSearch.fold))
      let fields = Array(titles.union(aliases)) + [CatalogSearch.fold(game.aliases)]
      text = fields.joined(separator: "\n")
      compactFields = fields.map(CatalogSearch.compact)
    }

    func matches(_ tokens: [(String, String)], additional: [String] = []) -> Bool {
      let extra = additional.map(CatalogSearch.fold)
      let compactExtra = extra.map(CatalogSearch.compact)
      return tokens.allSatisfy { term, compactTerm in
        text.contains(term) || extra.contains { $0.contains(term) } ||
          (!compactTerm.isEmpty && (compactFields.contains { $0.contains(compactTerm) } || compactExtra.contains { $0.contains(compactTerm) }))
      }
    }
  }

  private struct OrderedEntry {
    let entry: Entry
    let display: String
  }

  private static let entries = NSCache<NSString, Entry>()
  private static func entry(for game: Game) -> Entry {
    let key = game.id as NSString
    if let cached = entries.object(forKey: key) { return cached }
    let value = Entry(game)
    entries.setObject(value, forKey: key)
    return value
  }
  private static let index = Game.all.map(entry(for:))
  private static let simplified = ordered(.simplified)
  private static let traditional = ordered(.traditional)
  private static let english = ordered(.english)
  private static let japanese = ordered(.japanese)
  private static let korean = ordered(.korean)

  private static func ordered(_ language: GameTitleLanguage) -> [OrderedEntry] {
    let locale = Locale(identifier: language.rawValue) as CFLocale
    return index.map { ($0, $0.game.displayTitle(in: language) as CFString) }.sorted { a, b in
      // Core Foundation expects a UTF-16 range, including for Hangul and composed kana.
      let range = CFRange(location: 0, length: CFStringGetLength(a.1))
      let order = CFStringCompareWithOptionsAndLocale(a.1, b.1, range,
        [.compareNumerically, .compareCaseInsensitive, .compareDiacriticInsensitive, .compareWidthInsensitive], locale)
      return order == .compareEqualTo ? a.0.game.id < b.0.game.id : order == .compareLessThan
    }.map { OrderedEntry(entry: $0.0, display: fold($0.1 as String)) }
  }

  private static func compact(_ value: String) -> String { value.filter { $0.isLetter || $0.isNumber } }

  private static func tokens(in term: String) -> [(String, String)] {
    term.split(whereSeparator: { $0.isWhitespace }).map { (String($0), compact(String($0))) }
  }

  private static func editionTerms(_ game: Game, generation: Int, name: String?) -> [String] {
    guard let name else { return [] }
    let known = game.editions[generation]?.physicalEditions.first { PhysicalEdition.key($0.name) == PhysicalEdition.key(name) }
    return [name] + (known?.aliases ?? [])
  }

  static func collection(_ rows: [CopyRecord], query: String, generation: Int) -> [CopyRecord] {
    let terms = tokens(in: fold(query))
    return rows.filter { row in
      (generation == 0 || row.gen == generation) && (terms.isEmpty || entry(for: row.title)
        .matches(terms, additional: editionTerms(row.title, generation: row.gen, name: row.physicalEdition)))
    }
  }

  static func wishlist(_ wishes: [WishRecord], query: String) -> [WishRecord] {
    let terms = tokens(in: fold(query))
    return terms.isEmpty ? wishes : wishes.filter { wish in
      entry(for: wish.title).matches(terms, additional: editionTerms(wish.title, generation: wish.gen, name: wish.physicalEdition))
    }
  }

  private static func fold(_ text: String) -> String {
    let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                              locale: Locale(identifier: "en_US_POSIX")).lowercased()
    if folded.unicodeScalars.contains(where: { (0x3400...0x9fff).contains($0.value) }) {
      return folded.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? folded
    }
    return folded
  }

  static func find(_ query: String, generations: Set<Int>, language: GameTitleLanguage = .simplified,
                   recordedEditions: [String: [Int: Set<String>]] = [:]) -> [Game] {
    guard !Task.isCancelled else { return [] }
    let ordered: [OrderedEntry]
    switch language {
    case .simplified: ordered = simplified
    case .traditional: ordered = traditional
    case .english: ordered = english
    case .japanese: ordered = japanese
    case .korean: ordered = korean
    }
    let term = fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
    let tokens = tokens(in: term)
    var buckets = Array(repeating: [Game](), count: 8)
    for row in ordered {
      if Task.isCancelled { return [] }
      let entry = row.entry
      guard generations.isEmpty || !generations.isDisjoint(with: entry.game.editions.keys) else { continue }
      let rank: Int
      if term.isEmpty || row.display == term { rank = 0 }
      else if entry.titles.contains(term) { rank = 1 }
      else if entry.aliases.contains(term) { rank = 2 }
      else if row.display.hasPrefix(term) { rank = 3 }
      else if entry.titles.contains(where: { $0.hasPrefix(term) }) { rank = 4 }
      else if row.display.contains(term) { rank = 5 }
      else if entry.titles.contains(where: { $0.contains(term) }) { rank = 6 }
      else {
        let game = entry.game
        let matches = entry.matches(tokens) || game.editions.contains { gen, edition in
          guard generations.isEmpty || generations.contains(gen) else { return false }
          return edition.physicalEditions.contains { entry.matches(tokens, additional: [$0.name] + $0.aliases) } ||
            recordedEditions[game.id]?[gen]?.contains { entry.matches(tokens, additional: [$0]) } == true
        }
        guard matches else { continue }
        rank = 7
      }
      buckets[rank].append(entry.game)
    }
    return buckets.flatMap { $0 }
  }
}
