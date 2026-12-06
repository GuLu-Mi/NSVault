import SwiftUI

struct CopyDetail: View {
  let row: CopyRecord
  let size, previewSize: CGSize
  let language: GameTitleLanguage
  let parody: Bool
  let layout: CoverLayout
  let saveWear: (Int) -> Bool
  let close: () -> Void
  @State private var wear = 0.0
  @State private var savedWear = 0
  @State private var editingWear = false

  private var wearLabel: String {
    ["zh-Hant": "磨損度", "en": "Wear", "ja": "摩耗度", "ko": "마모도"][language.rawValue] ?? "磨损度"
  }

  private func commitWear() {
    let level = Int(wear)
    guard level != savedWear else { return }
    if saveWear(level) { savedWear = level }
    else { wear = Double(savedWear) }
  }

  @Environment(\.colorScheme) private var scheme
  private var isRed: Bool { row.gen == 2 }
  private var edition: CardEdition? { row.title.editions[row.gen] }
  private var title: String { row.title.displayTitle(in: language) }
  private var accent: Color {
    if scheme == .light {
      return isRed ? Color(red: 0.61, green: 0.22, blue: 0.17) : Color(red: 0.08, green: 0.39, blue: 0.41)
    }
    return isRed ? Color(red: 0.99, green: 0.62, blue: 0.54) : Color(red: 0.52, green: 0.81, blue: 0.80)
  }
  private var date: String {
    let parser = DateFormatter()
    parser.locale = Locale(identifier: "en_US_POSIX")
    parser.dateFormat = "yyyy-MM-dd"
    guard let value = parser.date(from: row.acquired) else { return row.acquired }
    return value.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Locale(identifier: language.rawValue)))
  }

  var body: some View {
    HStack(spacing: 0) {
      VStack(spacing: 0) {
        CartridgeDetailStage(generation: row.gen, artwork: row.artwork(parody: parody, layout: layout, language: language), title: title, language: language, number: row.printedCode ?? edition?.label(for: row.region), wearCopyID: row.id, wearLevel: Int(wear))
        VStack(alignment: .leading, spacing: 4) {
          HStack {
            Text(wearLabel).font(.callout.weight(.medium))
            Spacer()
            Text(wear / 100, format: .percent.precision(.fractionLength(0))).font(.callout.monospacedDigit())
          }
          Slider(value: Binding(get: { wear }, set: { wear = $0.rounded() }), in: 0...100, onEditingChanged: { editing in
            editingWear = editing
            if !editing { commitWear() }
          }).accessibilityLabel(wearLabel)
        }.padding(.horizontal, 21).padding(.vertical, 12)
      }.id(row.id).frame(width: (size.width * 0.425).rounded())
        .onAppear {
          savedWear = row.wear ?? 0
          wear = Double(savedWear)
        }
        .onChange(of: wear) { _ in if !editingWear { commitWear() } }
        .onChange(of: row.wear) { level in
          if !editingWear {
            savedWear = level ?? 0
            wear = Double(savedWear)
          }
        }
      Divider()
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 8) {
          Text(verbatim: "NS\(row.gen)").font(.system(.caption, design: .rounded).bold())
            .foregroundStyle(accent).padding(.horizontal, 8).padding(.vertical, 4)
            .background(accent.opacity(0.13), in: Capsule())
          Text(language.text(row.region?.name ?? "地区未记录")).font(.callout).foregroundStyle(.secondary)
          Spacer()
          DetailCloseButton(language: language, close: close)
        }.padding(.horizontal, 24).padding(.top, 19).padding(.bottom, 12)
        ScrollView {
          VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 26, weight: .bold)).lineSpacing(2)
              .fixedSize(horizontal: false, vertical: true)
            if !title.localizedCaseInsensitiveContains(row.title.english) {
              Text(row.title.english).font(.callout).foregroundStyle(.secondary).padding(.top, 6)
            }
            if let edition {
              Label(language.text(edition.type(for: row.region, code: row.printedCode).name), systemImage: "memorychip")
                .font(.callout).foregroundStyle(.secondary).padding(.top, 12)
              if let package = edition.regionalPresentation(for: row.region)?.package {
                Text(language.text(package)).font(.callout).foregroundStyle(.secondary).padding(.top, 4)
              }
            }
            if let name = row.physicalEdition {
              Label(name, systemImage: "shippingbox").font(.callout).padding(.top, 6)
                .accessibilityLabel(language.text("实体版本") + " " + name)
            }
            Divider().padding(.vertical, 20)
            Text(language.text("入手价")).font(.callout.weight(.medium)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
              if row.paidUnrecorded == true {
                Text(language.text("价格未记录")).font(.headline).foregroundStyle(.secondary)
              } else {
                Text(row.currency.amount(row.cents, in: language)).font(.system(size: 36, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(verbatim: row.currency.rawValue).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
              }
            }.padding(.top, 2).padding(.bottom, 14)
            metadata("目标价", row.targetPrice.map { $0.currency.price($0.cents, in: language) } ?? "", icon: "scope")
            Divider().padding(.vertical, 9)
            metadata("上架时间", row.addedAt.map { Release.calendarDay($0).formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Locale(identifier: language.rawValue), timeZone: Release.utcCalendar.timeZone)) } ?? "", icon: "clock")
            Divider().padding(.vertical, 9)
            metadata("购买日期", date, icon: "calendar")
            Divider().padding(.vertical, 9)
            Divider().padding(.vertical, 9)
            metadata("购买渠道", row.source, icon: "bag")
            GameAlbum(game: row.game, language: language, previewSize: previewSize).padding(.vertical, 12)
            if !row.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
              Divider().padding(.vertical, 12)
              Label(language.text("备注"), systemImage: "note.text").font(.callout).foregroundStyle(.secondary)
              Text(row.note).font(.body).padding(.top, 6)
            }
          }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24).padding(.bottom, 20)
        }
      }
    }.frame(width: size.width, height: size.height)
      .onExitCommand(perform: close)
      .background(Color(nsColor: .windowBackgroundColor))
  }

  private func metadata(_ key: String, _ value: String, icon: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 10) {
      Label(language.text(key), systemImage: icon).foregroundStyle(.secondary)
      Spacer(minLength: 4)
      Text(value.isEmpty ? "—" : value).multilineTextAlignment(.trailing)
    }.font(.callout)
  }
}

struct DetailCloseButton: View {
  let language: GameTitleLanguage
  let close: () -> Void

  var body: some View {
    Button(action: close) {
      Image(systemName: "xmark").font(.system(size: 12, weight: .semibold))
        .frame(width: 26, height: 26)
        .background(.primary.opacity(0.07), in: Circle())
        .frame(width: 36, height: 36)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(language.text("关闭"))
    .keyboardShortcut(.cancelAction)
  }
}

struct CartridgeDetailStage: View {
  let generation: Int
  let artwork: CardArtwork
  let title: String
  let language: GameTitleLanguage
  let number: String?
  var wearCopyID: UUID? = nil
  var wearLevel = 0
  @Environment(\.colorScheme) private var scheme
  private var isRed: Bool { generation == 2 }
  var body: some View {
    let dark = scheme == .dark
    let light = dark ? (isRed ? Color(red: 0.34, green: 0.23, blue: 0.23) : Color(red: 0.22, green: 0.32, blue: 0.33))
                     : (isRed ? Color(red: 1, green: 0.92, blue: 0.84) : Color(red: 0.90, green: 0.96, blue: 0.93))
    let edge = dark ? Color(white: 0.105) : (isRed ? Color(red: 0.84, green: 0.79, blue: 0.76) : Color(red: 0.75, green: 0.83, blue: 0.83))
    return ZStack {
      RadialGradient(colors: [light, edge], center: UnitPoint(x: 0.45, y: 0.38), startRadius: 18, endRadius: 280)
      Ellipse().fill(.black.opacity(dark ? 0.35 : 0.17)).frame(width: 144, height: 10)
        .blur(radius: 8).offset(y: 155).allowsHitTesting(false)
      if let wearCopyID {
        WearModelView(id: wearCopyID, generation: generation, number: number, artwork: artwork, title: title, level: wearLevel)
      } else {
        CartridgeViewer(generation: generation, artwork: artwork, title: title, number: number)
      }
      VStack(alignment: .leading, spacing: 0) {
        Label(language.text("卡带详情"), systemImage: "square.3.layers.3d")
          .font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
        Spacer()
        if let number {
          HStack(spacing: 9) {
            Image(systemName: "barcode").font(.title3)
            Text(verbatim: number).font(.system(.callout, design: .monospaced).weight(.medium))
          }.foregroundStyle(.primary).accessibilityLabel(language.text("卡面编号") + " " + number)
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 21).padding(.vertical, 19).allowsHitTesting(false)
    }.clipped()
  }

}
