import Foundation
import Sparkle

/// 새 판을 하루에 한 번 확인한다. 자동으로 해 두면 창을 안 열어 둔 때 조용히 바꾸고 다시 켠다. 은행을 쓰는 중이면 다 쓸 때까지 미룬다.
final class Update: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
  private var c: SPUStandardUpdaterController!
  private let idle: () -> Bool
  /// 받아 두고 아직 못 바꾼 새 판
  private var later: (() -> Void)?
  /// 새 판을 받을 주소가 들어 있는 앱에서만 만든다
  init?(idle: @escaping () -> Bool) {
    guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return nil }
    self.idle = idle
    super.init()
    c = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
  }
  var auto: Bool { get { c.updater.automaticallyDownloadsUpdates } set { c.updater.automaticallyDownloadsUpdates = newValue } }
  func check() { c.checkForUpdates(nil) }
  func quietly() { c.updater.checkForUpdatesInBackground() }
  func updater(_ u: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem, immediateInstallationBlock now: @escaping () -> Void) -> Bool {
    later = now; poke()
    return true
  }
  /// 창을 닫았거나 은행을 다 썼을 때 부른다. 바꾸는 동안 우리 앱이 꺼져서, 쓰는 중이면 은행 연결이 끊긴다
  func poke() { guard let now = later, idle() else { return }; later = nil; DispatchQueue.main.async(execute: now) }
}
