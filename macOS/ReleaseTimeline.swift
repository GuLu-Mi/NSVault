import SwiftUI
import AppKit
import Combine

private let isoDay: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter
}()
private var dateStrings: [Int: String] = [:]
func stamp(_ day: Double) -> String {
    let number = Int(floor(day))
    if let cached = dateStrings[number] { return cached }
    let value = isoDay.string(from: Date(timeIntervalSince1970: Double(number) * 86400))
    dateStrings[number] = value
    return value
}
private func localToday() -> Double {
    let components = Calendar(identifier: .gregorian).dateComponents(in: .current, from: Date())
    return floor(isoDay.date(from: String(format: "%04d-%02d-%02d", components.year!, components.month!, components.day!))!.timeIntervalSince1970 / 86400)
}
var asOf: Double { Timeline.referenceDay }
let minSpan = 7.0
var minDay: Double { min(ReleaseCatalog.shared.firstDay, asOf) - 5 }
var maxDay: Double { max(ReleaseCatalog.shared.lastDay, asOf) + 8 }
var maxSpan: Double { maxDay - minDay }

struct Release: Identifiable, Equatable {
    let date: String
    let day: Double
    let gameID: String
    let gen: Int
    let market: String
    let source: String
    let original: String
    var region: CardRegion? { CardRegion(rawValue: market) }
    var title: String { Game.byID[gameID]?.displayTitle(in: .current) ?? original }
    var id: String { "\(gameID).\(gen).\(market)" }
    let symbol = "gamecontroller"
    var entry: CollectionEntryLink { .init(game: gameID, generation: gen, region: market) }

    private static let distributionOrder: [CardRegion] = [.japan, .america, .europe, .hongKongTaiwan, .korea, .asia, .australia, .china]
    static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()
    static func calendarDay(_ stored: Date) -> Date {
        if utcCalendar.startOfDay(for: stored) == stored { return stored }
        let local = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: stored)
        return utcCalendar.date(from: local) ?? stored
    }
    static func availableRegions(game: Game, generation: Int, saved: CardRegion?) -> [CardRegion] {
        let releases = regionalDates(game: game.id, generation: generation)
        var result = distributionOrder.filter { region in
            game.custom != nil || game.editions[generation]?.releases[region.rawValue] != nil ||
            game.editions[generation]?.physicalEditions.contains { $0.markets?.contains(region.rawValue) == true } == true ||
            releases.contains { $0.market == region.rawValue }
        }
        if let saved, !result.contains(saved) { result.append(saved) }
        return result
    }
    static func shelfDate(game: String, generation: Int, region: CardRegion?) -> Date? {
        let releases = regionalDates(game: game, generation: generation)
        for candidate in region.map({ [$0] }) ?? distributionOrder {
            if let row = releases.first(where: { $0.market == candidate.rawValue }) {
                return Date(timeIntervalSince1970: row.day * 86400)
            }
        }
        return nil
    }
    static func regionalDates(game: String, generation: Int) -> [Release] {
        ReleaseCatalog.shared.byGame[game, default: []].filter { $0.gen == generation }
            .sorted { ($0.date, $0.market) < ($1.date, $1.market) }
    }
}

private struct ReleaseCatalog {
    static let shared = ReleaseCatalog()
    let markets: [String: [Release]]
    let byGame: [String: [Release]]
    let firstDay, lastDay: Double
    static let sheets = ["1FNyvbbU64Pb9lheg28gC_5fMalIYJ0aD763T7M1QqF0", "1LEIJUOanvkKq9kv1fSOnD40GdE1Jt5LzSYsg8yAPmb8"]
    init() {
        struct Row: Decodable { let game, date, market: String; let gen: Int; let source: String? }
        let url = Bundle.main.url(forResource: "release-dates", withExtension: "json", subdirectory: "Catalog")
        let rows = url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([Row].self, from: $0) } ?? []
        var days: [String: Double] = [:], byMarket: [String: [Release]] = [:], earliest: [String: Release] = [:]
        for row in rows {
            guard let game = Game.byID[row.game], game.editions[row.gen] != nil else { continue }
            if days[row.date] == nil { days[row.date] = isoDay.date(from: row.date).map { $0.timeIntervalSince1970 / 86400 } }
            guard let day = days[row.date] else { continue }
            let item = Release(date: row.date, day: day, gameID: game.id, gen: row.gen, market: row.market,
                               source: row.source ?? "https://docs.google.com/spreadsheets/d/\(Self.sheets[row.gen-1])/edit",
                               original: game.english)
            byMarket[row.market, default: []].append(item)
            let key = "\(game.id).\(row.gen)"
            // For a simultaneous launch display Japan first, then a stable market code.
            if let other = earliest[key], (other.day, other.market != "JPN" ? 1 : 0, other.market) <= (day, item.market != "JPN" ? 1 : 0, item.market) { continue }
            earliest[key] = item
        }
        byGame = Dictionary(grouping: byMarket.values.joined(), by: \.gameID)
        byMarket["*"] = earliest.values.sorted { ($0.day,$0.id) < ($1.day,$1.id) }
        markets = byMarket
        firstDay = days.values.min() ?? asOf
        lastDay = days.values.max() ?? asOf
    }
}

private final class ReleaseImages: ObservableObject {
    let objectWillChange = ObservableObjectPublisher()
    private var pending = Set<String>()

    func image(for artwork: CardArtwork) -> NSImage? {
        if let image = artwork.cachedImage(thumbnail: true) { return image }
        let key = artwork.cacheKey as String
        if pending.insert(key).inserted {
            _ = ShelfImages.loadThumbnail(artwork) { [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    self?.pending.remove(key)
                    self?.objectWillChange.send()
                }
            }
        }
        return nil
    }
}

final class Timeline: ObservableObject {
    static private(set) var referenceDay = localToday()
    func updateToday() {
        let today = localToday()
        guard Self.referenceDay != today else { return }
        Self.referenceDay = today
        changeMarket(market)
        locate(center)
    }
    @Published var center = asOf
    @Published var span = 21.0
    @Published private(set) var generation = 0
    @Published private(set) var market = "*"
    @Published var active: Release?
    @Published var group: [Release] = []
    private(set) var index: TreeIndex
    private(set) var filtered: [Release] = []
    private(set) var editionsByGame: [String: [Release]] = [:]
    var start: Double { center - span/2 }
    var todayLabel: String { GameTitleLanguage.current.text("今天") + " " + stamp(asOf).suffix(5) }
    var emptyLabel: String { GameTitleLanguage.current.text("这段时间暂无卡带") }
    init() {
        Self.referenceDay = localToday()
        index = TreeIndex(ReleaseCatalog.shared.markets["*"] ?? [])
        span = min(span, maxSpan)
        filter(0)
        locate(active?.day ?? asOf)
    }
    func changeMarket(_ value: String) {
        market = value
        index = TreeIndex(ReleaseCatalog.shared.markets[value] ?? [])
        filter(generation)
    }
    func filter(_ gen: Int) {
        generation = gen
        filtered = index.dates[gen].flatMap(\.editions)
        editionsByGame = Dictionary(grouping: filtered, by: \.gameID)
        active = filtered.min { abs($0.day-center) < abs($1.day-center) }
        if let active, abs(active.day-center) > span/2 { locate(active.day) }
    }
    func locate(_ day: Double) { center = min(maxDay-span/2,max(minDay+span/2,day)) }
    func zoom(_ value: Double, anchor: Double = 0.5) {
        let spot = start + anchor * span
        span = min(maxSpan, max(minSpan, value))
        locate(spot + (0.5-anchor)*span)
    }
    func countLabel(_ n: Int) -> String { GameTitleLanguage.current.text("%d 张卡带", n) }
    func period(_ rows: [Release]) -> String {
        let first = rows[0].date, last = rows[rows.count-1].date
        if first == last { return String(first.suffix(5)) }
        if rows[rows.count-1].day - rows[0].day <= 6 { return String(first.suffix(5)) + "–" + String(last.suffix(2)) }
        if first.prefix(7) == last.prefix(7) { return String(first.prefix(7)) }
        return String(first.prefix(4))
    }
    func reveal(_ release: Release) {
        zoom(min(span, 21))
        locate(release.day)
        active = release
    }

    func expand(_ rows: [Release]) {
        let first = rows[0].day, last = rows[rows.count-1].day
        if first == last { group = rows; return }
        if !rows.contains(where: { $0.id == active?.id }) { active = rows[0] }
        zoom(max(minSpan,last-first+2)); locate((first+last)/2)
    }
}

struct VaultReleasePage: View {
    let language: GameTitleLanguage
    let fanCovers: Bool
    @AppStorage("coverLayout") private var coverLayout: CoverLayout = .overlay
    let wished: Set<WishVersion>
    let addWish: (Release, CardRegion?) -> Void
    let back: () -> Void
    let showDetail: (Release) -> Void
    let add: (CollectionEntryLink) -> Void
    @State private var searching = false
    @StateObject private var model = Timeline()
    @StateObject private var covers = ReleaseImages()

    private func cover(_ release: Release) -> NSImage? {
        guard let game = Game.byID[release.gameID] else { return nil }
        return covers.image(for: game.artwork(gen: release.gen, region: release.region,
                                             parody: fanCovers, layout: coverLayout, language: language))
    }

    private func marketName(_ code: String) -> String {
        language.text(CardRegion(rawValue: code)?.name ?? (code == "CHT" ? "港台版" : "各地区最早发售"))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button(action: back) { Image(systemName: "chevron.backward") }.accessibilityLabel(language.text("返回"))
                Text(language.text("发售时间线")).font(.title.bold())
                Spacer()
                Button { searching.toggle() } label: {
                    Label(language.text("搜索卡带"), systemImage: "magnifyingglass")
                }.keyboardShortcut("f").accessibilityIdentifier("timeline-search")
                    .popover(isPresented: $searching, arrowEdge: .bottom) {
                        ReleaseSearch(editions: model.editionsByGame, language: language) { release in
                            model.reveal(release)
                            searching = false
                        }.id(model.market + String(model.generation) + language.rawValue)
                    }
                Picker(language.text("卡带地区"), selection: Binding(get: {model.market}, set: model.changeMarket)) {
                    ForEach(["*"] + ReleaseCatalog.shared.markets.keys.filter { $0 != "*" }.sorted(), id: \.self) { key in
                        Text(marketName(key)).tag(key)
                    }
                }.labelsHidden().fixedSize()
                Picker(language.text("卡带世代"), selection: Binding(get: {model.generation}, set: model.filter)) {
                    Text(language.text("全部")).tag(0); Text("NS1").tag(1); Text("NS2").tag(2)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 154)
            }
            VStack(spacing: 0) {
                HStack {
                    Text(stamp(model.start) + " — " + stamp(model.start+model.span)).monospacedDigit()
                    Spacer()
                    Button(language.text("今天")) { model.zoom(21); model.locate(asOf) }
                    Button { model.zoom(model.span*1.7) } label: { Image(systemName: "minus") }.disabled(model.span >= maxSpan)
                    Slider(value: Binding(get: { log(maxSpan/model.span) }, set: { model.zoom(maxSpan/exp($0)) }), in: 0...log(maxSpan/minSpan)).frame(width: 80).accessibilityLabel(language.text("缩放"))
                    Button { model.zoom(model.span/1.7) } label: { Image(systemName: "plus") }.disabled(model.span <= minSpan)
                    Button(language.text("全览")) { model.zoom(maxSpan) }
                }.padding(12)
                Divider()
                Track(model: model, cover: cover).frame(maxHeight: .infinity)
                Divider()
                HStack {
                    Text(String(stamp(minDay).prefix(7)))
                    GeometryReader { geo in
                        Canvas { ctx, size in
                            let w = size.width, h = size.height
                            for group in model.index.dates[model.generation] {
                                let x = (group.firstDay-minDay)/maxSpan*w
                                ctx.fill(Path(CGRect(x:x,y:h/2-3,width:1,height:6)), with: .color(Color(nsColor:group.firstDay > asOf ? copper : pine).opacity(0.5)))
                            }
                            let box = CGRect(x:(model.start-minDay)/maxSpan*w,y:1,width:max(4,model.span/maxSpan*w),height:h-2)
                            let path = Path(roundedRect:box,cornerRadius:3)
                            ctx.fill(path,with:.color(.accentColor.opacity(0.12)))
                            ctx.stroke(path,with:.color(.accentColor),lineWidth:1.3)
                        }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged { model.locate(minDay+$0.location.x/max(1,geo.size.width)*maxSpan) })
                    }.frame(height:19)
                    Text(String(stamp(maxDay).prefix(7)))
                }.font(.caption.monospacedDigit()).foregroundStyle(.secondary).padding(10)
            }.background(Color(nsColor:.controlBackgroundColor), in:RoundedRectangle(cornerRadius:12))
                .clipShape(RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).strokeBorder(.primary.opacity(0.13)).allowsHitTesting(false))
            HStack {
                Text(model.countLabel(model.filtered.count))
                Text("·")
                Text(language.text("资料截至 %@","2026-12-03"))
                Spacer()
                Circle().fill(Color(nsColor:pine)).frame(width:7,height:7); Text(language.text("已发售"))
                Circle().stroke(Color(nsColor:copper),lineWidth:1.5).frame(width:7,height:7); Text(language.text("预计发售"))
            }.font(.caption).foregroundStyle(.secondary)
            if let r = model.active {
                HStack(spacing:14) {
                    Button { showDetail(r) } label: {
                        Group {
                            if let image = cover(r) { Image(nsImage:image).resizable().scaledToFit() }
                            else { Image(systemName:r.symbol).font(.title).foregroundStyle(.secondary) }
                        }.frame(width:CartridgeThumbnailSize.width(forHeight: 66),height:66).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(language.text("卡带详情")).accessibilityLabel(language.text("卡带详情")+" · "+r.title)
                        .accessibilityIdentifier("timeline-cover")
                    VStack(alignment:.leading,spacing:4) {
                        Text("NS\(r.gen)  ·  "+marketName(r.market)+"  ·  "+r.date).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        Text(r.title).font(.title3.bold()).lineLimit(2)
                        if let url = URL(string:r.source) { Link(language.text("查看发售来源"),destination:url).font(.caption) }
                    }
                    Spacer()
                    wishButton(r)
                    Button { add(r.entry) } label: { Label(language.text("添加到收藏"),systemImage:"plus") }.buttonStyle(.borderedProminent).accessibilityIdentifier("timeline-add")
                }.padding(12).frame(maxWidth:.infinity,minHeight:90).background(.primary.opacity(0.045), in:RoundedRectangle(cornerRadius:11))
            }
        }.padding(18).background(Color(nsColor:.windowBackgroundColor))
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in model.updateToday() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.updateToday() }
            .sheet(isPresented: Binding(get:{ !model.group.isEmpty },set:{ if !$0 { model.group = [] } })) {
                VStack(alignment:.leading) {
                    HStack { Text(model.group.first?.date ?? "").font(.headline); Spacer(); Button(language.text("关闭")) { model.group = [] }.keyboardShortcut(.cancelAction) }
                    List(model.group) { r in
                        Button { model.active = r; model.group = [] } label: {
                            HStack { Text(r.title); Spacer(); Text("NS\(r.gen)").foregroundStyle(.secondary) }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }.padding().frame(width:460,height:340)
            }
    }
    @ViewBuilder private func wishButton(_ release: Release) -> some View {
        let regions: [CardRegion?] = release.market == "CHT" ? [.hongKongTaiwan, .hongKong, .taiwan] : [release.region]
        let saved = regions.map { wished.contains(WishVersion(game: release.gameID, gen: release.gen, region: $0)) }
        let complete = saved.allSatisfy { $0 }
        let label = Label(language.text(complete ? "已在心愿单" : "加入心愿单"), systemImage: complete ? "heart.fill" : "heart")
        if regions.count == 1 {
            Button { addWish(release, regions[0]) } label: { label }
                .disabled(complete).accessibilityIdentifier("timeline-wish")
        } else {
            Menu {
                ForEach(Array(regions.enumerated()), id: \.offset) { index, region in
                    Button { addWish(release, region) } label: {
                        Label(language.text(region?.name ?? "地区未记录"), systemImage: saved[index] ? "checkmark" : "heart")
                    }.disabled(saved[index])
                }
            } label: { label }.fixedSize().disabled(complete).accessibilityIdentifier("timeline-wish")
        }
    }
}

struct ReleaseDetail: View {
    let release: Release
    let size, previewSize: CGSize
    let language: GameTitleLanguage
    let parody: Bool
    let layout: CoverLayout
    let close: () -> Void

    private func marketName(_ market: String) -> String {
        language.text(CardRegion(rawValue: market)?.name ?? "港台版")
    }

    var body: some View {
        if let game = Game.byID[release.gameID], let edition = game.editions[release.gen] {
            // HK and TW share the CHT catalogue pressing and artwork.
            let lookupRegion = release.region
            let title = game.displayTitle(in: language)
            let codes = Set(edition.pressings(for: lookupRegion).compactMap(\.code)).sorted()
            HStack(spacing: 0) {
                CartridgeDetailStage(generation: release.gen,
                    artwork: game.artwork(gen: release.gen, region: lookupRegion, parody: parody, layout: layout, language: language),
                    title: title, language: language, number: codes.count == 1 ? codes.first : nil).frame(width: (size.width * 0.425).rounded())
                Divider()
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("NS\(release.gen)").font(.caption.bold()).padding(.horizontal,8).padding(.vertical,4)
                            .background(.tint.opacity(0.12), in: Capsule())
                        Text(marketName(release.market)).foregroundStyle(.secondary)
                        Spacer()
                        DetailCloseButton(language: language, close: close)
                    }
                    ScrollView {
                        VStack(alignment:.leading, spacing:9) {
                            Text(title).font(.title.bold())
                            if !title.localizedCaseInsensitiveContains(game.english) { Text(game.english).foregroundStyle(.secondary) }
                            Label(language.text(edition.type(for: lookupRegion).name),systemImage:"memorychip")
                            if let package = edition.regionalPresentation(for:lookupRegion)?.package { Text(language.text(package)) }
                            if codes.count > 1 { Text(codes.joined(separator:" · ")).font(.caption.monospaced()) }
                            Divider().padding(.vertical,3)
                            Text(language.text("各地区发售日期")).font(.headline)
                            ForEach(Release.regionalDates(game: release.gameID, generation: release.gen)) { row in
                                HStack {
                                    Text(marketName(row.market))
                                    Spacer()
                                    if row.day > asOf { Text(language.text("预计发售")).font(.caption).foregroundStyle(.secondary) }
                                    Text(verbatim:row.date).monospacedDigit()
                                }.font(.callout).fontWeight(row.market == release.market ? .semibold : .regular)
                            }
                            if let other = ReleaseCatalog.shared.markets["*"]?.first(where: { $0.gameID == release.gameID && $0.gen != release.gen }) {
                                Divider().padding(.vertical,3)
                                Text(language.text("其他世代最早发售")).font(.headline)
                                HStack {
                                    Text("NS\(other.gen) · "+marketName(other.market))
                                    Spacer()
                                    Text(verbatim:other.date).monospacedDigit()
                                }.font(.callout)
                            }
                            GameAlbum(game: game.id, language: language, previewSize: previewSize)
                            if let url = URL(string:release.source) {
                                Link(destination:url) { Label(language.text("查看发售来源"),systemImage:"arrow.up.right.square") }.padding(.top,4)
                            }
                        }.textSelection(.enabled).padding(.trailing,5)
                    }
                }.padding(20)
            }.frame(width: size.width, height: size.height).onExitCommand(perform:close)
        }
    }
}
