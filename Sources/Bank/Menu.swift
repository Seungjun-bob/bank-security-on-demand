import AppKit
import BankCore
import ServiceManagement

/// 늘 켜져 있는 쪽. 메뉴 막대 아이콘만 두고, 창은 Panel이 따로 띄운다.
final class Menu: NSObject, NSApplicationDelegate, NSMenuDelegate {
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength), k = Keeper(), panel = Panel(), bubble = Bubble()
  var update: Update?, turn = 0
  /// 메뉴가 펼쳐져 있나. 그동안에는 말풍선을 띄우지 않는다
  var lit = false

  /// 맥은 창 없는 앱을 재워서 짧게 기다리는 일을 몇 초씩 미룬다. 그러면 사이트가 답을 못 받고 포기한다. 맥이 잠자는 것은 막지 않는다
  let alert = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "은행 사이트가 부르는 것을 기다린다")

  func applicationDidFinishLaunching(_ n: Notification) {
    let m = NSMenu(); m.delegate = self; m.autoenablesItems = false; item.menu = m
    k.changed = { [weak self] in self?.show() }
    panel.heard = { [weak self] in self?.hear($0) }
    bubble.tapped = { [weak self] in self?.open() }
    k.did = { [weak self] on, ids, all in
      guard let s = self, s.k.tells, !s.lit else { return }
      let less = s.k.shown.less
      s.bubble.say(on, ids, foot: on ? (all ? "모두 끄기를 누를 때까지 켜 둬요" : "사이트를 닫으면 다시 꺼져요\n설치하라고 나오면 새로고침하세요") : less > 0 && s.k.shown.on.isEmpty ? "메모리 \(less)MB를 절약하고 있어요" : "", from: s.item.button)
    }
    k.found = { [weak self] n in guard let s = self, s.panel.run == nil, !s.lit else { return }; s.bubble.ask(n, from: s.item.button) }
    k.stale = { [weak self] in guard let s = self, s.panel.run == nil, !s.lit else { return }; s.bubble.ask("업데이트를 마쳐 주세요", "맥 암호를 한 번 입력하면 돼요", "눌러서 계속해 주세요", from: s.item.button) }
    icon(false)
    NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.k.q.asyncAfter(deadline: .now() + 5) { self?.k.settle() } }
    for n in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didActivateApplicationNotification] {
      NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main) { [weak self] x in
        guard let s = self, let u = (x.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleURL, s.browsers.contains(u.standardizedFileURL.path) else { return }
        s.k.near(new: n == NSWorkspace.didLaunchApplicationNotification)
      }
    }
    k.q.async { self.k.settle() }
    k.q.asyncAfter(deadline: .now() + (k.set.object(forKey: "scan") as? Double ?? Double(k.set.string(forKey: "scan") ?? "") ?? 60)) { self.k.scan() } // 맥을 막 켰으면 다 뜰 때까지 기다린다
    if !k.set.bool(forKey: "started") { k.set.set(true, forKey: "started"); open() } else if k.set.bool(forKey: "show") { open() }
    update = Update { [weak self] in guard let s = self else { return false }; return s.panel.run == nil && !s.k.shown.busy && !(s.k.shown.going && !s.k.shown.on.isEmpty) }
    panel.closed = { [weak self] in self?.update?.poke() }
    #if DEV || TRY // 내놓는 판에는 없다. 있으면 다른 프로그램이 우리 앱에 시켜 보안 프로그램을 끌 수 있다
    for (i, t) in (k.set.string(forKey: "do") ?? "").split(separator: ";").enumerated() { // 시험용: "begin;now;finish"처럼 누른 것을 흉내 낸다
      let p = t.split(separator: "|").map(String.init)
      DispatchQueue.main.asyncAfter(deadline: .now() + 2 + Double(i) * 3) { 
        #if !TRY
        if p[0] == "drop" { return } // 지우기는 창에서 확인을 받아야만 한다. 시험판만 빼고
        #endif
        self.hear(Ask(what: p[0], id: p.count > 1 ? p[1] : "", on: p.last == "1")) }
    }
    #endif
  }
  /// 웹 주소를 열 수 있는 앱 모두. 이름을 적어 두지 않고 맥에 물어본다
  private lazy var browsers = Set(NSWorkspace.shared.urlsForApplications(toOpen: URL(string: "https://seisalab.com")!).map(\.standardizedFileURL.path))
  func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows f: Bool) -> Bool { open(); return false }

  func open() { turn += 1; let new = panel.run == nil; if new { panel.start() } else { panel.yield() }; k.refresh(new: new); show() }
  func show() {
    var s = k.shown
    s.turn = turn; s.login = SMAppService.mainApp.status == .enabled; s.updates = update != nil
    s.version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    icon(!s.on.isEmpty && s.going)
    panel.tell(s)
    update?.poke()
  }
  func icon(_ on: Bool) {
    let i = NSImage(systemSymbolName: on ? "shield.fill" : "shield", accessibilityDescription: on ? "보안 프로그램 켜져 있음" : "보안 프로그램 필요할 때만")
    i?.isTemplate = true
    item.button?.image = i
  }

  func menuWillOpen(_ m: NSMenu) { lit = true; bubble.hide() }
  func menuDidClose(_ m: NSMenu) { lit = false }
  func menuNeedsUpdate(_ m: NSMenu) {
    m.removeAllItems()
    let s = k.shown
    func text(_ t: String) { let i = NSMenuItem(title: t, action: nil, keyEquivalent: ""); i.isEnabled = false; m.addItem(i) }
    func add(_ t: String, _ a: Selector, _ on: Bool = false) { let i = NSMenuItem(title: t, action: a, keyEquivalent: ""); i.target = self; i.state = on ? .on : .off; m.addItem(i) }
    text(Words.title(s)); text(Words.menu(s))
    m.addItem(.separator())
    if !s.rows.isEmpty { // 둘 다 늘 같은 자리에 둔다. 할 것이 없으면 흐리게
      add("모두 켜기", #selector(finish)); m.items.last?.isEnabled = s.can(on: true)
      add("모두 끄기", #selector(begin)); m.items.last?.isEnabled = s.can(on: false)
      m.addItem(.separator())
    }
    let l = Words.recent(s.runs)
    if !l.isEmpty { text("최근 기록"); for t in l { text(t) }; m.addItem(.separator()) }
    if s.going { add("사이트 열면 자동으로 켜기", #selector(flip), s.auto) }
    if !s.rows.isEmpty { add("켜고 끌 때 알려 주기", #selector(tells), s.tell); m.addItem(.separator()) }
    add("설치된 프로그램 보기…", #selector(window))
    if update != nil { add("업데이트 확인…", #selector(fresh)) }
    add(s.going ? "모두 켜고 종료" : "종료", #selector(quit))
    k.refresh()
  }
  @objc func tells() { k.tells.toggle(); k.refresh() }
  @objc func finish() { k.finish() }
  @objc func begin() { start() }
  @objc func flip() { k.auto(!k.auto) }
  @objc func window() { open() }
  @objc func fresh() { update?.check() }
  @objc func quit() { if k.going { k.finish { NSApp.terminate(nil) } } else { NSApp.terminate(nil) } }

  func start() {
    k.begin()
    // 꺼 둔 동안에는 우리 앱이 떠 있어야 은행을 열 때 켤 수 있다
    if k.going, Bundle.main.bundlePath.hasPrefix("/Applications/") { try? SMAppService.mainApp.register() }
  }
  func hear(_ a: Ask) {
    switch a.what {
    case "begin": start()
    case "finish": k.finish()
    case "now": k.now()
    case "keep": k.keep(a.id, a.on)
    case "auto": k.auto(a.on)
    case "drop": k.drop(a.id.split(separator: ",").map(String.init))
    case "tidy": k.tidy(a.id)
    case "adopt": k.adopt(a.id, keep: a.on)
    case "upgrade": k.upgrade()
    case "login": try? a.on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
    case "settings": SMAppService.openSystemSettingsLoginItems()
    case "quit": quit()
    default: break
    }
    show()
  }
}
