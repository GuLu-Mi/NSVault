import SwiftUI
import UniformTypeIdentifiers

enum VaultAppearance: String, CaseIterable {
  case light, dark
  var scheme: ColorScheme { self == .dark ? .dark : .light }
}

struct PageSettings: View {
  let deviceSync: DeviceSync
  @AppStorage("parodyCovers") private var fanCovers = false
  @AppStorage("coverLayout") private var layout: CoverLayout = .overlay
  @AppStorage("gameTitleLanguage") private var language: GameTitleLanguage = .simplified
  @AppStorage("vaultAppearance") private var appearance: VaultAppearance = .dark
  @AppStorage(ShelfSounds.setting) private var soundEnabled = false
  @State private var soundFileError = false
  private static let example = CopyRecord(game: Game.byID["g-cde72228ae875398"]?.id ?? "odyssey", gen: 1, cents: 0)

  var body: some View {
    ScrollView(.vertical, showsIndicators: false) {
      VStack(alignment: .leading, spacing: 20) {
        SettingsSection(title: language.text("外观")) { appearanceRows }
        SettingsSection(title: language.text("通用")) { generalRows }
        DeviceSyncSettings(sync: deviceSync, language: language)
        VersionSettings(language: language)
      }
      .frame(maxWidth: 600).padding(20).frame(maxWidth: .infinity)
    }
    .background(Color(nsColor: .windowBackgroundColor))
    .preferredColorScheme(appearance.scheme)
    .environment(\.locale, Locale(identifier: language.rawValue))
    .alert(language.text("无法读取这个音频文件"), isPresented: $soundFileError) {
      Button(language.text("关闭")) {}
    }
  }

  @ViewBuilder private var appearanceRows: some View {
    HStack {
      Label(language.text("外观模式"), systemImage: "circle.lefthalf.filled")
      Spacer()
      SlidingChoice(label: language.text("外观模式"), first: language.text("浅色"), second: language.text("深色"),
                    firstIcon: "sun.max", secondIcon: "moon",
                    secondSelected: Binding(get: { appearance == .dark }, set: { appearance = $0 ? .dark : .light }))
    }.padding(16)
    Divider().padding(.horizontal, 16)
    HStack(spacing: 14) {
      SettingsCoverPreview(artwork: Self.example.artwork(parody: fanCovers, layout: layout, language: language))
        .frame(width: 42, height: 62).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 5) {
        Text(language.text("封面显示"))
        Text(language.text(layout == .fullBleed ? "等比放大，裁去边缘。" : "保留全图，模糊填边。"))
          .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 6)
      SlidingChoice(label: language.text("封面显示"), first: language.text("平铺"), second: language.text("蒙层"),
                    secondSelected: Binding(get: { layout == .overlay }, set: { layout = $0 ? .overlay : .fullBleed }))
    }.padding(16)
  }

  @ViewBuilder private var generalRows: some View {
    HStack {
      Label(language.text("操作音效"), systemImage: "speaker.wave.2")
      Spacer()
      if soundEnabled {
        Menu(language.text("自选音效")) {
          ForEach(ShelfSounds.Cue.allCases, id: \.self) { cue in
            Button(language.text(cue.selectionLabel)) { chooseSound(cue) }
          }
          Divider()
          Button(language.text("恢复内置音效")) { ShelfSounds.shared.restoreBuiltIns() }
        }.fixedSize()
      }
      Toggle(language.text("操作音效"), isOn: $soundEnabled)
        .labelsHidden().toggleStyle(.switch)
        .onChange(of: soundEnabled) { enabled in
          if enabled { ShelfSounds.shared.prepare() } else { ShelfSounds.shared.stop() }
        }
    }.padding(16)
    Divider().padding(.horizontal, 16)
    HStack {
      Label(language.text("应用语言"), systemImage: "globe")
      Spacer()
      Picker(language.text("应用语言"), selection: $language) {
        ForEach(GameTitleLanguage.allCases, id: \.self) { Text(verbatim: $0.label).tag($0) }
      }.labelsHidden().frame(width: 148)
    }.padding(16)
  }

  private func chooseSound(_ cue: ShelfSounds.Cue) {
    let panel = NSOpenPanel()
    panel.title = language.text(cue.selectionLabel)
    panel.allowedContentTypes = [.audio]
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do { try ShelfSounds.shared.useFile(url, for: cue) }
    catch { soundFileError = true }
  }
}

private struct SettingsCoverPreview: View {
  let artwork: CardArtwork
  @State private var image: NSImage?
  @State private var job: Operation?

  var body: some View {
    ZStack {
      if let image { Image(nsImage: image).resizable().interpolation(.high).scaledToFit() }
    }
    .onAppear { job = ShelfImages.loadThumbnail(artwork) { image = $0 } }
    .onChange(of: artwork) { next in
      job?.cancel()
      job = ShelfImages.loadThumbnail(next) { image = $0 }
    }
    .onDisappear { job?.cancel() }
  }
}

struct SettingsSection<Content: View>: View {
  let title: String
  @ViewBuilder let content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.headline)
      VStack(spacing: 0) { content }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.1)).allowsHitTesting(false))
    }
  }
}

private struct VersionSettings: View {
  private static let projectHomepage = URL(string: "https://github.com/GuLu-Mi/NSVault")!
  @ObservedObject private var updates = VaultUpdates.shared
  let language: GameTitleLanguage

  var body: some View {
    SettingsSection(title: language.text("版本")) {
      HStack {
        VStack(alignment: .leading, spacing: 4) {
          Text(verbatim: "NS Vault " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""))
          if let status = updates.status {
            Text(language.text(status)).font(.caption).foregroundStyle(.secondary)
          }
        }
        Spacer(minLength: 12)
        Group {
          if let version = updates.available {
            Button(language.text("更新至 %@", version)) { updates.install() }.buttonStyle(.borderedProminent)
          } else {
            Button(language.text("检测更新")) { updates.check() }
          }
        }.fixedSize().disabled(!updates.canCheck)
      }.padding(.horizontal, 16).padding(.vertical, 12)
      Divider().padding(.horizontal, 16)
      Link(destination: Self.projectHomepage) {
        HStack {
          VStack(alignment: .leading, spacing: 3) {
            Text(language.text("项目主页"))
            Text(verbatim: Self.projectHomepage.absoluteString)
              .font(.caption).foregroundStyle(.secondary)
          }
          Spacer()
          Image(systemName: "arrow.up.right").foregroundStyle(.secondary).accessibilityHidden(true)
        }.padding(.horizontal, 16).padding(.vertical, 10).frame(minHeight: 44).contentShape(Rectangle())
      }.buttonStyle(.plain)
    }
  }
}

private struct SlidingChoice: View {
  let label: String, first: String, second: String
  var firstIcon: String? = nil, secondIcon: String? = nil
  @Binding var secondSelected: Bool
  @GestureState private var drag: CGFloat?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private let width: CGFloat = 83

  var body: some View {
    ZStack(alignment: .leading) {
      Capsule().fill(.primary.opacity(0.075))
      Capsule().fill(Color.accentColor)
        .frame(width: width - 4, height: 26)
        .offset(x: 2 + min(width, max(0, drag.map { $0 - width / 2 } ?? (secondSelected ? width : 0))))
      HStack(spacing: 0) {
        segment(first, icon: firstIcon, selected: !secondSelected)
        segment(second, icon: secondIcon, selected: secondSelected)
      }
    }
    .frame(width: width * 2, height: 30).contentShape(Capsule())
    .gesture(DragGesture(minimumDistance: 0)
      .updating($drag) { value, state, _ in state = value.location.x }
      .onEnded { value in secondSelected = value.location.x >= width })
    .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: secondSelected)
    .focusable()
    .onMoveCommand {
      if $0 == .left { secondSelected = false }
      if $0 == .right { secondSelected = true }
    }
    .accessibilityRepresentation {
      Picker(label, selection: $secondSelected) {
        Text(first).tag(false)
        Text(second).tag(true)
      }.pickerStyle(.segmented)
    }
  }

  private func segment(_ title: String, icon: String?, selected: Bool) -> some View {
    HStack(spacing: 4) {
      if let icon { Image(systemName: icon).font(.caption) }
      Text(title).font(.callout.weight(selected ? .semibold : .regular))
    }.foregroundStyle(selected ? Color.white : Color.primary).frame(width: width)
  }
}
