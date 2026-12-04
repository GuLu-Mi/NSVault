import SwiftUI

struct WishIndex: View {
  let wishes: [WishRecord]
  @Binding var query: String
  let selectedID: UUID?
  let language: GameTitleLanguage
  let parody: Bool
  let layout: CoverLayout
  let select: (WishRecord) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 6) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField(language.text("搜索心愿单"), text: $query).textFieldStyle(.plain)
          .onExitCommand { query = "" }
        if !query.isEmpty {
          Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
            .buttonStyle(.plain).accessibilityLabel(language.text("清除搜索"))
        }
      }.padding(.horizontal, 8).frame(height: 28)
        .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(.primary.opacity(0.16)))
      ScrollView {
        LazyVStack(spacing: 3) {
          ForEach(wishes) { wish in
            Button { select(wish) } label: {
              HStack(spacing: 9) {
                Image(nsImage: wish.title.artwork(gen: wish.gen, region: wish.region, printedCode: wish.printedCode, parody: parody, layout: layout, language: language).image)
                  .resizable().interpolation(.high).scaledToFit().frame(width: 32, height: 48)
                VStack(alignment: .leading, spacing: 4) {
                  Text(wish.title.displayTitle(in: language)).font(.system(size: 13, weight: .medium)).lineLimit(2)
                  Text(verbatim: "NS\(wish.gen) · " + language.text(wish.region?.name ?? "地区未记录"))
                    .font(.caption).foregroundStyle(.secondary)
                  if let name = wish.physicalEdition {
                    Text(verbatim: name).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                  }
                }
                Spacer(minLength: 0)
              }.padding(7).frame(maxWidth: .infinity, alignment: .leading)
                .background(selectedID == wish.id ? Color.red.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
          }
        }
      }
      Divider()
      Text(language.text("%d 个心愿", wishes.count)).font(.callout).monospacedDigit()
    }
  }
}

struct WishPage: View {
  let wish: WishRecord?
  let searching: Bool
  let owned: [CopyRecord]
  let language: GameTitleLanguage
  let parody: Bool
  let layout: CoverLayout
  let add: () -> Void
  let edit: (WishRecord) -> Void
  let acquire: (WishRecord) -> Void
  let remove: (WishRecord) -> Void
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    GeometryReader { area in
      let width = min(920, max(0, area.size.width - 40))
      VStack(alignment: .leading, spacing: 14) {
        Text(language.text("心愿单")).font(.title.bold())
          .frame(width: width, alignment: .leading).frame(maxWidth: .infinity)
        if let wish {
          ScrollView {
            VStack(alignment: .leading, spacing: 22) {
              HStack(spacing: 0) {
                cover(wish, width: min(252, max(144, width * 0.30)))
                information(wish).padding(20).frame(maxWidth: .infinity, alignment: .leading)
              }
              .background(Color(nsColor: .controlBackgroundColor))
              .clipShape(RoundedRectangle(cornerRadius: 14))
              .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.10)).allowsHitTesting(false))
              WishReleaseDates(wish: wish, language: language)
                .id(wish.game + "." + String(wish.gen))
            }
            .frame(width: width).frame(maxWidth: .infinity)
            .padding(.bottom, 20)
          }
        } else {
          VStack(spacing: 12) {
            Image(systemName: searching ? "magnifyingglass" : "heart").font(.system(size: 32)).foregroundStyle(.secondary)
            Text(language.text(searching ? "没有匹配的心愿" : "心愿单为空")).font(.headline)
            if !searching { Button(language.text("添加心愿"), action: add) }
          }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }.padding(.top, 20)
    }
  }

  private func cover(_ wish: WishRecord, width: CGFloat) -> some View {
    let dark = scheme == .dark
    let colors: [Color] = wish.gen == 2
      ? [dark ? Color(red: 0.36, green: 0.24, blue: 0.23) : Color(red: 1, green: 0.93, blue: 0.87),
         dark ? Color(red: 0.16, green: 0.12, blue: 0.12) : Color(red: 0.88, green: 0.78, blue: 0.74)]
      : [dark ? Color(red: 0.22, green: 0.31, blue: 0.29) : Color(red: 0.93, green: 0.97, blue: 0.92),
         dark ? Color(red: 0.10, green: 0.14, blue: 0.13) : Color(red: 0.76, green: 0.84, blue: 0.80)]
    return WishCardPreview(artwork: wish.title.artwork(gen: wish.gen, region: wish.region, printedCode: wish.printedCode, parody: parody, layout: layout, language: language),
                           generation: wish.gen)
      .frame(width: width).frame(minHeight: (width - 44) * 31 / 21 + 44, maxHeight: .infinity)
      .background(RadialGradient(colors: colors, center: .center, startRadius: 16, endRadius: width))
      .accessibilityHidden(true)
  }

  private func information(_ wish: WishRecord) -> some View {
    let game = wish.title
    let title = game.displayTitle(in: language)
    let edition = game.editions[wish.gen]
    let codes = wish.printedCode.map { [$0] } ?? Set(edition?.pressings(for: wish.region).compactMap(\.code) ?? []).sorted()
    let ownedVersions = Set(owned.filter { $0.game == wish.game }.map {
      ["NS\($0.gen)", language.text($0.region?.name ?? "地区未记录"), $0.physicalEdition].compactMap { $0 }.joined(separator: " · ")
    }).sorted()
    return VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 7) {
        Text(verbatim: "NS\(wish.gen)").font(.caption.bold()).padding(.horizontal, 7).padding(.vertical, 3)
          .background(.primary.opacity(0.08), in: Capsule())
        Text(language.text(wish.region?.name ?? "地区未记录")).font(.callout).foregroundStyle(.secondary)
      }
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.title.bold()).fixedSize(horizontal: false, vertical: true)
        if !title.localizedCaseInsensitiveContains(game.english) {
          Text(game.english).font(.callout).foregroundStyle(.secondary)
        }
      }
      VStack(alignment: .leading, spacing: 5) {
        if let name = wish.physicalEdition {
          Label(name, systemImage: "shippingbox").accessibilityLabel(language.text("实体版本") + " " + name)
        }
        if let edition {
          Label(language.text(edition.type(for: wish.region, code: wish.printedCode).name), systemImage: "memorychip")
        }
        if !codes.isEmpty {
          Label(codes.joined(separator: " · "), systemImage: "barcode")
            .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
            .accessibilityLabel(language.text("卡面编号") + " " + codes.joined(separator: ", "))
        }
        if !ownedVersions.isEmpty {
          Label(language.text("已收藏的版本") + " · " + ownedVersions.joined(separator: " / "), systemImage: "checkmark.circle")
        }
      }.font(.callout).foregroundStyle(.secondary)
      Divider()
      VStack(alignment: .leading, spacing: 2) {
        Text(language.text("目标价")).font(.caption).foregroundStyle(.secondary)
        if let target = wish.targetPrice {
          HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(verbatim: target.currency.rawValue).font(.callout).foregroundStyle(.secondary)
            Text(verbatim: target.currency.amount(target.cents, in: language))
              .font(.system(size: 28, weight: .semibold, design: .rounded)).monospacedDigit()
          }
        } else {
          Text(language.text("未设置")).font(.headline).foregroundStyle(.secondary)
        }
      }
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 8) { acquireButton(wish); otherActions(wish) }.fixedSize()
        VStack(alignment: .leading, spacing: 8) { acquireButton(wish); otherActions(wish) }
      }
    }
  }

  private func acquireButton(_ wish: WishRecord) -> some View {
    Button { acquire(wish) } label: { Label(language.text("已入手，转入收藏"), systemImage: "plus") }
      .buttonStyle(.borderedProminent).tint(.red)
  }

  private func otherActions(_ wish: WishRecord) -> some View {
    HStack(spacing: 8) {
      Button(language.text("编辑心愿")) { edit(wish) }
      Button(role: .destructive) { remove(wish) } label: { Image(systemName: "trash") }
        .help(language.text("移除心愿")).accessibilityLabel(language.text("移除心愿"))
    }
  }
}

private struct WishReleaseDates: View {
  let wish: WishRecord
  let language: GameTitleLanguage
  @State private var dates: [Release] = []

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if !dates.isEmpty {
        Label(language.text("各地区发售日期"), systemImage: "calendar").font(.headline)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 8)], alignment: .leading, spacing: 8) {
          ForEach(dates) { release in
            let selected = release.market == wish.region?.market
            VStack(alignment: .leading, spacing: 5) {
              HStack(spacing: 4) {
                Text(language.text(release.market == "CHT" ? "港台版" : release.region?.name ?? "地区未记录"))
                if release.day > asOf { Text(language.text("预计发售")) }
              }.font(.caption).foregroundStyle(selected ? Color.accentColor : .secondary)
              Text(verbatim: release.date).font(.body.monospacedDigit().weight(selected ? .semibold : .regular))
            }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
              .background(selected ? Color.accentColor.opacity(0.09) : Color.primary.opacity(0.04),
                          in: RoundedRectangle(cornerRadius: 8))
          }
        }
      }
    }.task {
      let game = wish.game, generation = wish.gen
      let rows = await Task.detached(priority: .userInitiated) { Release.regionalDates(game: game, generation: generation) }.value
      if !Task.isCancelled { dates = rows }
    }
  }
}
