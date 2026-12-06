import SwiftUI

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
    let originalOrder = Dictionary(uniqueKeysWithValues: rows.enumerated().map { ($0.element.id, $0.offset) })
    return rows.sorted { a, b in
      switch self {
      case .added:
        if let left = a.createdAt, let right = b.createdAt {
          let x = (left.timeIntervalSince1970 * 1000).rounded()
          let y = (right.timeIntervalSince1970 * 1000).rounded()
          if x != y { return ascending ? x < y : x > y }
        }
        if (a.createdAt == nil) != (b.createdAt == nil) { return ascending ? a.createdAt == nil : b.createdAt == nil }
        if a.createdAt == nil, let left = originalOrder[a.id], let right = originalOrder[b.id], left != right {
          return ascending ? left < right : left > right
        }
        return ascending ? a.id.uuidString < b.id.uuidString : a.id.uuidString > b.id.uuidString
      case .price:
        if (a.paidUnrecorded == true) != (b.paidUnrecorded == true) { return a.paidUnrecorded != true }
        if a.paidUnrecorded == true { break }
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
      return a.id.uuidString < b.id.uuidString
    }
  }
}

struct CollectionSortPicker: View {
  @Binding var sort: CollectionSort
  @Binding var ascending: Bool
  let language: GameTitleLanguage
  @State private var showing = false

  var body: some View {
    Button { showing.toggle() } label: {
      Image(systemName: "arrow.up.arrow.down").frame(width: 24, height: 22)
    }
    .buttonStyle(.borderless)
    .accessibilityLabel(language.text("排序"))
    .help(language.text("排序") + " · " + language.text(sort.title) + (ascending ? " ↑" : " ↓"))
    .popover(isPresented: $showing, arrowEdge: .trailing) {
      VStack(spacing: 3) {
        ForEach(CollectionSort.allCases, id: \.self) { key in
          HStack(spacing: 4) {
            Button {
              apply(key, ascending: true)
            } label: {
              Text(language.text(key.title)).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 8).frame(height: 28).contentShape(Rectangle())
            }.buttonStyle(.plain)
            directionButton(key, up: true)
            directionButton(key, up: false)
          }.padding(3)
            .background(sort == key ? Color.primary.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: 7))
        }
      }.padding(8).frame(width: 232)
    }
  }

  private func directionButton(_ key: CollectionSort, up: Bool) -> some View {
    let active = sort == key && ascending == up
    let label = language.text(key.title) + " " + language.text(up ? "升序" : "降序")
    return Button { apply(key, ascending: up) } label: {
      Text(verbatim: up ? "↑" : "↓").font(.system(size: 16, weight: .medium))
        .frame(width: 28, height: 26)
        .foregroundStyle(active ? Color.white : .primary)
        .background(active ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 5))
        .contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityLabel(label).help(label)
  }

  private func apply(_ key: CollectionSort, ascending up: Bool) {
    sort = key
    ascending = up
    showing = false
  }
}
