import Foundation

enum VaultDiagnostics {
  enum Event: String, Codable {
    case startup = "app.start"
    case libraryRead = "library.read"
    case libraryWrite = "library.write"
    case albumImport = "album.import"
    case albumPreview = "album.preview"
    case detailRotate = "detail.rotate"
    case synchronization = "sync.status"
    case export = "diagnostics.export"
  }
  enum Result: String, Codable { case ok, failed, started }

  private struct Entry: Codable {
    let time: Date
    let event: Event
    let result: Result
    let count: Int?
    let elapsedMs: Int?
  }
  private struct Report: Encodable {
    let schema = 1
    let app = "NS Vault"
    let platform = "macos"
    let version: String
    let exportedAt: Date
    let events: [Entry]
  }
  private static let key = "vaultDiagnostics.v1"
  private static let retention: TimeInterval = 72 * 60 * 60
  private static let lock = NSLock()

  private static func entries() -> [Entry] {
    guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
    return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
  }
  static func record(_ event: Event, _ result: Result, count: Int? = nil, elapsedMs: Int? = nil) {
    lock.lock()
    defer { lock.unlock() }
    let now = Date()
    var recent = entries().filter { $0.time >= now.addingTimeInterval(-retention) }
    if event == .synchronization, let last = recent.last(where: { $0.event == event }),
       last.result == result, now.timeIntervalSince(last.time) < 10 { return }
    recent.append(Entry(time: now, event: event, result: result, count: count, elapsedMs: elapsedMs))
    if let data = try? JSONEncoder().encode(recent) {
      UserDefaults.standard.set(data, forKey: key)
    }
  }
  static func data() throws -> Data {
    record(.export, .started)
    lock.lock()
    defer { lock.unlock() }
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    return try encoder.encode(Report(version: version, exportedAt: Date(), events: entries()))
  }
}
