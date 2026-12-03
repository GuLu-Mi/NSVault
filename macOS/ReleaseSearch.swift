import AppKit
import SwiftUI

struct ReleaseSearch: View {
    let editions: [String: [Release]]
    let language: GameTitleLanguage
    let choose: (Release) -> Void
    @State private var query = ""
    @State private var results: ReleaseSearchResults?
    @FocusState private var focused: Bool

    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(language.text("搜索游戏名或简称"), text: $query)
                .textFieldStyle(.roundedBorder).focused($focused)
                .onSubmit {
                    if results?.term == term, let first = results?.rows.first { choose(first.release) }
                }
            if !term.isEmpty {
                if let results, results.term == term {
                    if results.rows.isEmpty {
                        Text(language.text("当前地区和世代没有匹配的发售记录")).foregroundStyle(.secondary)
                    } else {
                        ReleaseSearchTable(results: results, language: language, choose: choose)
                            .frame(height: min(275, CGFloat(results.rows.count) * ReleaseSearchTable.rowHeight))
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
            }
        }.padding(12).frame(width: 350)
            .onAppear { focused = true }
            .task(id: term) {
                let input = term
                guard !input.isEmpty else { results = nil; return }
                do { try await Task.sleep(nanoseconds: 140_000_000) } catch { return }
                let next = await ReleaseSearchWorker.shared.search(input, editions: editions, language: language)
                guard !Task.isCancelled, let next else { return }
                results = next
            }
    }
}

private final class ReleaseSearchResults {
    struct Row {
        let release: Release
        let title: String
        let detail: String
    }

    let term: String
    let rows: [Row]
    init(term: String, rows: [Row]) {
        self.term = term
        self.rows = rows
    }
}

// Typing starts a new view task. Keep its cancellation when searching off the main actor,
// and finish preparing the localized strings before the table starts scrolling.
private actor ReleaseSearchWorker {
    static let shared = ReleaseSearchWorker()

    func search(_ term: String, editions: [String: [Release]], language: GameTitleLanguage) -> ReleaseSearchResults? {
        guard !Task.isCancelled else { return nil }
        let games = CatalogSearch.find(term, generations: [], language: language)
        var rows: [ReleaseSearchResults.Row] = []
        for game in games {
            guard !Task.isCancelled else { return nil }
            guard let releases = editions[game.id] else { continue }
            let title = game.displayTitle(in: language)
            for release in releases {
                let market = release.market == "CHT" ? "港台版" : release.region?.name ?? "地区未记录"
                let detail = "NS\(release.gen) · \(language.text(market)) · \(release.date)"
                rows.append(.init(release: release, title: title, detail: detail))
            }
        }
        return Task.isCancelled ? nil : ReleaseSearchResults(term: term, rows: rows)
    }
}

private struct ReleaseSearchTable: NSViewRepresentable {
    static let rowHeight: CGFloat = 52
    let results: ReleaseSearchResults
    let language: GameTitleLanguage
    let choose: (Release) -> Void

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var list: ReleaseSearchTable
        init(_ list: ReleaseSearchTable) { self.list = list }

        func numberOfRows(in tableView: NSTableView) -> Int { list.results.rows.count }

        func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
            let cell = tableView.makeView(withIdentifier: ReleaseSearchCell.reuseID, owner: nil) as? ReleaseSearchCell
                ?? ReleaseSearchCell()
            let item = list.results.rows[row]
            cell.configure(item)
            cell.press = { [weak self] in self?.list.choose(item.release) }
            return cell
        }

        @objc func activate(_ table: NSTableView) {
            let row = table.clickedRow
            if list.results.rows.indices.contains(row) { list.choose(list.results.rows[row].release) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = ReleaseResultsTableView()
        table.style = .plain
        table.headerView = nil
        table.backgroundColor = .clear
        table.usesAutomaticRowHeights = false
        table.rowHeight = Self.rowHeight
        table.intercellSpacing = .zero
        table.gridStyleMask = .solidHorizontalGridLineMask
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        let column = NSTableColumn(identifier: .init("release"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.target = context.coordinator
        table.action = #selector(Coordinator.activate(_:))
        table.setAccessibilityLabel(language.text("搜索卡带"))
        table.setAccessibilityIdentifier("release-search-results")
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = table
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        let previous = coordinator.list.results
        coordinator.list = self
        guard previous !== results, let table = scroll.documentView as? NSTableView else { return }
        table.deselectAll(nil)
        table.reloadData()
        table.scrollRowToVisible(0)
    }
}

private final class ReleaseResultsTableView: NSTableView {
    override func keyDown(with event: NSEvent) {
        // Once focus moves from the search field into the table, accept its highlighted row.
        if [36, 76, 49].contains(event.keyCode), selectedRow >= 0,
           let cell = view(atColumn: 0, row: selectedRow, makeIfNecessary: true) as? ReleaseSearchCell {
            cell.press?()
        } else {
            super.keyDown(with: event)
        }
    }
}

private final class ReleaseSearchCell: NSTableCellView {
    static let reuseID = NSUserInterfaceItemIdentifier("release-search-row")
    private let name = NSTextField(wrappingLabelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    var press: (() -> Void)?

    init() {
        super.init(frame: .zero)
        identifier = Self.reuseID
        name.font = .systemFont(ofSize: NSFont.systemFontSize)
        name.maximumNumberOfLines = 2
        name.lineBreakMode = .byTruncatingTail
        detail.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingTail
        addSubview(name)
        addSubview(detail)
        name.setAccessibilityElement(false)
        detail.setAccessibilityElement(false)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(_ item: ReleaseSearchResults.Row) {
        name.stringValue = item.title
        detail.stringValue = item.detail
        setAccessibilityLabel(item.title + ", " + item.detail)
    }

    override func layout() {
        super.layout()
        let width = max(0, bounds.width - 8)
        detail.frame = NSRect(x: 4, y: 2, width: width, height: 14)
        name.frame = NSRect(x: 4, y: 17, width: width, height: 32)
    }

    override func accessibilityPerformPress() -> Bool {
        guard let press else { return false }
        press()
        return true
    }
}
