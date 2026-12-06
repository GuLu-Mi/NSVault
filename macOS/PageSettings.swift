import SwiftUI
import UniformTypeIdentifiers

enum VaultAppearance: String, CaseIterable {
  case system, light, dark
  var scheme: ColorScheme? {
    switch self {
    case .system: return nil
    case .light: return .light
    case .dark: return .dark
    }
  }
  var title: String {
    switch self {
    case .system: return "跟随系统"
    case .light: return "浅色"
    case .dark: return "深色"
    }
  }
}

struct PageSettings: View {
  let deviceSync: DeviceSync
  let size: CGSize
  let exportBackup: () -> Void
  let importBackup: () -> Void
  let close: () -> Void
  @AppStorage("coverLayout") private var layout: CoverLayout = .overlay
  @AppStorage("gameTitleLanguage") private var language: GameTitleLanguage = .simplified
  @AppStorage("vaultAppearance") private var appearance: VaultAppearance = .dark
  @AppStorage(ShelfSounds.setting) private var soundEnabled = false
  @State private var soundFileError = false
  @State private var diagnosticsExportError = false
  private enum Page {
    case home, language, sounds

    var title: String {
      switch self {
      case .home: return "设置"
      case .language: return "语言"
      case .sounds: return "自选音效"
      }
    }
  }

  @State private var page = Page.home
  @State private var soundFiles: [ShelfSounds.Cue: String] = [:]

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 10) {
        if page != .home {
          Button { page = .home } label: {
            Image(systemName: "chevron.backward").frame(width: 28, height: 36)
          }.buttonStyle(.plain).accessibilityLabel(language.text("返回"))
        }
        Text(language.text(page.title)).font(.title2.bold())
        Spacer()
        Button { close() } label: {
          Image(systemName: "xmark").foregroundStyle(.secondary)
            .frame(width: 36, height: 36).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(language.text("关闭"))
          .keyboardShortcut(.cancelAction)
      }.padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 5)

      switch page {
      case .language:
        scroller { languages }
      case .sounds:
        scroller { customSounds }
      case .home:
        scroller {
          VStack(alignment: .leading, spacing: 18) {
            appearanceRows
            SettingsSection(title: language.text("偏好设置")) { preferences }
            DeviceSyncSettings(sync: deviceSync, language: language)
            SettingsSection(title: language.text("收藏备份")) {
              actionRow("导出收藏备份…", symbol: "square.and.arrow.up", action: exportBackup)
              Divider()
              actionRow("导入收藏备份…", symbol: "square.and.arrow.down", action: importBackup)
            }
            SettingsSection(title: language.text("诊断日志")) {
              actionRow("导出诊断日志…", symbol: "doc.text.magnifyingglass", action: exportDiagnostics)
            }
            VersionSettings(language: language)
          }
        }
      }
    }
    .frame(width: size.width, height: size.height)
    .background(Color(nsColor: .windowBackgroundColor))
    .preferredColorScheme(appearance.scheme)
    .environment(\.locale, Locale(identifier: language.rawValue))
    .alert(language.text("无法读取这个音频文件"), isPresented: $soundFileError) {
      Button(language.text("关闭")) {}
    }
    .alert(language.text("无法导出诊断日志"), isPresented: $diagnosticsExportError) {
      Button(language.text("关闭")) {}
    }
  }

  @ViewBuilder private func scroller<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    let pane = ScrollView(.vertical, showsIndicators: false) {
      content().padding(.horizontal, 22).padding(.top, 8).padding(.bottom, 22)
    }
    if #available(macOS 15.0, *) {
      pane.scrollBounceBehavior(.basedOnSize)
        .onScrollPhaseChange { _, phase in deviceSync.settingsScrolling = phase == .interacting || phase == .decelerating }
        .onDisappear { deviceSync.settingsScrolling = false }
    } else if #available(macOS 13.3, *) {
      pane.scrollBounceBehavior(.basedOnSize)
    } else { pane }
  }

  private var appearanceRows: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(language.text("外观")).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
      HStack(spacing: 8) {
        ForEach(VaultAppearance.allCases, id: \.self) { option in
          Button { appearance = option } label: {
            VStack(spacing: 8) {
              ThemeSample(option: option)
              Text(language.text(option.title)).font(.callout.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 58)
            .padding(8)
            .background(appearance == option ? Color.accentColor.opacity(0.12) : Color(nsColor: .controlBackgroundColor),
                        in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(
              appearance == option ? Color.accentColor : Color.secondary.opacity(0.24),
              lineWidth: appearance == option ? 1.5 : 1))
          }
          .buttonStyle(.plain)
          .foregroundStyle(appearance == option ? Color.accentColor : .primary)
          .accessibilityAddTraits(appearance == option ? .isSelected : [])
        }
      }
    }
  }

  @ViewBuilder private var preferences: some View {
    HStack(spacing: 12) {
      Label(language.text("封面显示"), systemImage: "rectangle.on.rectangle")
      Spacer(minLength: 8)
      Picker(language.text("封面显示"), selection: $layout) {
        Text(language.text("平铺")).tag(CoverLayout.fullBleed)
        Text(language.text("蒙层")).tag(CoverLayout.overlay)
      }.labelsHidden().pickerStyle(.segmented).fixedSize()
    }.frame(minHeight: 44).padding(.horizontal, 14)
    Divider()
    Button { page = .language } label: { row("语言", symbol: "globe", value: language.label) }
      .buttonStyle(.plain).padding(.horizontal, 14)
    Divider()
    HStack {
      Label(language.text("操作音效"), systemImage: "speaker.wave.2")
      Spacer()
      Toggle(language.text("操作音效"), isOn: $soundEnabled).labelsHidden().toggleStyle(.switch)
        .onChange(of: soundEnabled) { enabled in
          if enabled { ShelfSounds.shared.prepare() } else { ShelfSounds.shared.stop() }
        }
    }.frame(minHeight: 44).padding(.horizontal, 14)
    if soundEnabled {
      Divider()
      Button {
        updateSoundFiles()
        page = .sounds
      } label: {
        row("自选音效", symbol: "waveform")
      }.buttonStyle(.plain).padding(.horizontal, 14)
    }
  }

  private var customSounds: some View {
    VStack(alignment: .leading, spacing: 16) {
      VStack(spacing: 0) {
        ForEach(ShelfSounds.Cue.allCases, id: \.self) { cue in
          if cue != .browse { Divider().padding(.horizontal, 14) }
          HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
              Text(language.text(cue.title)).font(.callout.weight(.medium))
              Text(verbatim: soundFiles[cue] ?? language.text("内置音效"))
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Button { ShelfSounds.shared.play(cue) } label: {
              Image(systemName: "play.fill").frame(width: 22)
            }.help(language.text("试听")).accessibilityLabel(language.text("试听") + " · " + language.text(cue.title))
            Button(language.text("选择文件…")) { chooseSound(cue) }
              .accessibilityLabel(language.text("选择文件…") + " · " + language.text(cue.title))
          }.buttonStyle(.bordered).controlSize(.small)
            .frame(minHeight: 58).padding(.horizontal, 14)
        }
      }.background(.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.1)).allowsHitTesting(false))
      Button(language.text("恢复内置音效")) {
        ShelfSounds.shared.restoreBuiltIns()
        updateSoundFiles()
      }.disabled(soundFiles.isEmpty)
    }
  }

  private func updateSoundFiles() {
    soundFiles = [:]
    for cue in ShelfSounds.Cue.allCases {
      soundFiles[cue] = ShelfSounds.shared.customFilename(for: cue)
    }
  }

  private var languages: some View {
    SettingsSection(title: language.text("应用语言")) {
      ForEach(GameTitleLanguage.allCases, id: \.self) { option in
        if option != GameTitleLanguage.allCases.first { Divider() }
        Button {
          language = option
          page = .home
        } label: {
          HStack {
            Text(verbatim: option.label)
            Spacer()
            if option == language { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
          }.frame(minHeight: 44).padding(.horizontal, 14).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(option == language ? .isSelected : [])
      }
    }
  }

  private func row(_ name: String, symbol: String, value: String? = nil) -> some View {
    HStack {
      Label(language.text(name), systemImage: symbol)
      Spacer()
      if let value { Text(verbatim: value).foregroundStyle(.secondary) }
      Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
    }.frame(minHeight: 44).contentShape(Rectangle())
  }

  private func actionRow(_ name: String, symbol: String, action: @escaping () -> Void) -> some View {
    Button(action: action) { row(name, symbol: symbol) }.buttonStyle(.plain).padding(.horizontal, 14)
  }

  private func chooseSound(_ cue: ShelfSounds.Cue) {
    let panel = NSOpenPanel()
    panel.title = language.text(cue.selectionLabel)
    panel.allowedContentTypes = [.audio]
    panel.allowsMultipleSelection = false
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do { try ShelfSounds.shared.useFile(url, for: cue); updateSoundFiles() }
    catch { soundFileError = true }
  }
  private func exportDiagnostics() {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.json]
    panel.nameFieldStringValue = "NSVault-diagnostics.json"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do { try VaultDiagnostics.data().write(to: url, options: .atomic) }
    catch { diagnosticsExportError = true }
  }
}

private struct ThemeSample: View {
  let option: VaultAppearance

  var body: some View {
    HStack(spacing: 0) {
      (option == .dark ? Color(white: 0.21) : Color(white: 0.94))
      (option == .light ? Color(white: 0.94) : Color(white: 0.21))
    }.overlay(alignment: .leading) {
      VStack(alignment: .leading, spacing: 4) {
        Capsule().fill(Color(white: 0.57)).frame(width: 22, height: 2)
        Capsule().fill(Color(white: 0.66)).frame(width: 30, height: 2)
      }.padding(.leading, 7)
    }.frame(width: 54, height: 25).clipShape(RoundedRectangle(cornerRadius: 5))
      .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.secondary.opacity(0.32)))
      .accessibilityHidden(true)
  }
}

struct SettingsSection<Content: View>: View {
  let title: String
  @ViewBuilder let content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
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
