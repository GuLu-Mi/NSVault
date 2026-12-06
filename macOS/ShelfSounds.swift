import AVFAudio
import Foundation

final class ShelfSounds {
  static let shared = ShelfSounds()
  static let setting = "shelfSoundsEnabled"
  enum Cue: String, CaseIterable {
    case browse = "shelf-step", open = "open-card", close = "close-card"

    var title: String {
      switch self {
      case .browse: return "切换卡带"
      case .open: return "打开详情"
      case .close: return "关闭详情"
      }
    }
    var selectionLabel: String { title + "…" }
    var bookmarkKey: String { "audioBookmark." + rawValue }
  }

  private var players: [Cue: AVAudioPlayer] = [:]
  private var lastStep = -Double.infinity

  func prepare() {
    guard UserDefaults.standard.bool(forKey: Self.setting) else { return }
    for cue in Cue.allCases where players[cue] == nil {
      let saved = UserDefaults.standard.data(forKey: cue.bookmarkKey)
      var stale = false
      let local = saved.flatMap { try? URL(resolvingBookmarkData: $0, options: [.withoutUI, .withoutMounting],
                                           relativeTo: nil, bookmarkDataIsStale: &stale) }
      let bundled = Bundle.main.url(forResource: cue.rawValue, withExtension: "wav", subdirectory: "Sounds")
      guard let player = [local, bundled].compactMap({ $0 }).lazy.compactMap({ try? AVAudioPlayer(contentsOf: $0) }).first else { continue }
      player.prepareToPlay()
      players[cue] = player
    }
  }

  func useFile(_ url: URL, for cue: Cue) throws {
    let player = try AVAudioPlayer(contentsOf: url)
    guard player.prepareToPlay() else { throw CocoaError(.fileReadCorruptFile) }
    let bookmark = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
    UserDefaults.standard.set(bookmark, forKey: cue.bookmarkKey)
    players[cue]?.stop()
    players[cue] = player
  }

  func customFilename(for cue: Cue) -> String? {
    guard UserDefaults.standard.data(forKey: cue.bookmarkKey) != nil,
          let url = players[cue]?.url,
          url != Bundle.main.url(forResource: cue.rawValue, withExtension: "wav", subdirectory: "Sounds") else { return nil }
    return url.lastPathComponent
  }

  func restoreBuiltIns() {
    stop()
    for cue in Cue.allCases { UserDefaults.standard.removeObject(forKey: cue.bookmarkKey) }
    prepare()
  }

  func play(_ cue: Cue) {
    guard UserDefaults.standard.bool(forKey: Self.setting) else { return }
    if cue == .browse && ProcessInfo.processInfo.systemUptime - lastStep < 0.065 { return }
    if players[cue] == nil { prepare() }
    guard let player = players[cue] else { return }
    for (other, active) in players where cue != other && active.isPlaying { active.stop() }
    player.currentTime = 0
    if player.play(), cue == .browse { lastStep = ProcessInfo.processInfo.systemUptime }
  }

  func stop() {
    for player in players.values { player.stop() }
    players.removeAll()
    lastStep = -Double.infinity
  }
}
