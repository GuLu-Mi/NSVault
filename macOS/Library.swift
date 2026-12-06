import AppKit
import SwiftUI

struct Game: Identifiable {
  let id: String
  let name: String
  let english: String
  let aliases: String
  let editions: [Int: CardEdition]
  var titles: [String: String] = [:]
  var searchNames: [String] = []
  var legacyIDs: [String] = []

  var custom: CustomCard?

  func displayTitle(in language: GameTitleLanguage) -> String {
    if custom != nil { return name }
    if let value = titles[language.rawValue] { return value }
    if language == .simplified { return name }
    if language == .traditional {
      return name.applyingTransform(StringTransform("Simplified-Traditional"), reverse: false) ?? name
    }
    return titles["en"] ?? english
  }

  static let all = loadCatalog()
  static let featured = [
    Game(
      id: "tears", name: "塞尔达传说 王国之泪", english: "The Legend of Zelda: Tears of the Kingdom",
      aliases: "王泪 totk 萨尔达", editions: [1: .init(cover: "totk1", format: .original), 2: .init(cover: "totk2", format: .enhanced)]),
    Game(
      id: "breath", name: "塞尔达传说 旷野之息", english: "The Legend of Zelda: Breath of the Wild",
      aliases: "荒野之息 野炊 botw 萨尔达", editions: [1: .init(cover: "botwus", format: .original), 2: .init(cover: "botw2", format: .enhanced)]),
    Game(
      id: "odyssey", name: "超级马力欧 奥德赛", english: "Super Mario Odyssey", aliases: "超级马里奥 奥德赛",
      editions: [1: .init(cover: "mario", format: .original)]),
    Game(
      id: "kart", name: "马力欧卡丁车世界", english: "Mario Kart World", aliases: "马车 马里奥赛车 马里奥卡丁车",
      editions: [2: .init(cover: "kart", format: .switch2)]),
    Game(
      id: "kong", name: "咚奇刚 蕉力全开", english: "Donkey Kong Bananza", aliases: "大金刚 香蕉",
      editions: [2: .init(cover: "kong", format: .switch2)]),
    Game(
      id: "animal", name: "集合啦！动物森友会", english: "Animal Crossing: New Horizons", aliases: "动森 动物之森",
      editions: [1: .init(cover: "animal", format: .original), 2: .init(cover: "animal2", format: .enhanced)]),
    Game(
      id: "metroid", name: "密特罗德 生存恐惧", english: "Metroid Dread", aliases: "银河战士",
      editions: [1: .init(cover: "metroid", format: .original)]),
  ]
  static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
  static let replacements = Dictionary(uniqueKeysWithValues: all.flatMap { game in
    game.legacyIDs.map { ($0, game.id) }
  })

}

struct TargetPrice: Codable, Equatable {
  let cents: Int
  let currency: PurchaseCurrency
}

protocol CollectionRecord {
  var game: String { get }
  var gen: Int { get }
  var custom: CustomCard? { get }
  var region: CardRegion? { get set }
  var catalogMarket: String? { get set }
  var physicalEdition: String? { get set }
}

extension CollectionRecord {
  var title: Game { custom?.game(id: game, generation: gen) ?? Game.byID[game]! }
  var hasValidEdition: Bool {
    if let custom { return custom.valid(for: game, generation: gen) }
    return Game.byID[game]?.editions[gen] != nil
  }

  // Older Mac readers can open joint-market records when the specific region is omitted.
  var forBackup: Self {
    var stored = self
    stored.physicalEdition = PhysicalEdition.trimmed(physicalEdition)
    if region == .hongKongTaiwan {
      stored.region = nil
      stored.catalogMarket = "CHT"
    }
    return stored
  }

  mutating func readCatalogMarket() {
    if region == nil, catalogMarket == "CHT" { region = .hongKongTaiwan }
    catalogMarket = nil
  }
}

struct CopyRecord: Codable, Identifiable, Equatable, CollectionRecord {
  var id = UUID()
  var game: String
  var gen: Int
  var custom: CustomCard?
  var cents: Int
  var paidUnrecorded: Bool?
  var currency: PurchaseCurrency = .cny
  var targetPrice: TargetPrice?
  var region: CardRegion?
  var catalogMarket: String?
  var printedCode: String?
  var physicalEdition: String?
  var addedAt: Date?
  var createdAt: Date?
  var wear: Int?
  var acquired = ""
  var source = ""
  var note = ""
  func price(in language: GameTitleLanguage) -> String {
    paidUnrecorded == true ? language.text("价格未记录") : currency.price(cents, in: language)
  }
  func artwork(parody: Bool, layout: CoverLayout = .overlay, language: GameTitleLanguage = .simplified) -> CardArtwork {
    title.artwork(gen: gen, region: region, printedCode: printedCode, parody: parody, layout: layout, language: language)
  }
}

extension Game {
  func artwork(gen: Int, region: CardRegion?, printedCode: String? = nil, parody: Bool,
               layout: CoverLayout, language: GameTitleLanguage) -> CardArtwork {
    let edition = editions[gen]!
    let fan = parody && edition.hasFanCover(for: region)
    return CardArtwork(resource: (fan ? "parody-" : "") + edition.cover(for: region),
                       number: printedCode ?? edition.label(for: region), layout: layout,
                       caption: fan ? FanCaption(game: self, language: language) : nil,
                       fallbackTitle: displayTitle(in: language), custom: custom)
  }
}

struct WishVersion: Hashable {
  let game: String
  let gen: Int
  let region: CardRegion?
  var editionKey = ""
}

struct WishRecord: Codable, Identifiable, Equatable, CollectionRecord {
  var id = UUID()
  var game: String
  var gen: Int
  var custom: CustomCard?
  var region: CardRegion?
  var catalogMarket: String?
  var physicalEdition: String?
  var printedCode: String?
  var targetCents: Int?
  var currency: PurchaseCurrency
  var version: WishVersion { WishVersion(game: game, gen: gen, region: region, editionKey: PhysicalEdition.key(physicalEdition)) }
  var targetPrice: TargetPrice? { targetCents.map { TargetPrice(cents: $0, currency: currency) } }
}

extension CopyRecord {
  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    id = try values.decode(UUID.self, forKey: .id)
    game = try values.decode(String.self, forKey: .game)
    gen = try values.decode(Int.self, forKey: .gen)
    custom = try values.decodeIfPresent(CustomCard.self, forKey: .custom)
    cents = try values.decode(Int.self, forKey: .cents)
    let unrecorded = try values.decodeIfPresent(Bool.self, forKey: .paidUnrecorded)
    paidUnrecorded = unrecorded == true && cents == 0 ? true : nil
    // Records created before currency selection were exclusively priced in CNY.
    currency = try values.decodeIfPresent(PurchaseCurrency.self, forKey: .currency) ?? .cny
    targetPrice = try values.decodeIfPresent(TargetPrice.self, forKey: .targetPrice)
    region = try values.decodeIfPresent(CardRegion.self, forKey: .region)
    catalogMarket = try values.decodeIfPresent(String.self, forKey: .catalogMarket)
    printedCode = try values.decodeIfPresent(String.self, forKey: .printedCode)
    physicalEdition = PhysicalEdition.trimmed(try values.decodeIfPresent(String.self, forKey: .physicalEdition))
    addedAt = try values.decodeIfPresent(Date.self, forKey: .addedAt)
    createdAt = try values.decodeIfPresent(Date.self, forKey: .createdAt)
    if let value = try? values.decode(Int.self, forKey: .wear), (0...100).contains(value) {
      wear = value
    }
    acquired = try values.decode(String.self, forKey: .acquired)
    source = try values.decode(String.self, forKey: .source)
    note = try values.decode(String.self, forKey: .note)
  }
}

struct CollectionFile: Codable {
  var version = 3
  var rows: [CopyRecord]
  var selectedID: UUID?
  var wishes: [WishRecord] = []
}

extension CollectionFile {
  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    version = try values.decode(Int.self, forKey: .version)
    rows = try values.decode([CopyRecord].self, forKey: .rows)
    selectedID = try values.decodeIfPresent(UUID.self, forKey: .selectedID)
    wishes = version < 3 ? [] : try values.decode([WishRecord].self, forKey: .wishes)
  }
}

enum LibraryError: LocalizedError {
  case invalid, duplicateWish, missingWish
  var errorDescription: String? {
    switch self {
    case .invalid: return GameTitleLanguage.current.text("文件中有无法识别的收藏记录，请检查备份文件。")
    case .duplicateWish: return GameTitleLanguage.current.text("这个版本已在心愿单中。")
    case .missingWish: return GameTitleLanguage.current.text("这项心愿已被移除或转入收藏。")
    }
  }
}

final class CollectionSelection: ObservableObject {
  @Published var index = 0
}

final class Library: ObservableObject {
  @Published private(set) var rows: [CopyRecord] = [] {
    didSet { sortedCache = nil; filteredCache = nil }
  }
  private var sortedCache: (CollectionSort, Bool, GameTitleLanguage, [CopyRecord])?
  private var filteredCache: (String, Int, [CopyRecord], String)?

  func orderedRows(sort: CollectionSort, ascending: Bool, language: GameTitleLanguage) -> [CopyRecord] {
    if let (oldSort, oldDirection, oldLanguage, result) = sortedCache,
       oldSort == sort, oldDirection == ascending, oldLanguage == language { return result }
    let result = sort.ordered(rows, ascending: ascending, language: language)
    sortedCache = (sort, ascending, language, result)
    filteredCache = nil
    return result
  }

  func collectionIndex(query: String, generation: Int, sort: CollectionSort, ascending: Bool,
                       language: GameTitleLanguage) -> (rows: [CopyRecord], totals: String) {
    let ordered = orderedRows(sort: sort, ascending: ascending, language: language)
    if let (oldQuery, oldGeneration, visible, totals) = filteredCache,
       oldQuery == query, oldGeneration == generation { return (visible, totals) }
    let visible = CatalogSearch.collection(ordered, query: query, generation: generation)
    let totals = PurchaseCurrency.totals(for: visible, in: language)
    filteredCache = (query, generation, visible, totals)
    return (visible, totals)
  }
  @Published private(set) var wishes: [WishRecord] = []
  var recordedEditions: [String: [Int: Set<String>]] {
    var result: [String: [Int: Set<String>]] = [:]
    for row in rows {
      if let name = row.physicalEdition { result[row.game, default: [:]][row.gen, default: []].insert(name) }
    }
    for wish in wishes {
      if let name = wish.physicalEdition { result[wish.game, default: [:]][wish.gen, default: []].insert(name) }
    }
    return result
  }
  let selection = CollectionSelection()
  var selected: Int {
    get { selection.index }
    set { if selection.index != newValue { selection.index = newValue } }
  }
  @Published var message: String?
  private let file: URL
  private(set) var revision: UInt64 = 0
  private var readFailed = false
  static let samples: [CopyRecord] = [
    ("metroid", 1, 219), ("animal", 1, 259), ("kong", 2, 378), ("tears", 2, 399),
    ("odyssey", 1, 239), ("kart", 2, 428), ("breath", 1, 269),
  ].enumerated().map { n, item in
    CopyRecord(
      id: UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", n + 1))!,
      game: item.0, gen: item.1, cents: item.2 * 100)
  }
  init(
    file: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("NSVault/collection.json")
  ) {
    self.file = file
    VaultDiagnostics.record(.startup, .ok)
    if FileManager.default.fileExists(atPath: file.path) {
      do {
        let saved = try Self.document(file)
        rows = saved.rows
        wishes = saved.wishes
        selected = rows.firstIndex(where: { $0.id == saved.selectedID }) ?? 0
        VaultDiagnostics.record(.libraryRead, .ok, count: rows.count + wishes.count)
      } catch {
        VaultDiagnostics.record(.libraryRead, .failed)
        readFailed = true
        message = GameTitleLanguage.current.text("读取收藏失败。%@", error.localizedDescription)
      }
    } else {
      rows = Self.samples
      selected = 3
      VaultDiagnostics.record(.libraryRead, .ok, count: rows.count)
    }
  }
  static func read(_ url: URL) throws -> [CopyRecord] {
    try document(url).rows
  }
  static func document(_ url: URL) throws -> CollectionFile {
    try validated(JSONDecoder().decode(CollectionFile.self, from: Data(contentsOf: url)))
  }
  var syncAvailable: Bool { !readFailed }
  static func syncDocument(rows: [CopyRecord], wishes: [WishRecord]) throws -> Any {
    let hasCustom = rows.contains { $0.custom != nil } || wishes.contains { $0.custom != nil }
    let doc = CollectionFile(version: hasCustom ? 6 : 5, rows: rows.map(\.forBackup), wishes: wishes.map(\.forBackup))
    return try JSONSerialization.jsonObject(with: JSONEncoder().encode(doc))
  }
  static func validated(_ document: CollectionFile) throws -> CollectionFile {
    var data = document
    for i in data.rows.indices {
      data.rows[i].readCatalogMarket()
      if let id = Game.replacements[data.rows[i].game] { data.rows[i].game = id }
      // This series once had a village-building release listed under Cuddly Forest Friends.
      // A manually recorded village card identifies the physical copy even if its market is unset.
      if data.rows[i].game == "g-a000c07708943d1c", data.rows[i].gen == 1,
         let code = data.rows[i].printedCode,
         code.uppercased().range(of: #"^LA-H-A724A-JPN[0-9]?$"#, options: .regularExpression) != nil {
        data.rows[i].game = "g-4a15a008974b83ca"
      }
    }
    for i in data.wishes.indices {
      data.wishes[i].readCatalogMarket()
      data.wishes[i].physicalEdition = PhysicalEdition.trimmed(data.wishes[i].physicalEdition)
      if let canonical = Game.replacements[data.wishes[i].game] { data.wishes[i].game = canonical }
    }
    guard (1...6).contains(data.version),
      Set(data.wishes.map(\.id)).count == data.wishes.count,
      Set(data.wishes.map(\.version)).count == data.wishes.count,
      Set(data.wishes.map(\.id)).isDisjoint(with: data.rows.map(\.id)),
      data.wishes.allSatisfy({ wish in
        wish.hasValidEdition && (wish.targetCents.map(wish.currency.accepts) ?? true)
      }),
      Set(data.rows.map(\.id)).count == data.rows.count,
      data.rows.allSatisfy({ row in
        row.hasValidEdition && row.currency.accepts(row.cents)
          && (row.targetPrice.map { $0.currency.accepts($0.cents) } ?? true)
      })
    else { throw LibraryError.invalid }
    return data
  }
  static func write(_ rows: [CopyRecord], to url: URL, selectedID: UUID? = nil, wishes: [WishRecord] = []) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let rows = rows.map(\.forBackup)
    let wishes = wishes.map(\.forBackup)
    let hasEdition = rows.contains { $0.physicalEdition != nil } || wishes.contains { $0.physicalEdition != nil }
    let hasCustom = rows.contains { $0.custom != nil } || wishes.contains { $0.custom != nil }
    let version = hasCustom ? 6 : hasEdition ? 5 : (rows.contains { $0.targetPrice != nil } ? 4 : 3)
    try encoder.encode(CollectionFile(version: version, rows: rows, selectedID: selectedID, wishes: wishes)).write(
      to: url, options: .atomic)
  }
  func commit(_ updated: [CopyRecord], selecting id: UUID? = nil, wishes updatedWishes: [WishRecord]? = nil) throws {
    if readFailed { throw LibraryError.invalid }
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    let selectedID = id ?? (rows.indices.contains(selected) ? rows[selected].id : nil)
    let next = updated.firstIndex { $0.id == selectedID } ?? max(0, min(selected, updated.count - 1))
    let savedWishes = updatedWishes ?? wishes
    do {
      try Self.write(updated, to: file, selectedID: updated.indices.contains(next) ? updated[next].id : nil, wishes: savedWishes)
      VaultDiagnostics.record(.libraryWrite, .ok, count: updated.count + savedWishes.count)
    } catch {
      VaultDiagnostics.record(.libraryWrite, .failed)
      throw error
    }
    if let updatedWishes { wishes = updatedWishes }
    rows = updated
    revision &+= 1
    selected = next
  }
  func saveWish(_ wish: WishRecord) throws {
    var wish = wish
    wish.physicalEdition = PhysicalEdition.trimmed(wish.physicalEdition)
    if wishes.contains(where: { $0.id != wish.id && $0.version == wish.version }) { throw LibraryError.duplicateWish }
    var next = wishes
    if let i = next.firstIndex(where: { $0.id == wish.id }) { next[i] = wish } else { next.append(wish) }
    try commit(rows, wishes: next)
  }

  func removeWish(id: UUID) throws {
    try commit(rows, wishes: wishes.filter { $0.id != id })
  }

  func acquire(_ wish: WishRecord, as copy: CopyRecord) throws {
    guard wishes.contains(wish), copy.id == wish.id, !rows.contains(where: { $0.id == copy.id })
    else { throw LibraryError.missingWish }
    var copy = copy
    copy.physicalEdition = PhysicalEdition.trimmed(copy.physicalEdition)
    copy.targetPrice = wish.targetPrice
    try commit(rows + [copy], selecting: copy.id, wishes: wishes.filter { $0.id != wish.id })
  }

  // A converted wish keeps its UUID as a purchased copy. An older backup cannot
  // resurrect it, and importing a newer purchase can complete the transition.
  func additions(from backup: CollectionFile) -> CollectionFile {
    let ownedIDs = Set(rows.map(\.id))
    let newRows = backup.rows.filter { !ownedIDs.contains($0.id) }
    let purchasedIDs = ownedIDs.union(newRows.map(\.id))
    let remaining = wishes.filter { !purchasedIDs.contains($0.id) }
    let wishIDs = Set(remaining.map(\.id))
    let versions = Set(remaining.map(\.version))
    let newWishes = backup.wishes.filter { !purchasedIDs.contains($0.id) && !wishIDs.contains($0.id) && !versions.contains($0.version) }
    return CollectionFile(rows: newRows, wishes: newWishes)
  }

  func merge(_ backup: CollectionFile) throws {
    let fresh = additions(from: backup)
    let purchasedIDs = Set(fresh.rows.map(\.id))
    try commit(rows + fresh.rows, wishes: wishes.filter { !purchasedIDs.contains($0.id) } + fresh.wishes)
  }

  func remove(id: UUID) throws {
    guard rows.contains(where: { $0.id == id }) else { return }
    try commit(rows.filter { $0.id != id })
  }
  func save(_ row: CopyRecord) throws {
    var updated = rows
    let index = updated.firstIndex(where: { $0.id == row.id }) ?? updated.count
    var row = row
    row.physicalEdition = PhysicalEdition.trimmed(row.physicalEdition)
    if index == updated.count {
      updated.append(row)
    } else {
      row.targetPrice = updated[index].targetPrice
      row.wear = updated[index].wear
      updated[index] = row
    }
    try commit(updated, selecting: row.id)
  }

  func setWear(_ level: Int, for id: UUID) throws {
    guard (0...100).contains(level), let index = rows.firstIndex(where: { $0.id == id }),
          rows[index].wear ?? 0 != level else { return }
    var updated = rows
    updated[index].wear = level
    try commit(updated)
  }
}
