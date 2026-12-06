import SwiftUI

/// The sidebar keeps just the visible rows and reuses their thumbnail and text views.
struct CollectionTable: NSViewRepresentable {
  let rows: [CopyRecord]
  let selectedID: UUID?
  let parody: Bool
  let layout: CoverLayout
  let language: GameTitleLanguage
  let select: (CopyRecord) -> Void
  let details: (CopyRecord) -> Void
  let edit: (CopyRecord) -> Void
  let remove: (CopyRecord) -> Void

  final class Table: NSTableView {
    var rowMenu: ((Int) -> NSMenu?)?
    override func menu(for event: NSEvent) -> NSMenu? {
      rowMenu?(row(at: convert(event.locationInWindow, from: nil)))
    }
  }

  final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    var list: CollectionTable
    var synchronizing = false
    fileprivate var presentations: [UUID: CollectionCell.Content] = [:]
    init(_ list: CollectionTable) { self.list = list }

    func numberOfRows(in tableView: NSTableView) -> Int { list.rows.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
      let cell = tableView.makeView(withIdentifier: CollectionCell.reuseID, owner: nil) as? CollectionCell ?? CollectionCell()
      let item = list.rows[row]
      let content: CollectionCell.Content
      if let cached = presentations[item.id] {
        content = cached
      } else {
        content = CollectionCell.Content(item, language: list.language, parody: list.parody, layout: list.layout)
        presentations[item.id] = content
      }
      cell.configure(content)
      return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
      let id = NSUserInterfaceItemIdentifier("collection-row")
      if let view = tableView.makeView(withIdentifier: id, owner: nil) as? CollectionRow { return view }
      let view = CollectionRow()
      view.identifier = id
      return view
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
      guard !synchronizing, let table = notification.object as? NSTableView,
            list.rows.indices.contains(table.selectedRow) else { return }
      list.select(list.rows[table.selectedRow])
    }

    func tableView(_ tableView: NSTableView, selectionIndexesForProposedSelection proposed: IndexSet) -> IndexSet {
      if proposed.isEmpty, let id = list.selectedID, let index = list.rows.firstIndex(where: { $0.id == id }) {
        return IndexSet(integer: index)
      }
      return proposed
    }

    @objc func clicked(_ table: NSTableView) {
      if list.rows.indices.contains(table.clickedRow) { list.select(list.rows[table.clickedRow]) }
    }

    func menu(for row: Int) -> NSMenu? {
      guard list.rows.indices.contains(row) else { return nil }
      let menu = NSMenu()
      let record = list.rows[row]
      func add(_ key: String, _ selector: Selector) {
        let item = menu.addItem(withTitle: list.language.text(key), action: selector, keyEquivalent: "")
        item.target = self
        item.representedObject = record.id as NSUUID
      }
      add("卡带详情", #selector(showDetails))
      add("编辑卡带", #selector(editCopy))
      menu.addItem(.separator())
      add("删除卡带", #selector(deleteCopy))
      return menu
    }

    private func record(_ sender: NSMenuItem) -> CopyRecord? {
      guard let id = sender.representedObject as? UUID else { return nil }
      return list.rows.first { $0.id == id }
    }
    @objc private func showDetails(_ sender: NSMenuItem) { if let item = record(sender) { list.details(item) } }
    @objc private func editCopy(_ sender: NSMenuItem) { if let item = record(sender) { list.edit(item) } }
    @objc private func deleteCopy(_ sender: NSMenuItem) { if let item = record(sender) { list.remove(item) } }
  }

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  func makeNSView(context: Context) -> NSScrollView {
    let table = Table()
    table.headerView = nil
    table.style = .plain
    table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
    table.intercellSpacing = .zero
    table.rowHeight = CartridgeThumbnailSize.listHeight + 12
    table.usesAutomaticRowHeights = false
    table.backgroundColor = .clear
    table.focusRingType = .none
    // A search can hide the copy currently shown on the shelf.
    table.allowsEmptySelection = true
    let column = NSTableColumn(identifier: .init("collection"))
    column.resizingMask = .autoresizingMask
    table.addTableColumn(column)
    table.dataSource = context.coordinator
    table.delegate = context.coordinator
    table.target = context.coordinator
    table.action = #selector(Coordinator.clicked(_:))
    table.rowMenu = { [weak coordinator = context.coordinator] in coordinator?.menu(for: $0) }
    table.setAccessibilityLabel(language.text("陈列架"))
    let scroll = NSScrollView()
    scroll.wantsLayer = true
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.documentView = table
    return scroll
  }

  func updateNSView(_ scroll: NSScrollView, context: Context) {
    guard let table = scroll.documentView as? Table else { return }
    let coordinator = context.coordinator
    let old = coordinator.list
    let reload = old.rows != rows || old.language != language || old.layout != layout || old.parody != parody
    coordinator.synchronizing = true
    defer { coordinator.synchronizing = false }
    coordinator.list = self
    if reload {
      coordinator.presentations.removeAll(keepingCapacity: true)
      table.setAccessibilityLabel(language.text("陈列架"))
      table.reloadData()
    }
    if table.selectedRow >= 0, rows.indices.contains(table.selectedRow),
       rows[table.selectedRow].id == selectedID { return }
    if let id = selectedID, let index = rows.firstIndex(where: { $0.id == id }) {
      table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
    } else if table.selectedRow >= 0 {
      table.deselectAll(nil)
    }
  }
}

private final class CollectionRow: NSTableRowView {
  override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
  override func drawSelection(in dirtyRect: NSRect) {
    NSColor(srgbRed: 1, green: 0.34, blue: 0.31, alpha: 0.16).setFill()
    NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 1.5), xRadius: 6, yRadius: 6).fill()
  }
}

private final class CollectionCell: NSTableCellView {
  static let reuseID = NSUserInterfaceItemIdentifier("collection-copy")
  private let thumbnail = NSImageView()
  private let name = NSTextField(labelWithString: "")
  private let price = NSTextField(labelWithString: "")
  private var artwork: CardArtwork?
  private var job: Operation?

  init() {
    super.init(frame: .zero)
    identifier = Self.reuseID
    thumbnail.imageScaling = .scaleProportionallyUpOrDown
    thumbnail.setAccessibilityElement(false)
    name.font = .systemFont(ofSize: 13, weight: .medium)
    name.maximumNumberOfLines = 2
    name.lineBreakMode = .byTruncatingTail
    price.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    price.textColor = .secondaryLabelColor
    price.lineBreakMode = .byTruncatingTail
    for item in [thumbnail, name, price] { addSubview(item) }
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
  deinit { job?.cancel() }

  struct Content {
    let name: String
    let price: String
    let artwork: CardArtwork

    init(_ item: CopyRecord, language: GameTitleLanguage, parody: Bool, layout: CoverLayout) {
      name = item.title.displayTitle(in: language)
      price = ["NS\(item.gen)", item.physicalEdition, item.price(in: language)].compactMap { $0 }.joined(separator: " · ")
      artwork = item.artwork(parody: parody, layout: layout, language: language)
    }
  }

  func configure(_ content: Content) {
    name.stringValue = content.name
    price.stringValue = content.price
    let next = content.artwork
    if next != artwork {
      job?.cancel()
      artwork = next
      thumbnail.image = nil
      job = ShelfImages.loadThumbnail(next) { [weak self] image in
        guard let self, self.artwork == next else { return }
        self.thumbnail.image = image
      }
    }
    needsLayout = true
  }

  override func layout() {
    super.layout()
    let height = CartridgeThumbnailSize.listHeight
    thumbnail.frame = NSRect(x: 7, y: (bounds.height - height) / 2,
                             width: CartridgeThumbnailSize.width(forHeight: height), height: height)
    let x = thumbnail.frame.maxX + 10
    let width = max(1, bounds.width - x - 6)
    let titleHeight = min(32, ceil(name.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 32)).height ?? 16))
    let priceHeight: CGFloat = 14
    let bottom = floor((bounds.height - titleHeight - 3 - priceHeight)/2)
    price.frame = NSRect(x: x, y: bottom, width: width, height: priceHeight)
    name.frame = NSRect(x: x, y: bottom + priceHeight + 3, width: width, height: titleHeight)
  }
}
