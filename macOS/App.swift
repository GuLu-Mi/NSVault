import SwiftUI
import UniformTypeIdentifiers

private let accent = Color(red: 1, green: 0.34, blue: 0.31)

private struct SettingsActionKey: FocusedValueKey { typealias Value = () -> Void }

extension FocusedValues {
  fileprivate var showVaultSettings: (() -> Void)? {
    get { self[SettingsActionKey.self] }
    set { self[SettingsActionKey.self] = newValue }
  }
}

@main
struct NSVaultApp: App {
  @StateObject private var library = Library()
  private let deviceSync = DeviceSync()
  @FocusedValue(\.showVaultSettings) private var showSettings
  @AppStorage("gameTitleLanguage") private var language: GameTitleLanguage = .simplified
  var body: some Scene {
    Window(Text(verbatim: language.text("卡带收藏室")), id: "library") {
      LibraryWindow(library: library, deviceSync: deviceSync)
        .environment(\.locale, Locale(identifier: language.rawValue))
        .frame(minWidth: 800, minHeight: 540)
    }
    .defaultSize(width: 1080, height: 675)
    .commands {
      CommandGroup(replacing: .newItem) {}
      CommandGroup(replacing: .appSettings) {
        Button(language.text("设置") + "…") { showSettings?() }
          .disabled(showSettings == nil)
          .keyboardShortcut(",", modifiers: .command)
      }
    }
  }
}

private enum EntryAction {
  case timeline(CollectionEntryLink)
  case purchase(CopyRecord?), wish(WishRecord?), acquire(WishRecord)

  var titleKey: String {
    switch self {
    case .purchase(nil), .timeline: return "添加卡带"
    case .purchase: return "编辑卡带"
    case .wish(nil): return "添加心愿"
    case .wish: return "编辑心愿"
    case .acquire: return "转入收藏"
    }
  }
  var existingID: UUID? {
    switch self {
    case .timeline: return nil
    case .purchase(let row): return row?.id
    case .wish(let wish): return wish?.id
    case .acquire(let wish): return wish.id
    }
  }
  var isWish: Bool { if case .wish = self { return true }; return false }
}

private enum Editor: Identifiable {
  case entry(EntryAction), detail(CopyRecord), release(Release)
  var id: String {
    switch self {
    case .release(let release): return "release-" + release.id
    case .detail(let row): return "detail-" + row.id.uuidString
    case .entry(let action): return action.titleKey + (action.existingID?.uuidString ?? "")
    }
  }
}

// Browsing can change the centered card several times per second. Only the index
// and shelf observe those changes; the window toolbar and other pages stay idle.
private struct SelectedCopyView<Content: View>: View {
  @ObservedObject var selection: CollectionSelection
  @ViewBuilder let content: (Int) -> Content
  var body: some View { content(selection.index) }
}

private struct LibraryWindow: View {
  @ObservedObject var library: Library
  let deviceSync: DeviceSync
  @AppStorage("collectionSort") private var sort: CollectionSort = .added
  @AppStorage("collectionSortAscending") private var ascending = true
  @AppStorage("vaultAppearance") private var appearance: VaultAppearance = .dark
  @AppStorage("gameTitleLanguage") private var titleLanguage: GameTitleLanguage = .simplified
  @AppStorage("coverLayout") private var coverLayout: CoverLayout = .overlay
  @AppStorage("parodyCovers") private var parodyCovers = false
  @State private var generation = 0
  @State private var collectionQuery = ""
  @FocusState private var collectionSearchFocused: Bool
  @State private var queuedEntry: CollectionEntryLink?
  @State private var editor: Editor?
  @State private var settingsShown = false
  @State private var timelineShown = false
  @State private var windowSize = CGSize(width: 900, height: 620)
  private var detailSize: CGSize {
    CGSize(width: min(980, max(716, (windowSize.width * 0.73).rounded())),
           height: min(690, max(432, (windowSize.height * 0.76).rounded())))
  }
  private var previewSize: CGSize {
    CGSize(width: min(1440, (windowSize.width * 0.92).rounded()),
           height: min(1100, (windowSize.height * 0.92).rounded()))
  }
  @State private var detailPresented = false
  @State private var inWishlist = false
  @State private var wishQuery = ""
  @State private var wishID: UUID?
  @State private var wishDeletion: WishRecord?
  @State private var pending: CollectionFile?
  @State private var skippedImports = 0
  @State private var deletion: CopyRecord?
  var selected: CopyRecord? {
    library.rows.indices.contains(library.selected) ? library.rows[library.selected] : nil
  }
  private func selectFromShelf(_ index: Int, in rows: [CopyRecord]) {
    guard rows.indices.contains(index), let source = library.rows.firstIndex(where: { $0.id == rows[index].id }),
          library.selected != source else { return }
    library.selected = source
    if editor == nil { ShelfSounds.shared.play(.browse) }
  }

  private func showDetails(_ row: CopyRecord) {
    guard editor == nil else { return }
    detailPresented = true
    editor = .detail(row)
    ShelfSounds.shared.play(.open)
  }

  var body: some View {
    let found = CatalogSearch.wishlist(library.wishes, query: wishQuery)
    let wish = found.first(where: { $0.id == wishID }) ?? found.first
    let ordered = library.orderedRows(sort: sort, ascending: ascending, language: titleLanguage)
    ZStack {
      HSplitView {
        VStack(alignment: .leading, spacing: 12) {
          Picker(titleLanguage.text("列表"), selection: $inWishlist) {
            Text(titleLanguage.text("陈列架")).tag(false)
            Text(titleLanguage.text("心愿单")).tag(true)
          }.pickerStyle(.segmented).labelsHidden()
          if inWishlist {
            WishIndex(wishes: found, query: $wishQuery, selectedID: wish?.id, language: titleLanguage,
                      parody: parodyCovers, layout: coverLayout) { wishID = $0.id }
          } else {
            collectionIndex()
          }
        }.padding(14).frame(minWidth: 175, idealWidth: 215, maxWidth: 280)
        if inWishlist {
          WishPage(wish: wish, searching: !wishQuery.isEmpty, owned: library.rows, language: titleLanguage,
                   parody: parodyCovers, layout: coverLayout, add: { editor = .entry(.wish(nil)) },
                   edit: { editor = .entry(.wish($0)) }, acquire: { editor = .entry(.acquire($0)) },
                   remove: { wishDeletion = $0 })
        } else {
          SelectedCopyView(selection: library.selection) { selectedIndex in
            collectionShelf(ordered, selected: library.rows.indices.contains(selectedIndex) ? library.rows[selectedIndex] : nil)
          }
        }
      }.opacity(settingsShown || timelineShown ? 0 : 1)
        .disabled(settingsShown || timelineShown).accessibilityHidden(settingsShown || timelineShown)
      if timelineShown {
        VaultReleasePage(language: titleLanguage, fanCovers: parodyCovers, wished: Set(library.wishes.map(\.version)), addWish: { release, region in
          let wish = WishRecord(game: release.gameID, gen: release.gen, region: region,
                                targetCents: nil, currency: .preferred(for: titleLanguage))
          do {
            try library.saveWish(wish)
            wishQuery = ""
            wishID = wish.id
          } catch { library.message = error.localizedDescription }
        }, back: { timelineShown = false }, showDetail: { release in
          detailPresented = true
          editor = .release(release)
          ShelfSounds.shared.play(.open)
        }) { request in
          editor = .entry(.timeline(request))
        }.opacity(settingsShown ? 0 : 1).disabled(settingsShown).accessibilityHidden(settingsShown)
      }
      if settingsShown {
        PageSettings(deviceSync: deviceSync)
      }
    }
    .navigationTitle(Text(verbatim: titleLanguage.text(settingsShown ? "设置" : "卡带收藏室")))
    .preferredColorScheme(appearance.scheme)
    .focusedSceneValue(\.showVaultSettings, editor == nil ? { settingsShown = true } : nil)
    .onAppear { ShelfSounds.shared.prepare(); VaultUpdates.shared.start(); deviceSync.start(library) }
    .onChange(of: editor?.id) { deviceSync.editing = $0 != nil }
    .onOpenURL { url in
      guard let request = CollectionEntryLink(url: url),
            Game.byID[request.game]?.editions[request.generation] != nil,
            CardRegion(rawValue: request.region) != nil else { return }
      settingsShown = false
      if editor == nil {
        editor = .entry(.timeline(request))
      } else if case .entry(.timeline(let current)) = editor, current == request {
        NSApp.activate(ignoringOtherApps: true)
      } else {
        queuedEntry = request
      }
    }
    .toolbar {
      if settingsShown {
        ToolbarItem(placement: .navigation) {
          Button { settingsShown = false } label: {
            Label(titleLanguage.text("返回"), systemImage: "chevron.backward")
          }
          .help(titleLanguage.text("返回"))
          .keyboardShortcut(.cancelAction)
        }
      }
      ToolbarItem(placement: .primaryAction) {
        Toggle(isOn: $parodyCovers) {
          HStack(spacing: 5) {
            Image(systemName: parodyCovers ? "paintpalette.fill" : "paintpalette")
            Text(titleLanguage.text("同人封面"))
          }
        }.toggleStyle(.button)
          .help(titleLanguage.text("有同人封面的卡带会在整个应用中使用该封面。"))
          .accessibilityIdentifier("toolbar-fan-covers")
      }
      if #available(macOS 26, *) { ToolbarSpacer(.fixed, placement: .primaryAction) }
      ToolbarItem(placement: .primaryAction) {
        Button { settingsShown = false; timelineShown.toggle() } label: {
          HStack { Image(systemName: "calendar"); Text(titleLanguage.text("发售时间线")) }
        }.accessibilityIdentifier("release-timeline")
      }
      if #available(macOS 26, *) { ToolbarSpacer(.fixed, placement: .primaryAction) }
      ToolbarItem(placement: .primaryAction) {
        Button { settingsShown.toggle() } label: { Label(titleLanguage.text("设置"), systemImage: "gearshape") }
          .help(titleLanguage.text("设置"))
      }
      ToolbarItem(placement: .primaryAction) {
        Menu {
          Button(titleLanguage.text("导出收藏备份…")) { export() }
          Button(titleLanguage.text("导入收藏备份…")) { previewImport() }
        } label: {
          Label(titleLanguage.text("备份"), systemImage: "externaldrive")
        }.help(titleLanguage.text("收藏备份"))
      }
      ToolbarItem(placement: .primaryAction) {
        Button {
          editor = .entry(inWishlist ? .wish(nil) : .purchase(nil))
        } label: {
          Label(titleLanguage.text(inWishlist ? "添加心愿" : "添加卡带"), systemImage: "plus")
        }
        .disabled(settingsShown || timelineShown).keyboardShortcut("n").help(titleLanguage.text(inWishlist ? "添加心愿" : "添加卡带"))
      }
    }
    .onGeometryChange(for: CGSize.self) { $0.size } action: { windowSize = $0 }
    .sheet(item: $editor, onDismiss: {
      if let request = queuedEntry {
        queuedEntry = nil
        DispatchQueue.main.async { editor = .entry(.timeline(request)) }
      }
      if detailPresented {
        detailPresented = false
        ShelfSounds.shared.play(.close)
      }
    }) { route in
      switch route {
      case .entry(let action):
        EntryForm(library: library, action: action) { savedID in
          switch action {
          case .wish:
            wishQuery = ""
            wishID = savedID
          case .purchase(.some):
            if generation != 0 && selected?.gen != generation { generation = 0 }
          default:
            timelineShown = false
            inWishlist = false
            generation = 0
            collectionQuery = ""
          }
          editor = nil
        }
      case .release(let release):
        ReleaseDetail(release: release, size: detailSize, previewSize: previewSize, language: titleLanguage, parody: parodyCovers, layout: coverLayout) { editor = nil }
      case .detail(let row):
        CopyDetail(row: row, size: detailSize, previewSize: previewSize, language: titleLanguage, parody: parodyCovers, layout: coverLayout) { editor = nil }
      }
    }
    .alert(titleLanguage.text("移除这项心愿？"),
      isPresented: Binding(get: { wishDeletion != nil }, set: { if !$0 { wishDeletion = nil } }),
      presenting: wishDeletion
    ) { wish in
      Button(titleLanguage.text("取消"), role: .cancel) {}
      Button(titleLanguage.text("移除心愿"), role: .destructive) {
        do { try library.removeWish(id: wish.id) } catch { library.message = error.localizedDescription }
      }
    } message: { wish in
      Text(verbatim: [wish.title.displayTitle(in: titleLanguage), "NS" + String(wish.gen),
                      titleLanguage.text(wish.region?.name ?? "地区未记录"), wish.physicalEdition].compactMap { $0 }.joined(separator: " · "))
    }
    .alert(titleLanguage.text("删除这张卡带？"),
      isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }),
      presenting: deletion
    ) { row in
      Button(titleLanguage.text("取消"), role: .cancel) {}
      Button(titleLanguage.text("删除"), role: .destructive) {
        do { try library.remove(id: row.id) } catch { library.message = error.localizedDescription }
      }
    } message: { row in
      Text(titleLanguage.text("将从收藏中移除「%@」这张卡带的记录。", row.title.displayTitle(in: titleLanguage)) +
           "\n" + ["NS\(row.gen)", titleLanguage.text(row.region?.name ?? "地区未记录"), row.physicalEdition,
                   row.price(in: titleLanguage)].compactMap { $0 }.joined(separator: " · "))
    }
    .alert(
      titleLanguage.text("导入收藏"), isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
      presenting: pending
    ) { incoming in
      Button(titleLanguage.text("取消"), role: .cancel) {}
      Button(titleLanguage.text("合并")) {
        do {
          try library.merge(incoming)
          generation = 0
        } catch { library.message = error.localizedDescription }
      }.disabled(incoming.rows.isEmpty && incoming.wishes.isEmpty)
    } message: { incoming in
      Text(titleLanguage.text("可导入 %d 张卡带和 %d 项心愿。", incoming.rows.count, incoming.wishes.count) +
           (skippedImports > 0 ? " " + titleLanguage.text("%d 项已存在。", skippedImports) : ""))
    }
    .alert(
      titleLanguage.text("收藏提示"),
      isPresented: Binding(
        get: { library.message != nil }, set: { if !$0 { library.message = nil } })
    ) {
      Button(titleLanguage.text("好")) { library.message = nil }
    } message: {
      Text(library.message ?? "")
    }
  }
  @ViewBuilder private func collectionIndex() -> some View {
    let (visible, totals) = library.collectionIndex(query: collectionQuery, generation: generation, sort: sort, ascending: ascending, language: titleLanguage)
    HStack(spacing: 6) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
      TextField(titleLanguage.text("搜索我的收藏"), text: $collectionQuery)
        .textFieldStyle(.plain).focused($collectionSearchFocused)
        .onExitCommand { collectionQuery = ""; collectionSearchFocused = false }
      if !collectionQuery.isEmpty {
        Button { collectionQuery = ""; collectionSearchFocused = true } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
        }.buttonStyle(.plain).accessibilityLabel(titleLanguage.text("清除搜索"))
      }
    }.padding(.horizontal, 8).frame(height: 28)
      .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 7))
      .overlay(RoundedRectangle(cornerRadius: 7)
        .strokeBorder(collectionSearchFocused ? Color.accentColor : .primary.opacity(0.16)))
    HStack(spacing: 4) {
      Picker(titleLanguage.text("卡带世代"), selection: $generation) {
        Text(titleLanguage.text("全部")).tag(0)
        Text(titleLanguage.text("一代")).tag(1)
        Text(titleLanguage.text("二代")).tag(2)
      }.pickerStyle(.segmented).labelsHidden()
      Spacer(minLength: 0)
      CollectionSortPicker(sort: $sort, ascending: $ascending, language: titleLanguage)
    }
    if visible.isEmpty && !collectionQuery.isEmpty {
      Text(titleLanguage.text("收藏中没有匹配的卡带")).font(.callout)
        .foregroundStyle(.secondary).padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    } else {
      SelectedCopyView(selection: library.selection) { selectedIndex in
        let selectedID = library.rows.indices.contains(selectedIndex) ? library.rows[selectedIndex].id : nil
        CollectionTable(rows: visible, selectedID: selectedID, parody: parodyCovers,
                        layout: coverLayout, language: titleLanguage, select: { row in
          if let index = library.rows.firstIndex(where: { $0.id == row.id }), index != library.selected {
            library.selected = index
          }
        }, details: showDetails, edit: { editor = .entry(.purchase($0)) }, remove: { deletion = $0 })
      }
    }
    Divider()
    Text(visible.isEmpty ? titleLanguage.text("%d 张", 0) : titleLanguage.text("%d 张 · 合计 %@", visible.count, totals)).font(.callout)
      .monospacedDigit()

  }

  private func collectionShelf(_ ordered: [CopyRecord], selected: CopyRecord?) -> some View {
    let index = ordered.firstIndex(where: { $0.id == selected?.id }) ?? 0
    return VStack(alignment: .leading, spacing: 12) {
      Text(titleLanguage.text("我的陈列架")).font(.title.bold())
      Shelf(
        rows: ordered, selected: index, parody: parodyCovers, coverLayout: coverLayout, language: titleLanguage, dark: appearance == .dark, pick: { selectFromShelf($0, in: ordered) },
        detail: { if let current = self.selected { showDetails(current) } }
      )
      .overlay {
        if library.rows.isEmpty {
          VStack(spacing: 12) {
            Text(titleLanguage.text("收藏为空")).font(.headline).foregroundStyle(.secondary)
            Button(titleLanguage.text("添加卡带")) { editor = .entry(.purchase(nil)) }
          }
        }
      }
      .accessibilityLabel(titleLanguage.text("卡带陈列架"))
      if let row = selected {
        HStack(alignment: .top) {
          VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
              Text("\(index+1) / \(library.rows.count)")
                .font(.caption.monospaced()).foregroundStyle(accent)
              if parodyCovers && row.title.editions[row.gen]?.hasFanCover(for: row.region) == false {
                Text(titleLanguage.text("原版封面")).font(.caption).foregroundStyle(.secondary)
              }
              Text([row.region?.name, row.title.editions[row.gen]?.type(for: row.region, code: row.printedCode).name]
                .compactMap { $0 }.map { titleLanguage.text($0) }.joined(separator: " · ") +
                (row.physicalEdition.map { " · " + $0 } ?? ""))
                .font(.caption).foregroundStyle(.secondary)
            }.lineLimit(1)
            Text(row.title.displayTitle(in: titleLanguage)).font(.title2.bold()).lineLimit(2)
              .help(row.title.displayTitle(in: titleLanguage))
            if row.title.displayTitle(in: titleLanguage) != row.title.english {
              Text(row.title.english).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
          }
          Spacer()
          VStack(alignment: .trailing) {
            Text(titleLanguage.text("入手价")).font(.caption).foregroundStyle(.secondary)
            Text(row.price(in: titleLanguage)).font(.title3.monospacedDigit())
          }
        }.frame(height: 84, alignment: .top)
        HStack {
          Button(titleLanguage.text("卡带详情")) { showDetails(row) }
          Button(titleLanguage.text("编辑")) { editor = .entry(.purchase(row)) }
          Button(role: .destructive) { deletion = row } label: { Image(systemName: "trash") }
            .help(titleLanguage.text("删除卡带")).accessibilityLabel(titleLanguage.text("删除卡带"))
          Spacer()
          Button {
            selectFromShelf(index - 1, in: ordered)
          } label: {
            Image(systemName: "chevron.left")
          }.disabled(index == 0).accessibilityLabel(titleLanguage.text("上一张"))
          Button {
            selectFromShelf(index + 1, in: ordered)
          } label: {
            Image(systemName: "chevron.right")
          }.disabled(index + 1 == ordered.count).accessibilityLabel(titleLanguage.text("下一张"))
        }
      }
    }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  func export() {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.json]
    panel.nameFieldStringValue = titleLanguage.text("卡带收藏室") + ".json"
    if panel.runModal() == .OK, let url = panel.url {
      do { try Library.write(library.rows, to: url, wishes: library.wishes) } catch {
        library.message = error.localizedDescription
      }
    }
  }
  func previewImport() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json]
    if panel.runModal() == .OK, let url = panel.url {
      do {
        let backup = try Library.document(url)
        let fresh = library.additions(from: backup)
        skippedImports = backup.rows.count + backup.wishes.count - fresh.rows.count - fresh.wishes.count
        pending = fresh
      } catch { library.message = error.localizedDescription }
    }
  }
}

private struct EntryForm: View {
  @ObservedObject var library: Library
  let action: EntryAction
  let onSave: (UUID) -> Void
  @Environment(\.dismiss) var dismiss
  @State private var query = ""
  @State private var filters = Set<Int>()
  @State private var results: [Game] = []
  @State private var completedSearch: SearchInput?
  @State private var sharedTitles = Set<String>()
  @AppStorage("gameTitleLanguage") private var titleLanguage: GameTitleLanguage = .simplified
  @AppStorage("coverLayout") private var coverLayout: CoverLayout = .overlay
  @State private var previewFanCover = false
  @State private var showingPicker = true
  private var isSearching: Bool { action.existingID == nil && showingPicker }
  @FocusState private var searchFocused: Bool
  @State private var creatingCustom = false
  @State private var custom: CustomCard?
  @State private var gameID: String?
  @State private var gen: Int?
  @State private var region: CardRegion?
  @State private var printedCode = ""
  @State private var physicalEdition = ""
  @State private var correcting = false
  @State private var chosenCurrency: PurchaseCurrency?
  @State private var amount = ""
  @State private var addedAt = Date()
  @State private var hasAddedAt = true
  @State private var hasDate = false
  @State private var date = Date()
  @State private var source = ""
  @State private var note = ""
  @State private var failure = ""
  private static let dateFormat: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd"
    return f
  }()
  init(library: Library, action: EntryAction, onSave: @escaping (UUID) -> Void) {
    self.library = library
    self.action = action
    self.onSave = onSave
    switch action {
    case .timeline(let entry):
      _gameID = State(initialValue: entry.game)
      _gen = State(initialValue: entry.generation)
      _region = State(initialValue: CardRegion(rawValue: entry.region))
      _showingPicker = State(initialValue: false)
    case .purchase(let r?):
      _custom = State(initialValue: r.custom)
      _gameID = State(initialValue: r.game)
      _gen = State(initialValue: r.gen)
      _region = State(initialValue: r.region)
      _printedCode = State(initialValue: r.printedCode ?? "")
      _physicalEdition = State(initialValue: r.physicalEdition ?? "")
      _correcting = State(initialValue: r.printedCode != nil)
      _chosenCurrency = State(initialValue: r.currency)
      _amount = State(initialValue: r.paidUnrecorded == true ? "" : r.currency.inputText(r.cents))
      _hasAddedAt = State(initialValue: r.addedAt != nil)
      _addedAt = State(initialValue: r.addedAt ?? Date())
      _source = State(initialValue: r.source)
      _note = State(initialValue: r.note)
      if let d = Self.dateFormat.date(from: r.acquired) {
        _date = State(initialValue: d)
        _hasDate = State(initialValue: true)
      }
    case .wish(let w?), .acquire(let w):
      _custom = State(initialValue: w.custom)
      _gameID = State(initialValue: w.game)
      _gen = State(initialValue: w.gen)
      _region = State(initialValue: w.region)
      _physicalEdition = State(initialValue: w.physicalEdition ?? "")
      _printedCode = State(initialValue: w.printedCode ?? "")
      _correcting = State(initialValue: w.printedCode != nil)
      if action.isWish || w.targetCents != nil { _chosenCurrency = State(initialValue: w.currency) }
      if action.isWish, let target = w.targetCents { _amount = State(initialValue: w.currency.inputText(target)) }
    default: break
    }
  }
  var game: Game? {
    guard let gameID else { return nil }
    if let custom, let gen { return custom.game(id: gameID, generation: gen) }
    return Game.byID[gameID]
  }
  var actualCode: String? {
    let value = printedCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    return value.isEmpty ? nil : value
  }
  var validCode: Bool {
    guard let code = actualCode else { return true }
    if let gen, game?.editions[gen]?.pressings(for: region).contains(where: { $0.code == code }) == true { return true }
    let pattern = gen == 1 ? #"^L[A-D]-[A-Z0-9]-[A-Z0-9]{5}-[A-Z0-9]{3,4}$"# : #"^L[BNP]-[A-Z0-9]{5}-[A-Z0-9]{3,4}-[A-Z0-9]$"#
    return code.range(of: pattern, options: .regularExpression) != nil
  }
  private var currency: PurchaseCurrency { chosenCurrency ?? .preferred(for: titleLanguage) }
  private var cents: Int? { currency.parse(amount) }
  private var amountIsEmpty: Bool { amount.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  private func choose(_ choice: Game) {
    let candidates = choice.editions.keys.filter { filters.isEmpty || filters.contains($0) }
    if gameID != choice.id {
      amount = ""
      hasDate = false
      date = Date()
      source = ""
      note = ""
      region = nil
      physicalEdition = ""
      printedCode = ""
      correcting = false
      gen = candidates.count == 1 ? candidates.first : nil
    } else if candidates.count == 1 && gen != candidates.first {
      gen = candidates.first
      region = nil
      physicalEdition = ""
      printedCode = ""
    }
    failure = ""
    searchFocused = false
    custom = choice.custom
    gameID = choice.id
    showingPicker = false
  }

  private struct SearchInput: Equatable {
    let query: String
    let filters: Set<Int>
    let language: GameTitleLanguage
  }
  private var searchInput: SearchInput { SearchInput(query: query, filters: filters, language: titleLanguage) }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .firstTextBaseline) {
        Text(titleLanguage.text(isSearching ? "选择游戏" : action.titleKey)).font(.title2.bold())
        Spacer()
        if isSearching {
          if completedSearch == searchInput {
            Text(titleLanguage.text(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "按名称排序 · %d 款" : "按匹配程度 · %d 款", results.count))
              .font(.caption).foregroundStyle(.secondary)
          }
        }
      }
      if isSearching {
        HStack(spacing: 8) {
          HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(titleLanguage.text("搜索游戏名、简称或实体版本"), text: $query).textFieldStyle(.plain).focused($searchFocused)
            if !query.isEmpty {
              Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(titleLanguage.text("清除搜索"))
            }
          }
          .padding(.horizontal, 9).frame(height: 32)
          .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
          .overlay(RoundedRectangle(cornerRadius: 7).stroke(searchFocused ? Color.accentColor : .primary.opacity(0.15)))
          ForEach([1, 2], id: \.self) { n in
            Button {
              if filters.contains(n) { filters.remove(n) } else { filters.insert(n) }
            } label: {
              GenerationBadge(n: n, active: filters.contains(n), isFilter: true)
            }
            .buttonStyle(.plain).accessibilityLabel(titleLanguage.text("筛选 NS%d", n))
            .accessibilityValue(titleLanguage.text(filters.contains(n) ? "已勾选" : "未勾选"))
            .help(titleLanguage.text("筛选 NS%d", n))
          }
        }
        .onAppear { searchFocused = true }
        .task(id: searchInput) {
          let input = searchInput
          if !input.query.isEmpty { try? await Task.sleep(nanoseconds: 65_000_000) }
          guard !Task.isCancelled else { return }
          var seenCustom = Set<String>()
          let customGames = (library.rows.compactMap { $0.custom == nil ? nil : $0.title } +
                             library.wishes.compactMap { $0.custom == nil ? nil : $0.title }).filter {
            seenCustom.insert($0.id).inserted && (input.filters.isEmpty || !input.filters.isDisjoint(with: $0.editions.keys)) &&
              (input.query.isEmpty || $0.name.localizedCaseInsensitiveContains(input.query))
          }
          let recorded = library.recordedEditions
          let (matches, repeated) = await Task.detached(priority: .userInitiated) {
            let matches = customGames + CatalogSearch.find(input.query, generations: input.filters, language: input.language, recordedEditions: recorded)
            var seen = Set<String>(), repeated = Set<String>()
            for game in matches {
              let title = game.displayTitle(in: input.language)
              if !seen.insert(title).inserted { repeated.insert(title) }
            }
            return (matches, repeated)
          }.value
          guard !Task.isCancelled, input == searchInput else { return }
          results = matches
          sharedTitles = repeated
          completedSearch = input
        }
        ScrollView {
          LazyVStack(spacing: 2) {
            ForEach(completedSearch == searchInput ? results : []) { g in
              Button { choose(g) } label: {
                HStack(spacing: 6) {
                  let title = g.displayTitle(in: titleLanguage)
                  VStack(alignment: .leading, spacing: 2) {
                    Text(title).lineLimit(2)
                    if sharedTitles.contains(title) && title != g.english {
                      Text(g.english).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                  }.multilineTextAlignment(.leading)
                  ForEach(g.editions.keys.sorted(), id: \.self) { n in GenerationBadge(n: n) }
                  Spacer(minLength: 2)
                  if gameID == g.id { Image(systemName: "checkmark").foregroundStyle(accent) }
                }.padding(.horizontal, 7).padding(.vertical, 5)
                 .background(gameID == g.id ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 5))
                 .contentShape(Rectangle())
              }.buttonStyle(.plain)
            }
            if completedSearch != searchInput { ProgressView().controlSize(.small).padding() }
            else if results.isEmpty { Text(titleLanguage.text("没有匹配的实体卡，试试其他名称或世代。")).foregroundStyle(.secondary).padding(12) }
          }
        }.id(query + "/" + filters.sorted().map(String.init).joined()).frame(height: 256)
      } else if let game {
        HStack {
          Text(game.displayTitle(in: titleLanguage)).font(.headline)
          Spacer()
          if action.existingID == nil {
            Button(titleLanguage.text("返回选游戏")) { showingPicker = true }
          }
        }
        HStack {
          Text(titleLanguage.text("卡带世代"))
          ForEach(game.editions.keys.sorted(), id: \.self) { n in
            Button("NS\(n)") {
              if gen != n { printedCode = ""; physicalEdition = ""; region = nil }
              gen = n
            }
              .buttonStyle(.borderedProminent).tint(gen == n ? accent : Color.gray.opacity(0.4))
          }
          if let generation = gen ?? game.editions.keys.sorted().first,
             game.editions[generation]?.hasFanCover(for: region) == true {
            Spacer()
            Button(titleLanguage.text("预览同人封面")) { previewFanCover = true }
              .popover(isPresented: $previewFanCover) {
                let sample = CopyRecord(game: game.id, gen: generation, cents: 0, region: region)
                HStack(spacing: 14) {
                  ForEach([false, true], id: \.self) { fan in
                    VStack(spacing: 8) {
                      Image(nsImage: sample.artwork(parody: fan, layout: coverLayout, language: titleLanguage).image).resizable()
                        .interpolation(.high).scaledToFit().frame(width: 165, height: 244)
                      Text(titleLanguage.text(fan ? "同人封面" : "原版封面")).font(.caption)
                    }
                  }
                }.padding(16)
              }
          }
        }
        if let gen, let edition = game.editions[gen] {
          Picker(titleLanguage.text("卡带地区"), selection: $region) {
            Text(titleLanguage.text("其他／未记录")).tag(nil as CardRegion?)
            ForEach(CardRegion.allCases, id: \.self) { market in
              Text(titleLanguage.text(market.name)).tag(Optional(market))
            }
          }
          .onChange(of: region) { _ in printedCode = "" }
          editionField(for: edition, gameID: game.id, gen: gen)
          Group {
            HStack {
              Text(titleLanguage.text(edition.type(for: region, code: actualCode).name))
              if let package = edition.regionalPresentation(for: region)?.package {
                Text(titleLanguage.text(package))
              }
              Spacer()
              Text(actualCode ?? edition.label(for: region)).font(.system(.caption, design: .monospaced))
            }.foregroundStyle(.secondary)
            if region != nil && edition.pressings(for: region).isEmpty {
              Text(titleLanguage.text("该地区暂无发行记录，可按手中实卡填写。")).font(.caption).foregroundStyle(.secondary)
            } else if actualCode == nil && edition.label(for: region).contains("XXXXX") {
              Text(titleLanguage.text("X 表示待确认的编号。")).font(.caption).foregroundStyle(.secondary)
            }
            let codes = Set(edition.pressings(for: region).compactMap(\.code)).sorted()
            if codes.count > 1 {
              Menu(titleLanguage.text("选取已收录的卡面编号")) {
                ForEach(codes, id: \.self) { code in
                  Button(code) { printedCode = code }
                }
              }
            }
            DisclosureGroup(titleLanguage.text("按实卡校正编号"), isExpanded: $correcting) {
              TextField(titleLanguage.text("输入卡面完整编号"), text: $printedCode)
                .textFieldStyle(.roundedBorder)
              if !validCode { Text(titleLanguage.text("请按卡面格式填写完整编号。")).font(.caption).foregroundStyle(.red) }
            }.font(.caption)
          }
        }
        if !action.isWish, action.existingID == nil, let gen,
          let last = library.rows.last(where: { $0.game == game.id && $0.gen == gen && $0.region == region
            && PhysicalEdition.key($0.physicalEdition) == PhysicalEdition.key(physicalEdition) })
        {
          Text(titleLanguage.text("已收藏这个版本，上次入手 %@。可再记录一张。", last.price(in: titleLanguage))).font(.caption).foregroundStyle(
            .secondary)
        }
        if case .acquire(let wish) = action, let target = wish.targetCents {
          LabeledContent(titleLanguage.text("目标价"), value: wish.currency.price(target, in: titleLanguage))
            .foregroundStyle(.secondary)
        }
        LabeledContent(titleLanguage.text(action.isWish ? "目标价（选填）" : "入手价")) {
          HStack(spacing: 8) {
            Picker(titleLanguage.text("币种"), selection: Binding(get: { currency }, set: { chosenCurrency = $0 })) {
              ForEach(PurchaseCurrency.allCases, id: \.self) { option in
                Text(verbatim: option.label(in: titleLanguage)).tag(option)
              }
            }.labelsHidden().fixedSize()
            TextField(titleLanguage.text("选填"), text: $amount).frame(width: 110)
              .accessibilityLabel(titleLanguage.text(action.isWish ? "目标价" : "入手价"))
          }
        }
        if !amountIsEmpty && cents == nil {
          Text(titleLanguage.text(currency.wholeUnits ? "请输入整数金额。" : "请输入有效金额，最多两位小数。"))
            .font(.caption).foregroundStyle(.red)
        }
        if !action.isWish {
          HStack {
            Text(titleLanguage.text("上架时间"))
            if hasAddedAt {
              DatePicker(titleLanguage.text("上架时间"), selection: $addedAt,
                         displayedComponents: [.date, .hourAndMinute]).labelsHidden()
                .environment(\.locale, Locale(identifier: titleLanguage.rawValue))
              Button { hasAddedAt = false } label: { Image(systemName: "xmark.circle.fill") }
                .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(titleLanguage.text("清除日期"))
            } else {
              Button(titleLanguage.text("选择日期")) { hasAddedAt = true }
            }
          }
          PurchaseDateField(hasDate: $hasDate, date: $date, language: titleLanguage)
          TextField(titleLanguage.text("购买渠道（选填）"), text: $source)
          TextField(titleLanguage.text("备注（选填）"), text: $note, axis: .vertical).lineLimit(1...3)
        }
      }
      if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
      HStack {
        if isSearching { Button { creatingCustom = true } label: { Label(titleLanguage.text("自定义卡带"), systemImage: "plus") } }
        Spacer()
        Button(titleLanguage.text("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
        if !isSearching {
          Button(titleLanguage.text("保存"), action: save)
            .keyboardShortcut(.defaultAction)
            .disabled(game == nil || gen == nil || (cents == nil && !amountIsEmpty) || !validCode)

        }
      }
    }.textFieldStyle(.roundedBorder).padding(24).frame(width: 560)
    .sheet(isPresented: $creatingCustom) {
      CustomCardEntry(language: titleLanguage, name: query, generation: filters.sorted().first ?? 1) { card in
        filters = []; choose(card)
      }
    }
  }
  private func editionField(for edition: CardEdition, gameID: String, gen: Int) -> some View {
    let known = edition.physicalEditions.map(\.name)
    let knownKeys = Set(known.map { PhysicalEdition.key($0) })
    let other = (library.recordedEditions[gameID]?[gen] ?? []).filter { !knownKeys.contains(PhysicalEdition.key($0)) }.sorted()
    return HStack {
      Text(titleLanguage.text("实体版本"))
      TextField(titleLanguage.text("输入实体版本名称（选填）"), text: $physicalEdition)
      if !known.isEmpty || !other.isEmpty {
        Menu(titleLanguage.text("选择版本")) {
          ForEach(known + other, id: \.self) { name in
            Button(name) { physicalEdition = name }
          }
        }.fixedSize()
      }
    }
  }

  private func save() {
    guard let gameID, let gen else { return }
    do {
      if case .wish(let original) = action {
        guard amountIsEmpty || cents != nil else { return }
        let wish = WishRecord(id: original?.id ?? UUID(), game: gameID, gen: gen, custom: custom, region: region,
                              physicalEdition: PhysicalEdition.trimmed(physicalEdition), printedCode: actualCode,
                              targetCents: cents, currency: currency)
        try library.saveWish(wish)
        onSave(wish.id)
        return
      }
      guard cents != nil || amountIsEmpty else { return }
      let row = CopyRecord(id: action.existingID ?? UUID(), game: gameID, gen: gen, custom: custom, cents: cents ?? 0, paidUnrecorded: amountIsEmpty ? true : nil,
                           currency: currency, region: region, printedCode: actualCode,
                           physicalEdition: PhysicalEdition.trimmed(physicalEdition),
                           addedAt: hasAddedAt ? addedAt : nil,
                           acquired: hasDate ? Self.dateFormat.string(from: date) : "", source: source, note: note)
      if case .acquire(let wish) = action {
        try library.acquire(wish, as: row)
      } else {
        try library.save(row)
      }
      onSave(row.id)
    } catch { failure = error.localizedDescription }
  }

}

private struct GenerationBadge: View {
  let n: Int
  var active = true
  var isFilter = false
  @Environment(\.colorScheme) private var scheme
  var body: some View {
    let darkInk = n == 1 ? Color(red: 0.39, green: 0.81, blue: 0.95) : Color(red: 1, green: 0.63, blue: 0.46)
    let lightInk = n == 1 ? Color(red: 0.02, green: 0.37, blue: 0.53) : Color(red: 0.64, green: 0.23, blue: 0.09)
    let color = scheme == .light ? lightInk : darkInk
    HStack(spacing: 4) {
      if isFilter { Image(systemName: active ? "checkmark.circle.fill" : "circle").font(.caption2) }
      Text("NS\(n)").font(.system(size: isFilter ? 12 : 10, weight: .semibold, design: .rounded))
    }
    .foregroundStyle(color)
    .padding(.horizontal, isFilter ? 9 : 5)
    .frame(height: isFilter ? 32 : 17)
    .background(color.opacity(active ? 0.17 : 0.035), in: RoundedRectangle(cornerRadius: isFilter ? 7 : 4))
    .overlay(RoundedRectangle(cornerRadius: isFilter ? 7 : 4).stroke(color.opacity(active ? 0.6 : 0.28)))
  }
}
