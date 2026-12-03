import Foundation

enum CollectionSort: String, CaseIterable {
  case added, price, purchased, name

  var title: String {
    switch self {
    case .added: return "添加时间"
    case .price: return "价格（按币种）"
    case .purchased: return "购买时间"
    case .name: return "名称"
    }
  }

  func ordered(_ rows: [CopyRecord], ascending: Bool, language: GameTitleLanguage) -> [CopyRecord] {
    let locale = Locale(identifier: language.rawValue)
    // Offsets preserve the insertion order of older backups without inventing dates.
    return rows.enumerated().sorted { lhs, rhs in
      let a = lhs.element, b = rhs.element
      switch self {
      case .added:
        if let left = a.addedAt, let right = b.addedAt, left != right {
          return ascending ? left < right : left > right
        }
        if (a.addedAt == nil) != (b.addedAt == nil) { return ascending ? a.addedAt == nil : b.addedAt == nil }
        return ascending ? lhs.offset < rhs.offset : lhs.offset > rhs.offset
      case .price:
        if a.currency != b.currency { return a.currency.rawValue < b.currency.rawValue }
        if a.cents != b.cents { return ascending ? a.cents < b.cents : a.cents > b.cents }
      case .purchased:
        if a.acquired.isEmpty != b.acquired.isEmpty { return !a.acquired.isEmpty }
        if a.acquired != b.acquired { return ascending ? a.acquired < b.acquired : a.acquired > b.acquired }
      case .name:
        let order = a.title.displayTitle(in: language).compare(b.title.displayTitle(in: language),
          options: [.numeric, .caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale)
        if order != .orderedSame { return ascending ? order == .orderedAscending : order == .orderedDescending }
      }
      return lhs.offset < rhs.offset
    }.map(\.element)
  }
}
