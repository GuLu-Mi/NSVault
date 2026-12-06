import Foundation
import SwiftUI

final class SyncProcess: @unchecked Sendable {
  static let shared = SyncProcess()
  private let queue = DispatchQueue(label: "NSVault.device-sync")
  private var process: Process?
  private var input: FileHandle?
  private var output: FileHandle?
  func call(_ payload: Data) async throws -> Data {
    try await withCheckedThrowingContinuation { continuation in
      queue.async {
        do {
          if self.process?.isRunning != true {
            let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/vault-sync")
            guard FileManager.default.isExecutableFile(atPath: helper.path) else { throw CocoaError(.fileNoSuchFile) }
            let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("NSVault/Sync")
            let process = Process(), input = Pipe(), output = Pipe()
            process.executableURL = helper
            process.arguments = [folder.path, Host.current().localizedName ?? "Mac"]
            process.standardInput = input; process.standardOutput = output
            try process.run()
            self.process = process; self.input = input.fileHandleForWriting; self.output = output.fileHandleForReading
          }
          try self.input?.write(contentsOf: payload + Data([10]))
          var line = Data()
          while line.last != 10 {
            guard let part = self.output?.availableData, !part.isEmpty, line.count < 24 << 20 else { throw CocoaError(.fileReadCorruptFile) }
            line.append(part)
          }
          continuation.resume(returning: line)
        } catch { self.process?.terminateIfRunning(); self.process = nil; continuation.resume(throwing: error) }
      }
    }
  }
}
private extension Process {
  func terminateIfRunning() { if isRunning { terminate() } }
}
struct PairedDevice: Decodable, Identifiable, Equatable {
  let ID, Name: String
  let Last: Double
  var id: String { self.ID }
}
struct SyncConflict: Decodable, Identifiable, Equatable {
  let ID, Field, Game: String
  let Options: [String]
  var id: String { self.ID + Field }
}
struct AlbumTransfer: Decodable, Equatable {
  let Name, Peer: String
  let Done, Total: Int64
}
private struct SyncReply: Decodable {
  let AlbumRevision: UInt64
  let Transfer: AlbumTransfer?
  var error: String?
  let auto: Bool
  let peers: [PairedDevice]?
  let Code, Address, Status, QR: String
  let Revision: UInt64
  let Busy: Bool
  var doc: CollectionFile?
  var conflicts: [SyncConflict]?
}
@MainActor final class DeviceSync: ObservableObject {
  @Published var transfer: AlbumTransfer?
  private var albumRevision: UInt64?
  @Published var automatic = false
  @Published var busy = false
  @Published var peers: [PairedDevice] = []
  @Published var conflicts: [SyncConflict] = []
  @Published var qr: NSImage?
  @Published var code = ""
  @Published var address = ""
  @Published var status = ""
  weak var library: Library?
  private var timer: Timer?, running = false
  private var commands: [[String: Any]] = []
  var editing = false
  var settingsScrolling = false {
    didSet {
      if !settingsScrolling {
        scrollCompletion?.resume()
        scrollCompletion = nil
      }
    }
  }
  private var scrollCompletion: CheckedContinuation<Void, Never>?
  private var lastRevision: UInt64?, lastLocalRevision: UInt64?
  func start(_ library: Library) {
    self.library = library
    if timer == nil {
      timer = Timer.scheduledTimer(withTimeInterval: 3.5, repeats: true) { [weak self] _ in
        Task { @MainActor in self?.tick() }
      }
    }
    tick()
  }
  func tick() {
    guard !running, !settingsScrolling, NSApp.windows.contains(where: { $0.isVisible && !$0.isMiniaturized }) else { return }
    command(["Op":editing ? "status" : "view"])
  }
  func command(_ op: [String: Any]) {
    commands.append(op)
    guard !running else { return }
    running = true
    Task {
      while !commands.isEmpty {
        let q = commands.removeFirst()
        do { try await execute(q) } catch {
          VaultDiagnostics.record(.synchronization, .failed)
          setStatus("设备同步失败")
        }
      }
      running = false
    }
  }
  private func setStatus(_ value: String) {
    if status != value { status = value }
  }
  private nonisolated func request(_ request: [String: Any],
                                   collection: (rows: [CopyRecord], wishes: [WishRecord])? = nil) async throws -> SyncReply {
    var payload = request
    if let collection {
      payload["Doc"] = try Library.syncDocument(rows: collection.rows, wishes: collection.wishes)
    }
    let data = try await SyncProcess.shared.call(JSONSerialization.data(withJSONObject: payload))
    var reply = try JSONDecoder().decode(SyncReply.self, from: data)
    if let doc = reply.doc { reply.doc = try Library.validated(doc) }
    return reply
  }
  private func execute(_ q: [String: Any]) async throws {
    guard let library, library.syncAvailable else { return }
    var op = q["Op"] as? String
    if op == "manual" { try await execute(["Op":"view"]) }
    let originalRevision = library.revision
    let reply: SyncReply
    if op == "view" {
      guard !editing else { return }
      let ping = try await request(["Op":"status"])
      if ping.error == nil, lastRevision == ping.Revision, lastLocalRevision == library.revision {
        op = "status"
        reply = ping
      } else {
        guard !editing, library.revision == originalRevision else { return }
        reply = try await request(q, collection: (library.rows, library.wishes))
      }
    } else {
      reply = try await request(q)
    }
    // Apply replies once the settings view has settled, including momentum scrolling.
    if settingsScrolling {
      await withCheckedContinuation { scrollCompletion = $0 }
    }
    let messages = ["waiting":"请打开对端应用，并确认两端都已更新。","old-peer":"请打开对端应用，并确认两端都已更新。","offline":"设备未连接，请确认两端已打开且在同一局域网。","address":"请输入对方显示的局域网地址。","code":"请检查配对码。","refused":"配对码已过期或设备已取消配对。"]
    if let error = reply.error {
      VaultDiagnostics.record(.synchronization, .failed)
      setStatus(messages[error] ?? "设备同步失败")
      return
    }
    if op == "manual" || op == "pair" {
      VaultDiagnostics.record(.synchronization, .started)
    }
    if transfer != reply.Transfer { transfer = reply.Transfer }
    if albumRevision != reply.AlbumRevision {
      albumRevision = reply.AlbumRevision
      NotificationCenter.default.post(name: .gameAlbumChanged, object: nil)
    }
    if automatic != reply.auto {automatic = reply.auto}; if busy != reply.Busy {busy = reply.Busy}
    if peers != reply.peers ?? [] {peers = reply.peers ?? []}
    if code != reply.Code { qr = Data(base64Encoded: reply.QR).flatMap(NSImage.init(data:)) }
    if code != reply.Code {code = reply.Code}; if address != reply.Address {address = reply.Address}
    if !reply.Status.isEmpty { setStatus(messages[reply.Status] ?? "设备同步失败") }
    else if op == "manual" { setStatus("正在同步…") }
    else if !status.isEmpty && peers.contains(where: { Date().timeIntervalSince1970 - $0.Last < 15 }) { setStatus("") }
    if op == "view" {
      if conflicts != reply.conflicts ?? [] { conflicts = reply.conflicts ?? [] }
      guard !editing, library.revision == originalRevision else { return }
      if let doc = reply.doc {
        if doc.rows != library.rows || doc.wishes != library.wishes {
          try library.commit(doc.rows, wishes: doc.wishes)
        }
        let committed = library.revision
        let ack = try await request(["Op":"ack"], collection: (library.rows, library.wishes))
        if ack.error != nil { setStatus("设备同步失败"); return }
        if committed != library.revision { return }
      }
      lastRevision=reply.Revision;lastLocalRevision=library.revision
    }
  }
}

struct DeviceSyncSettings: View {
  @ObservedObject var sync: DeviceSync
  let language: GameTitleLanguage
  @State private var input = ""
  @State private var address = ""
  @State private var expanded = false
  @State private var mode: PairMode?
  private enum PairMode { case show, enter }

  var body: some View {
    SettingsSection(title: language.text("设备同步")) {
      VStack(alignment: .leading, spacing: 8) {
        HStack {
          Label(language.text("自动同步"), systemImage: "arrow.triangle.2.circlepath")
          Spacer()
          Toggle(language.text("自动同步"), isOn: Binding(get: { sync.automatic }, set: { sync.command(["Op":"auto","Enabled":$0]) }))
            .labelsHidden().toggleStyle(.switch)
        }.frame(minHeight: 26)
        Divider()
        Button { sync.command(["Op":"manual"]) } label: {
          HStack { Label(language.text("立即同步"), systemImage: "desktopcomputer"); Spacer(); Image(systemName: "chevron.right").font(.caption) }
            .frame(minHeight: 26).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(sync.peers.isEmpty || sync.busy)
        if let file = sync.transfer, file.Total > 0 {
          ProgressView(value: Double(file.Done), total: Double(file.Total)) {
            Text(verbatim: "\(file.Peer) · \(file.Name) · \(Int(100 * Double(file.Done) / Double(file.Total)))%").font(.caption).lineLimit(2)
          }.progressViewStyle(.linear)
        }
        ForEach(sync.peers) { peer in
          Divider()
          HStack(spacing: 10) {
            Image(systemName: "desktopcomputer").foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
              Text(verbatim: peer.Name)
              if peer.Last > 0 { Text(language.text("上次同步") + " · " + Date(timeIntervalSince1970: peer.Last).formatted()).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Button(language.text("取消配对")) { sync.command(["Op":"forget","ID":peer.ID]) }.controlSize(.small)
          }
        }
        Divider()
        Button { expanded.toggle();mode = nil;if expanded { sync.command(["Op":"nearby"]) } } label: {
          HStack { Label(language.text("配对设备"), systemImage: "link");Spacer();Image(systemName:expanded ? "chevron.down" : "chevron.right").font(.caption) }
            .frame(minHeight: 26).contentShape(Rectangle())
        }.buttonStyle(.plain)
        if expanded {
          HStack {
            Button(language.text("显示配对码")) { mode = .show; sync.command(["Op":"invite"]) }
            Button(language.text("输入配对码")) { mode = .enter }
          }
          if mode == .show {
            VStack(spacing: 6) {
              if let qr = sync.qr { Image(nsImage: qr).resizable().interpolation(.none).frame(width:128,height:128).accessibilityLabel(language.text("配对码")) }
              if !sync.code.isEmpty {Text(verbatim: sync.code + "\n" + sync.address).textSelection(.enabled).font(.body.monospaced()).multilineTextAlignment(.center)}
            }.frame(maxWidth:.infinity)
          } else if mode == .enter {
            TextField(language.text("配对码"),text:$input).textFieldStyle(.roundedBorder)
            TextField(language.text("局域网地址（选填）"),text:$address).textFieldStyle(.roundedBorder)
            Button(language.text("连接设备")) {sync.command(["Op":"pair","Code":input,"Address":address])}
              .buttonStyle(.borderedProminent).disabled(input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
          }
        }
        if sync.busy || sync.transfer != nil {
          Text(language.text("正在同步…")).font(.caption).foregroundStyle(.secondary)
            .onReceive(Timer.publish(every: 0.8, on: .main, in: .common).autoconnect()) { _ in sync.tick() }
        } else if !sync.status.isEmpty {
          Text(language.text(sync.status)).font(.caption).foregroundStyle(.secondary)
        }
        ForEach(sync.conflicts) { conflict in
          Text((Game.byID[conflict.Game]?.displayTitle(in: language) ?? conflict.Game) + " · " + language.text(["note":"备注","source":"购买渠道","acquired":"购买日期","wishPrice":"目标价","copyPrice":"入手价","targetPrice":"目标价","physicalEdition":"实体版本","printedCode":"卡面编号","market":"地区"][conflict.Field] ?? "选择要保留的更改")).font(.caption)
          ForEach(conflict.Options,id: \.self) { option in
            let fields = (try? JSONSerialization.jsonObject(with: Data(option.utf8))) as? [String:Any] ?? [:]
            Button(fields.isEmpty ? "—" : fields.keys.sorted().map { String(describing: fields[$0]!) }.joined(separator:" · ")) {
              sync.command(["Op":"resolve","ID":conflict.ID,"Field":conflict.Field,"Choice":option])
            }
          }
        }
      }.padding(16)
    }
  }
}
