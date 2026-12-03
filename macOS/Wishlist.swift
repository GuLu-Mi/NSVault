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
                Image(nsImage: wish.title.artwork(gen: wish.gen, region: wish.region, parody: parody, layout: layout, language: language).image)
                  .resizable().interpolation(.high).scaledToFit().frame(width: 32, height: 48)
                VStack(alignment: .leading, spacing: 4) {
                  Text(wish.title.displayTitle(in: language)).font(.system(size: 13, weight: .medium)).lineLimit(2)
                  Text(verbatim: "NS\(wish.gen) · " + language.text(wish.region?.name ?? "地区未记录"))
                    .font(.caption).foregroundStyle(.secondary)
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
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text(language.text("心愿单")).font(.title.bold())
        Spacer()
        if let wish {
          Menu {
            Button(language.text("编辑心愿")) { edit(wish) }
            Button(language.text("移除心愿"), role: .destructive) { remove(wish) }
          } label: { Image(systemName: "ellipsis.circle") }
            .menuStyle(.borderlessButton).fixedSize().accessibilityLabel(language.text("心愿操作"))
        }
      }
      if let wish {
        HStack(spacing: 0) {
          ZStack {
            let dark = scheme == .dark
            RadialGradient(colors: [dark ? Color(red: 0.22, green: 0.31, blue: 0.29) : Color(red: 0.93, green: 0.97, blue: 0.92),
                                    dark ? Color(red: 0.10, green: 0.14, blue: 0.13) : Color(red: 0.76, green: 0.84, blue: 0.80)],
                           center: .center, startRadius: 18, endRadius: 230)
            Image(nsImage: wish.title.artwork(gen: wish.gen, region: wish.region, parody: parody, layout: layout, language: language).image)
              .resizable().interpolation(.high).scaledToFit().padding(18)
              .shadow(color: .black.opacity(0.25), radius: 8, y: 5)
          }.frame(minWidth: 120, idealWidth: 218, maxWidth: 270)
          ScrollView {
            VStack(alignment: .leading, spacing: 12) {
              HStack {
                Text(verbatim: "NS\(wish.gen)").font(.caption.bold()).padding(.horizontal, 7).padding(.vertical, 3)
                  .background(.primary.opacity(0.08), in: Capsule())
                Text(language.text(wish.region?.name ?? "地区未记录")).font(.callout).foregroundStyle(.secondary)
              }
              let title = wish.title.displayTitle(in: language)
              Text(title).font(.title.bold()).fixedSize(horizontal: false, vertical: true)
              if title != wish.title.english { Text(wish.title.english).font(.caption).foregroundStyle(.secondary) }
              Divider()
              Text(language.text("目标价")).font(.callout).foregroundStyle(.secondary)
              if let target = wish.targetCents {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                  Text(verbatim: wish.currency.rawValue).font(.caption.monospaced()).foregroundStyle(.secondary)
                  Text(verbatim: wish.currency.amount(target, in: language)).font(.system(size: 30, weight: .semibold, design: .rounded))
                }
              } else {
                Text(language.text("未设置")).foregroundStyle(.secondary)
              }
              let versions = Set(owned.filter { $0.game == wish.game }.map {
                "NS\($0.gen) · " + language.text($0.region?.name ?? "地区未记录")
              }).sorted()
              if !versions.isEmpty {
                Text(language.text("已收藏的版本")).font(.callout).foregroundStyle(.secondary).padding(.top, 6)
                Text(versions.joined(separator: "\n")).font(.callout)
              }
            }.frame(maxWidth: .infinity, alignment: .leading)
          }.frame(maxWidth: .infinity)
            .safeAreaInset(edge: .bottom, alignment: .leading) {
              ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { actions(wish) }
                VStack(alignment: .leading, spacing: 8) { actions(wish) }
              }.padding(.top, 12)
            }.padding(20)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(.primary.opacity(0.04)).clipShape(RoundedRectangle(cornerRadius: 12))
          .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.12)))
      } else {
        VStack(spacing: 12) {
          Image(systemName: searching ? "magnifyingglass" : "heart").font(.system(size: 32)).foregroundStyle(.secondary)
          Text(language.text(searching ? "没有匹配的心愿" : "心愿单为空")).font(.headline)
          if !searching { Button(language.text("添加心愿"), action: add) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  @ViewBuilder private func actions(_ wish: WishRecord) -> some View {
    Button { acquire(wish) } label: { Label(language.text("已入手，转入收藏"), systemImage: "plus") }
      .buttonStyle(.borderedProminent).tint(.red)
    Button(language.text("编辑心愿")) { edit(wish) }
  }
}
