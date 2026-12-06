import SwiftUI
import AVKit
import UniformTypeIdentifiers
import QuickLookThumbnailing
import ImageIO
import CryptoKit

extension Notification.Name {
  static let gameAlbumChanged = Notification.Name("NSVault.gameAlbumChanged")
}
private struct AlbumItem: Identifiable {
  let id, name: String
  let date: Date
  let video: Bool
  let url: URL
}
private func albumRequest(_ media: [String: Any], path: String? = nil) async throws -> [String: Any] {
  var request: [String: Any] = ["Op":"album","Media":media]
  if let path { request["Path"] = path }
  let data = try await SyncProcess.shared.call(JSONSerialization.data(withJSONObject: request))
  guard let result = try JSONSerialization.jsonObject(with: data) as? [String: Any],
        result["error"] == nil, let body = result["Media"] as? [String: Any] else { throw CocoaError(.fileReadUnknown) }
  return body
}

struct GameAlbum: View {
  let game: String
  let language: GameTitleLanguage
  @State private var items: [AlbumItem] = []
  @State private var selection: AlbumItem?
  let previewSize: CGSize
  @State private var importing = false
  @State private var error: String?
  @State private var loadID = UUID()
  private var gameKey: String {
    SHA256.hash(data: Data(game.utf8)).map { String(format: "%02x",$0) }.joined()
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(language.text("游戏相册")).font(.headline)
        Spacer()
        if !items.isEmpty {
          Button(action: chooseFiles) {
            Label(language.text("添加截图或视频"), systemImage: "plus")
          }.disabled(importing)
        }
      }
      if items.isEmpty {
        Button(action: chooseFiles) {
          HStack(spacing: 12) {
            Image(systemName: "photo.badge.plus").font(.title2)
            VStack(alignment: .leading, spacing: 2) {
              Text(language.text("添加截图或视频")).fontWeight(.semibold)
              Text(language.text("可多选")).font(.caption).foregroundStyle(.secondary)
            }
          }.foregroundStyle(Color.accentColor).frame(maxWidth: .infinity, minHeight: 80)
            .background(Color.accentColor.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4,3])))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(importing)
      } else {
        let days = Dictionary(grouping: items) { Calendar.current.startOfDay(for: $0.date) }
        LazyVStack(alignment: .leading, spacing: 14) {
          ForEach(days.keys.sorted(by: >), id: \.self) { day in
            Text(verbatim: day.formatted(Date.FormatStyle(date: .long, time: .omitted, locale: Locale(identifier: language.rawValue))))
              .font(.subheadline.weight(.semibold))
            ForEach(days[day] ?? []) { item in
              AlbumMediaRow(item: item, language: language) { selection = item }
            }
            Divider()
          }
        }.padding(.top, 4)
      }
      if importing { ProgressView(language.text("正在导入…")).controlSize(.small) }
      if let error { Text(language.text(error)).font(.caption).foregroundStyle(.secondary) }
    }.frame(maxWidth: .infinity, alignment: .leading)
      .onReceive(NotificationCenter.default.publisher(for: .gameAlbumChanged)) { _ in reload() }
      .onAppear { reload() }.onChange(of: game) { _ in reload() }
      .dropDestination(for: URL.self) { urls, _ in guard !urls.isEmpty && !importing else { return false }; add(urls); return true }
      .sheet(item: $selection) { item in
        AlbumPreview(item: item, language: language, size: previewSize) {
          Task {
            do {
              _ = try await albumRequest(["Op":"remove","Item":["Game":gameKey,"Hash":item.id]])
              selection = nil; reload()
            } catch { self.error = "相册读写失败" }
          }
        } close: { selection = nil }
      }
  }
  private func chooseFiles() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.image, .movie]
    panel.allowsMultipleSelection = true
    if panel.runModal() == .OK { add(panel.urls) }
  }
  private func reload() {
    error = nil
    let key = gameKey, current = UUID()
    loadID = current
    Task {
      do {
        let result = try await albumRequest(["Op":"list","Game":key])
        let records = (result["Items"] as? [[String:Any]] ?? []).sorted { ($0["Date"] as? Double ?? 0) > ($1["Date"] as? Double ?? 0) }
        var loaded: [AlbumItem] = []
        for record in records {
          guard let hash = record["Hash"] as? String, let name = record["Name"] as? String, let mime = record["Mime"] as? String else {continue}
          let reply = try await albumRequest(["Op":"path","Item":record])
          guard let path = reply["Path"] as? String else {continue}
          let manager = FileManager.default, dir = manager.temporaryDirectory.appendingPathComponent("NSVaultAlbumPreviews")
          try manager.createDirectory(at: dir, withIntermediateDirectories: true)
          let ext = UTType(mimeType: mime)?.preferredFilenameExtension ?? "bin"
          let url = dir.appendingPathComponent(hash).appendingPathExtension(ext)
          if !manager.fileExists(atPath: url.path) {
            try? manager.removeItem(at: url)
            try manager.createSymbolicLink(at: url, withDestinationURL: URL(fileURLWithPath: path))
          }
          let date = Date(timeIntervalSince1970: (record["Date"] as? Double ?? 0) / 1000)
          loaded.append(AlbumItem(id: hash, name: name, date: date, video: mime.hasPrefix("video/"), url: url))
        }
        if loadID == current {items = loaded}
      } catch {
        VaultDiagnostics.record(.albumPreview, .failed)
        if loadID == current {self.error = "相册读写失败"}
      }
    }
  }
  private func add(_ urls: [URL]) {
    let key = gameKey
    let started = ProcessInfo.processInfo.systemUptime
    importing = true
    Task {
      var failed = false
      for url in urls {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {if scoped {url.stopAccessingSecurityScopedResource()}}
        do {
          let props = try url.resourceValues(forKeys: [.contentTypeKey,.isRegularFileKey,.contentModificationDateKey])
          guard props.isRegularFile == true, let type = props.contentType, let mime = type.preferredMIMEType,
                type.conforms(to: .movie) || type.conforms(to: .image) else {failed = true;continue}
          let record: [String:Any] = ["Game":key,"Name":url.lastPathComponent,"Mime":mime,"Date":Int64((props.contentModificationDate ?? Date()).timeIntervalSince1970*1000)]
          _ = try await albumRequest(["Op":"importPath","Item":record],path:url.path)
        } catch {failed = true}
      }
      importing = false;reload()
      VaultDiagnostics.record(.albumImport, failed ? .failed : .ok, count: urls.count,
                              elapsedMs: Int((ProcessInfo.processInfo.systemUptime - started) * 1000))
      if failed {error = "部分素材无法导入，请检查格式或存储空间。"}
    }
  }
}

private final class MovieSurface: NSView {
  override func makeBackingLayer() -> CALayer { AVPlayerLayer() }
}

private struct AlbumMovieSurface: NSViewRepresentable {
  let player: AVPlayer
  func makeNSView(context: Context) -> MovieSurface {
    let view = MovieSurface()
    view.wantsLayer = true
    return view
  }
  func updateNSView(_ view: MovieSurface, context: Context) {
    guard let layer = view.layer as? AVPlayerLayer else { return }
    layer.videoGravity = .resizeAspect
    layer.player = player
  }
  static func dismantleNSView(_ view: MovieSurface, coordinator: ()) {
    (view.layer as? AVPlayerLayer)?.player = nil
  }
}

// Move the existing controls and AVPlayerLayer together so entering full screen
// preserves playback position, volume and pause state.
private final class MovieScreen: ObservableObject {
  @Published private(set) var active = false
  weak var host: NSView?
  func toggle() {
    guard let host else { return }
    if host.isInFullScreenMode {
      host.exitFullScreenMode(options: nil)
    } else if let screen = host.window?.screen {
      host.enterFullScreenMode(screen, withOptions: [.fullScreenModeAllScreens: false])
    }
    active = host.isInFullScreenMode
  }
}

private final class MovieControlsHost: NSHostingView<MovieControls> {
  override func keyDown(with event: NSEvent) {
    if event.keyCode == 53 && isInFullScreenMode { rootView.screen.toggle(); return }
    super.keyDown(with: event)
  }
  override func cancelOperation(_ sender: Any?) {
    if isInFullScreenMode { rootView.screen.toggle() } else { super.cancelOperation(sender) }
  }
}

private struct AlbumMovieView: NSViewRepresentable {
  let player: AVPlayer
  let language: GameTitleLanguage
  func makeCoordinator() -> MovieScreen { MovieScreen() }
  func makeNSView(context: Context) -> MovieControlsHost {
    let host = MovieControlsHost(rootView: MovieControls(player: player, language: language, screen: context.coordinator))
    context.coordinator.host = host
    return host
  }
  func updateNSView(_ host: MovieControlsHost, context: Context) {
    if host.rootView.player !== player || host.rootView.language != language {
      host.rootView = MovieControls(player: player, language: language, screen: context.coordinator)
    }
  }
  static func dismantleNSView(_ host: MovieControlsHost, coordinator: MovieScreen) {
    if host.isInFullScreenMode { coordinator.toggle() }
  }
}

private struct MovieControls: View {
  let player: AVPlayer
  let language: GameTitleLanguage
  @State private var elapsed = 0.0
  @State private var duration = 0.0
  @ObservedObject var screen: MovieScreen
  @State private var volume = 1.0
  @State private var showVolume = false
  @State private var playing = false
  @State private var scrubbing = false
  @State private var observer: Any?

  private func timestamp(_ value: Double) -> String {
    let seconds = Int(max(value, 0))
    return String(format: "%d:%02d", seconds / 60, seconds % 60)
  }
  private func seek() {
    player.seek(to: CMTime(seconds: elapsed, preferredTimescale: 600),
                toleranceBefore: .zero, toleranceAfter: .zero)
  }
  var body: some View {
    VStack(spacing: 0) {
      AlbumMovieSurface(player: player).background(Color.black)
      HStack(spacing: 8) {
        Button {
          if playing { player.pause() }
          else {
            if duration > 0 && elapsed >= duration - 0.05 {
              player.seek(to: .zero)
            }
            player.play()
          }
        } label: { Image(systemName: playing ? "pause.fill" : "play.fill").frame(width: 16) }
        .accessibilityLabel(language.text(playing ? "暂停" : "播放视频"))
        Text(verbatim: timestamp(elapsed)).monospacedDigit().font(.caption)
        Slider(value: $elapsed, in: 0...max(1.0 / 600, duration), onEditingChanged: { editing in
          scrubbing = editing
          if !editing { seek() }
        }).disabled(duration <= 0).accessibilityLabel(language.text("播放进度"))
        Text(verbatim: timestamp(duration)).monospacedDigit().font(.caption)
        Button { showVolume.toggle() } label: {
          Image(systemName: volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill").frame(width: 20)
        }.accessibilityLabel(language.text("音量")).popover(isPresented: $showVolume) {
          Slider(value: $volume, in: 0...1).frame(width: 108).padding()
            .accessibilityLabel(language.text("音量")).onChange(of: volume) { player.volume = Float($0) }
        }
        Button { screen.toggle() } label: {
          Image(systemName: screen.active ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right").frame(width: 20)
        }.accessibilityLabel(language.text(screen.active ? "退出全屏" : "全屏播放"))
      }.buttonStyle(.borderless).padding(.horizontal, 10).frame(height: 32).background(.regularMaterial)
    }
    .onAppear {
      volume = Double(player.volume)
      observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 5), queue: .main) { time in
        if let length = player.currentItem?.duration.seconds, length.isFinite { duration = max(0, length) }
        if !scrubbing && time.seconds.isFinite { elapsed = min(max(0, time.seconds), duration) }
      }
    }
    .onReceive(player.publisher(for: \.rate)) { playing = $0 != 0 }
    .onDisappear {
      if let observer { player.removeTimeObserver(observer); self.observer = nil }
    }
  }
}

private struct AlbumMediaRow: View {
  let item: AlbumItem
  let language: GameTitleLanguage
  let open: () -> Void
  @State private var player: AVPlayer?
  private func stop() {player?.pause();player = nil}
  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Color.secondary.opacity(0.08).aspectRatio(16.0/9.0, contentMode: .fit).overlay {
        if let player {
          AlbumMovieView(player: player, language: language)
        } else {
          Button {
            if item.video {
              let playback = AVPlayer(url: item.url)
              player = playback
              playback.play()
            } else {open()}
          } label: {
            AlbumThumbnail(item: item).overlay {
              if item.video {
                Image(systemName: "play.fill").font(.title3).foregroundStyle(.white)
                  .padding(13).background(.black.opacity(0.68), in: Circle())
              }
            }.contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityLabel(item.video ? language.text("播放视频") + " · " + item.name : item.name)
        }
      }.clipShape(RoundedRectangle(cornerRadius: 8))
      Button {stop();open()} label: {Text(verbatim: item.name).lineLimit(1).font(.caption).foregroundStyle(.secondary)}
        .buttonStyle(.plain)
    }.onDisappear {stop()}
  }
}

private struct AlbumThumbnail: View {
  let item: AlbumItem
  @State private var image: NSImage?
  var body: some View {
    ZStack {
      Rectangle().fill(.secondary.opacity(0.12))
      if let image { Image(nsImage: image).resizable().scaledToFit() }
      else { Image(systemName: item.video ? "film" : "photo") }
    }.frame(maxWidth:.infinity,maxHeight:.infinity)
      .task(id: item.id) {
        image = nil
        if !item.video {
          let url = item.url.resolvingSymlinksInPath()
          let preview = await Task.detached(priority: .utility) { () -> CGImage? in
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                             kCGImageSourceCreateThumbnailWithTransform: true,
                                             kCGImageSourceThumbnailMaxPixelSize: 1600]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
          }.value
          guard !Task.isCancelled else { return }
          if let preview { image = NSImage(cgImage: preview, size: .zero); return }
          image = NSImage(contentsOf: item.url)
          return
        }
        let req = QLThumbnailGenerator.Request(fileAt: item.url, size: CGSize(width: 800,height: 600), scale: 2, representationTypes: .thumbnail)
        image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req).nsImage
      }
  }
}

private struct AlbumPreview: View {
  let item: AlbumItem
  let language: GameTitleLanguage
  let size: CGSize
  @State private var zoomed = false
  @State private var photo: NSImage?
  let remove: () -> Void, close: () -> Void
  @State private var confirming = false
  @State private var player: AVPlayer?
  var body: some View {
    VStack(spacing: 0) {
      ZStack {
        Text(verbatim: item.name).font(.callout.weight(.medium)).lineLimit(1)
          .truncationMode(.middle).padding(.horizontal, 110)
        HStack {
          Button(action: close) {
            Label(language.text("返回"), systemImage: "chevron.backward")
          }.keyboardShortcut(.cancelAction)
          Spacer()
          if !item.video {
            Button { zoomed.toggle() } label: {
              Image(systemName: zoomed ? "minus.magnifyingglass" : "plus.magnifyingglass")
                .frame(width: 28, height: 24)
            }.accessibilityLabel(language.text("缩放")).help(language.text("缩放"))
          }
          Menu {
            Button(language.text("移除"), role: .destructive) { player?.pause(); confirming = true }
          } label: {
            Image(systemName: "ellipsis").frame(width: 28, height: 24)
              .accessibilityLabel(language.text("更多操作"))
          }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help(language.text("更多操作"))
        }.buttonStyle(.borderless)
      }.padding(.horizontal, 14).frame(height: 44).background(Color(white: 0.11))
      if item.video {
        Color.black.overlay {
          if let player {AlbumMovieView(player: player, language: language)}
        }.onAppear {
          let playback = AVPlayer(url: item.url)
          player = playback; playback.play()
        }.onDisappear {player?.pause();player = nil}
      } else {
        GeometryReader { area in
          if let photo, photo.size.width > 0, photo.size.height > 0 {
            let fit = min(area.size.width / photo.size.width, area.size.height / photo.size.height)
            let scale = zoomed ? max(1, fit * 2) : fit
            ScrollView([.horizontal, .vertical]) {
              Image(nsImage: photo).resizable().interpolation(.high)
                .frame(width: photo.size.width * scale, height: photo.size.height * scale)
                .frame(minWidth: area.size.width, minHeight: area.size.height)
                .onTapGesture(count: 2) { zoomed.toggle() }
            }
          }
        }.onAppear { photo = NSImage(contentsOf: item.url) }
      }
    }.frame(width: size.width, height: size.height).background(Color(white: 0.065)).preferredColorScheme(.dark)
      .alert(language.text("从相册移除这项素材？"), isPresented: $confirming) {
        Button(language.text("取消"), role: .cancel) {}
        Button(language.text("移除"), role: .destructive, action: remove)
      }
  }
}
