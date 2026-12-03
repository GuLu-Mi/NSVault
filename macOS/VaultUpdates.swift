import Combine
import Sparkle

final class VaultUpdates: NSObject, ObservableObject, SPUUpdaterDelegate {
  static let shared = VaultUpdates()
  @Published private(set) var available: String?
  @Published private(set) var status: String?
  @Published private(set) var canCheck = false
  private var launchProbe = false
  private var presentLaunchUpdate = false
  private var observation: NSKeyValueObservation?
  private lazy var controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)

  func start() {
    guard observation == nil else { return }
    controller.startUpdater()
    let updater = controller.updater
    observation = updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
      DispatchQueue.main.async {
        guard let self else { return }
        self.canCheck = updater.canCheckForUpdates
        if self.canCheck && self.presentLaunchUpdate {
          self.presentLaunchUpdate = false
          self.install()
        }
      }
    }
    if updater.canCheckForUpdates {
      launchProbe = true
      updater.checkForUpdateInformation()
    }
  }

  func check() {
    guard controller.updater.canCheckForUpdates else { return }
    launchProbe = false
    status = "正在检测更新…"
    controller.updater.checkForUpdateInformation()
  }

  func install() {
    controller.checkForUpdates(nil)
  }

  func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
    presentLaunchUpdate = launchProbe
    launchProbe = false
    available = item.displayVersionString
    status = nil
  }

  func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
    launchProbe = false
    available = nil
    status = "已是最新版本"
  }

  func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
    launchProbe = false
    if (error as NSError).domain == SUSparkleErrorDomain, (error as NSError).code == Int(SUError.noUpdateError.rawValue) {
      updaterDidNotFindUpdate(updater)
    } else {
      status = "暂时无法检测更新，请重试。"
    }
  }
}
