import AppKit
import BankCore

/// 도우미가 앱에 말을 걸 때 받는 것
final class Ring: NSObject, Back {
  let f: (@escaping () -> Void) -> Void
  init(_ f: @escaping (@escaping () -> Void) -> Void) { self.f = f }
  func closing(_ back: @escaping () -> Void) { f(back) }
}

/// 언제 끄고 켤지 정한다. 실제로 끄고 켜는 것은 관리자 도우미가, 사이트를 기다리는 것은 Gate가 한다.
final class Keeper {
  let set = UserDefaults.standard, q = DispatchQueue(label: "bank.keeper")
  /// 상태가 바뀌면 부른다(메인에서)
  var changed: () -> Void = {}
  /// 우리가 켜거나 껐을 때 부른다(메인에서). 켰나, 무엇을, 모두 켜기를 눌렀나
  var did: (Bool, [String], Bool) -> Void = { _, _, _ in }
  /// 표에 없는 은행 프로그램을 처음 찾았을 때 부른다(메인에서)
  var found: (String) -> Void = { _ in }
  /// 업데이트를 마치려면 맥 암호가 있어야 한다. 한 번만 부른다(메인에서)
  var stale: () -> Void = {}
  /// 메인에서 보는 마지막 모습. 끄고 켜는 동안에도 화면이 멈추지 않게 따로 둔다
  private(set) var shown = Sight()
  private var items: [Item] = [], mine: Int64 = 0, start: [String: Double] = [:], gates: [String: Gate] = [:], busy = false, note: String?, good: String?, cutting = false, disk: [String: Int] = [:], others: [String] = []
  private var link: NSXPCConnection?, tick: DispatchSourceTimer?, eyes: [DispatchSourceFileSystemObject] = [], again: DispatchWorkItem?, renewed = false

  // MARK: 설정
  var going: Bool { get { set.bool(forKey: "going") } set { set.set(newValue, forKey: "going") } }
  var auto: Bool { get { set.object(forKey: "auto") == nil || set.bool(forKey: "auto") } set { set.set(newValue, forKey: "auto") } }
  /// 마지막 신호가 끊기고 다시 끌 때까지. 은행이 스스로 로그아웃하는 10분에 맞춘다. 더 짧으면 로그인해 둔 채로 꺼질 수 있다
  var idle: Double { let v = set.double(forKey: "idle"); return v > 0 ? v : 600 }
  /// 끄기 직전에 재 둔 메모리
  var was: [String: Int] { get { set.dictionary(forKey: "was") as? [String: Int] ?? [:] } set { set.set(newValue, forKey: "was") } }
  /// 마지막으로 켜져 있던 때. 사이트가 불러서 켠 때를 적고, 처음 끌 때는 끄는 때를 적는다
  var last: [String: Double] { get { set.dictionary(forKey: "last") as? [String: Double] ?? [:] } set { set.set(newValue, forKey: "last") } }
  /// 켜고 끈 기록. 이 맥 안에만 둔다
  private lazy var runs: Runs = { var r = Runs((set.data(forKey: "runs")).flatMap { try? JSONDecoder().decode([Run].self, from: $0) } ?? []); r.boot(Proc.boot()); return r }()
  /// 켜고 끌 때 메뉴 막대 아래에 잠깐 알려 줄까
  var tells: Bool { get { set.object(forKey: "tell") == nil || set.bool(forKey: "tell") } set { set.set(newValue, forKey: "tell") } }
  /// 늘 켜 둘 것인가. 고르지 않았으면 저절로 켜지는 것을 확인했거나, 듣는 자리가 보여서 껐다 켜 볼 수 있는 것만 끈다. q에서만 부른다
  func keep(_ p: Prog) -> Bool { stuck.contains(p.id) || failed.contains(p.id) || (set.dictionary(forKey: "keep") as? [String: Bool])?[p.id] ?? !(p.sure || learned[p.id] != nil || hears(p)) }
  private func hears(_ p: Prog) -> Bool { items.first { $0.id == p.id }?.ears?.isEmpty == false }
  /// 자리를 다른 프로그램이 쓰고 있어서 켜 둔 것. 앱을 다시 켜거나 다시 고르면 또 해 본다. q에서만 고친다
  private var stuck = Set<String>()
  func keep(_ id: String, _ on: Bool) { var d = set.dictionary(forKey: "keep") as? [String: Bool] ?? [:]; d[id] = on; set.set(d, forKey: "keep"); q.async { self.stuck.remove(id); self.failed.remove(id); self.note = nil; self.settle() } }

  func log(_ s: String) { if let f = set.string(forKey: "log"), let h = FileHandle(forWritingAtPath: f) { h.seekToEndOfFile(); h.write(Data(String(format: "%.2f %@\n", Date().timeIntervalSince1970, s).utf8)); try? h.close() } }
  /// q에서만 부른다
  private func tell() {
    if old, going, set.integer(forKey: "told") < Name.safe { set.set(Name.safe, forKey: "told"); DispatchQueue.main.async { self.stale() } }
    mark(); let s = sight(); let d = said; said = []; DispatchQueue.main.async { self.shown = s; self.changed(); for (on, ids, all) in d { self.did(on, ids, all) } } }
  /// 켜지고 꺼진 것을 적는다. 항상 켜 두는 것은 적지 않는다
  private func mark() {
    let now = Date().timeIntervalSince1970; var new = false
    for i in items where !i.left && i.id != trying { if let p = Table.by(i.id), !keep(p) || !i.on { new = runs.see(i.id, i.on, start: start[i.id], now: now) || new } }
    for r in runs.all where r.off == nil && !items.contains(where: { $0.id == r.id && !$0.left }) { new = runs.see(r.id, false, start: nil, now: now) || new } // 지운 것
    if new { set.set(try? JSONEncoder().encode(runs.all), forKey: "runs") }
  }
  /// 알릴 것을 모아 두었다가 다음 tell에서 새 모습과 같이 보낸다
  private var said: [(Bool, [String], Bool)] = []
  private func say(_ on: Bool, _ ids: [String], all: Bool = false) { if !ids.isEmpty { said.append((on, ids, all)) } }
  private func say(_ n: String?) { shown.note = n; changed(); q.async { self.note = n } }

  // MARK: 도우미
  static var ready: Bool { FileManager.default.fileExists(atPath: Name.tool) && FileManager.default.fileExists(atPath: Name.plist) }
  /// 스스로 못 바꾸는 옛 도우미인가. 하던 일은 그대로 된다. 새 일은 맥 암호를 받아 새로 깐 다음부터 한다
  private var old = false
  /// 지금 도우미의 판 번호. 새것으로 바꾸지 못했으면 옛 도우미가 아는 일만 시킨다
  private var level = Name.step
  /// 도우미가 꺼져 있나. 시스템 설정에서 이 앱의 백그라운드 실행을 끄면 이렇게 된다. 그동안은 아무것도 끄지 않는다
  private var shut = false, misses = 0, soon: DispatchWorkItem?
  private func block() {
    guard !shut else { return }
    shut = true; log("도우미가 꺼져 있음"); halt(); busy = false
    for g in Array(gates.values) + Array(bridge.values) { g.q.sync { g.stop() } }
    gates = [:]; bridge = [:]; beat()
  }
  /// 잠깐 끊긴 것이면 곧 다시 잇고, 도우미가 꺼져 있으면 30초에 한 번만 본다
  private func later() { soon?.cancel(); let w = DispatchWorkItem { [weak self] in self?.settle() }; soon = w; q.asyncAfter(deadline: .now() + (shut ? 30 : 2), execute: w) }
  private func open() {
    guard link == nil else { return }
    let c = NSXPCConnection(machServiceName: Name.helper, options: .privileged)
    c.remoteObjectInterface = NSXPCInterface(with: Work.self)
    c.setCodeSigningRequirement(Name.rule(Name.helper))
    let lost: () -> Void = { [weak self, weak c] in self?.q.async { guard let s = self, s.link === c else { return }; s.link = nil; if s.going { s.later() } } }
    c.interruptionHandler = lost; c.invalidationHandler = lost
    c.exportedInterface = NSXPCInterface(with: Back.self)
    c.exportedObject = Ring { [weak self] back in self?.q.async { guard let s = self else { return back() }; if s.going { s.misses = 3; s.block(); s.q.asyncAfter(deadline: .now() + 0.5) { s.link?.invalidate(); s.link = nil; s.later() }; s.q.asyncAfter(deadline: .now() + 5) { s.look(); s.tell() } }; back() } } // 옛 연결은 버린다. 붙들고 있으면 다시 켜도 답이 안 온다
    c.resume()
    link = c
    // 시스템 설정에서 꺼 두면 거절도 답도 없이 걸려 있다. 짧게 기다리고, 답이 없으면 끊고 나중에 새로 건다. 걸어 둔 채로는 다시 켜도 답이 안 온다
    let step: Int? = ask({ $0.hello(Bundle.main.bundlePath, back: $1) }, limit: shut ? 4 : 8)
    if step == nil { misses += 1; link?.invalidate(); link = nil; log("도우미가 답하지 않음 \(misses)"); if going { later() }; return }
    misses = 0; level = step ?? 0; old = level < Name.safe
    if !old, level < Name.step, !renewed {
      renewed = true // 새 판의 도우미로 바꾼다. 암호는 다시 안 묻는다
      let ok: Bool? = ask { $0.renew(Bundle.main.bundlePath + "/Contents/Library/" + Name.helper, back: $1) }
      log("도우미 바꾸기 \(ok ?? false)")
      link?.invalidate(); link = nil; Thread.sleep(forTimeInterval: 1.5); open()
    }
  }
  /// 답을 기다린다. q에서만 부른다
  private func ask<T>(_ f: @escaping (Work, @escaping (T) -> Void) -> Void, limit: Double = 40) -> T? {
    if link == nil { open() }
    guard let c = link else { return nil }
    let s = DispatchSemaphore(value: 0), box = NSLock(); var v: T?
    let w = c.remoteObjectProxyWithErrorHandler { [weak self] e in self?.log("도우미 오류 \(e.localizedDescription)"); s.signal() } as? Work
    guard let w else { return nil }
    f(w) { r in box.lock(); v = r; box.unlock(); s.signal() }
    guard s.wait(timeout: .now() + limit) == .success else { return nil }
    box.lock(); defer { box.unlock() }; return v
  }

  // MARK: 살펴보기
  /// 도우미가 있으면 맥 전체 것까지, 없으면 볼 수 있는 것만 본다
  private func look() {
    if Self.ready, !shut || link != nil, let d: Data = ask({ $0.look($1) }), let l = try? JSONDecoder().decode([Item].self, from: d) { more = l.compactMap(\.new); Table.more = more.map(\.prog); items = l.filter { $0.id != Item.own }; mine = l.first { $0.id == Item.own }?.mem ?? 0 } else { items = Find.fill(Find.look(home: NSHomeDirectory())) }
    start = Find.began(); span()
  }
  /// 켜 두기로 한 것이 옆 자리에 열려 있으면 원래 자리에서 받아 이어 준다. 은행을 쓰는 중일 수 있어서 껐다 켜지 않는다. 우리 앱이 끝나면 도우미가 원래 자리로 되돌린다
  private var bridge: [String: Gate] = [:]
  private func span() {
    for i in items where trying != i.id {
      if let b = bridge[i.id], !i.on || gates[i.id] != nil { b.q.sync { b.stop() }; bridge[i.id] = nil }
      guard i.on, gates[i.id] == nil, bridge[i.id] == nil, let e = i.ears, let p = Table.by(i.id).map(taught), Learn.strayed(p.doors, e) else { continue }
      let g = make(p); g.stuck = {}; g.dead = {}; bridge[i.id] = g; g.q.sync { g.on() }; log("\(i.id) 원래 자리에서 이어 준다 \(e.map(\.port))")
    }
  }
  /// new는 창을 새로 열 때. 지난번에 삭제했다는 말은 치운다
  func refresh(new: Bool = false) { q.async { if new { self.good = nil; self.scan() }; if self.shut, self.link == nil { self.open() }; self.look(); self.weigh(); if self.shut, self.misses == 0 { self.settle() } else { self.tell() } } }
  /// 저장 공간과 건드리지 않는 것. 창이나 메뉴를 열 때만 본다
  private func weigh() { disk = [:]; for i in items { if let p = Table.by(i.id) { disk[p.id] = Drop.size(p, home: NSHomeDirectory()) } }; others = Others.names() }

  /// 앱을 켜고 처음 한 번 확인했나
  private var sound = false
  /// 지금 있어야 할 모습으로 맞춘다. 꺼 둘 것이 켜져 있으면 끄고, 켜 둘 것이 꺼져 있으면 켠다
  func settle() {
    // 꺼 두는 중이 아닌데 도우미가 꺼 둔 것이 있으면 모두 켠다. 모두 끄기를 누르자마자 전원이 나가면 설정만 사라져서 은행이 안 되는 채로 남는다
    guard going else { if Self.ready, !sound { sound = true; let ok: Bool? = ask { $0.leave($1) }; log("꺼 두는 중이 아님 \(ok ?? false)") }; look(); tell(); return }
    sound = true
    guard Self.ready else { note = "맥 암호를 한 번 더 입력해야 해요. \"모두 끄기\"를 다시 눌러 주세요."; going = false; look(); tell(); return }
    if shut, link == nil { open() }
    look()
    if misses > 0 { if misses >= 3 { block() }; later(); tell(); return }
    if shut { shut = false; log("도우미가 다시 켜짐") }
    var off: [Prog] = [], on: [String] = []
    for i in items where !i.left {
      guard let p = Table.by(i.id), p.id != trying, !line.contains(where: { $0.id == p.id }) else { continue }
      if keep(p) { if let g = gates.removeValue(forKey: p.id) { g.q.sync { g.stop() }; on.append(p.id) } else if !i.on { on.append(p.id) }; continue }
      let g = gate(p), s = g.q.sync { g.state }
      if s == .awake || s == .waking || (s == .rest && !i.on) { continue }
      if i.on, using(p) { g.q.sync { g.on() }; log("\(p.id) 쓰는 중이라 그대로 둔다") } else { off.append(p) } // 은행을 쓰는 중에 앱을 켰거나 방금 깔았다
    }
    let gone = gates.keys.filter { k in !items.contains { $0.id == k && !$0.left } }
    for k in gone { if let g = gates.removeValue(forKey: k) { g.q.sync { g.stop() } } }
    if !on.isEmpty { let r: [String]? = ask { $0.wake(on, back: $1) }; log("늘 켜 둠 \(r ?? [])") }
    // 이 맥에서 아직 안 해 본 것은 하나씩 껐다 켜 보고 끈다
    let new = off.filter(untried), old = off.filter { p in !new.contains { $0.id == p.id } }
    if !old.isEmpty { rest(old) }
    if !on.isEmpty { look() }
    beat(); watch(); if !new.isEmpty { test(new) }; tell(); ahead(every: 1200, .utility)
  }
  private func gate(_ p: Prog) -> Gate {
    if let g = gates[p.id] { return g }
    let g = make(taught(p)); gates[p.id] = g; return g
  }
  private func make(_ p: Prog) -> Gate {
    if let b = bridge.removeValue(forKey: p.id) { b.q.sync { b.stop() } }
    let g = Gate(p, q: DispatchQueue(label: "bank.gate." + p.id), wake: { [weak self] p, back in
      self?.warm(p)
      self?.q.async { guard let s = self else { return back(false) }; let t = Date()
        let r: [String]? = s.ask { s.level < 6 ? $0.wake([p.id], back: $1) : $0.rouse([p.id], back: $1) }; if r == [p.id] { s.woke.insert(p.id) }; s.log("\(p.id) 켬 \(r ?? []) \(Int(Date().timeIntervalSince(t) * 1000))ms"); back(r == [p.id]) }
    }, changed: { [weak self] g, st in self?.q.async { self?.moved(g, st) } })
    g.stuck = { [weak self] in self?.q.async { guard let s = self, s.gates[p.id] != nil else { return }; s.log("\(p.id) 자리를 못 잡아서 켜 둔다"); s.stuck.insert(p.id); s.note = "\(p.name) 프로그램은 다른 앱과 겹쳐서 계속 켜 두었어요."; s.settle() } }
    g.bare = { [weak self] in self?.q.async { guard let s = self else { return }; let n: Int? = s.ask { $0.hello(Bundle.main.bundlePath, back: $1) }; s.log("보조 주소 다시 만듦 \(n ?? 0)") } }
    // 켜졌는데 아무 데도 안 듣고 있으면 꺼 둔다. 사이트가 다시 부르면 새로 켠다. 볼 수 없는 것(관리자 것)과 다른 자리에서 듣는 새 판은 건드리지 않는다
    g.dead = { [weak self] in self?.q.async {
      guard let s = self, s.gates[p.id] === g, g.q.sync(execute: { g.state }) == .awake, !p.jobs.contains(where: \.sys) || p.id == "astx" else { return }
      let l = Proc.of(p).filter { Proc.mem($0.pid) > 0 }; s.log("\(p.id) 안 열림 \(l.count)")
      if !l.isEmpty, !l.contains(where: { Proc.hears($0.pid) }) { s.rest([p]); s.said = []; s.beat(); s.tell() }
    } }
    return g
  }
  /// 오래 꺼 둔 것은 켜는 순간 필요한 파일을 한꺼번에 읽어 준다. 그러지 않으면 사이트가 기다리다 포기한다
  private let sheets = (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.path ?? NSTemporaryDirectory()) + "/" + Name.app + "/warm"
  /// 하나를 부르면 곧 다른 것도 부른다(신한은행은 안랩 다음에 INISAFE). 그래서 그것부터 읽고 나머지도 이어서 읽는다
  private func warm(_ p: Prog) {
    DispatchQueue.global(qos: .userInitiated).async {
      let t = Date(), home = NSHomeDirectory(), n = Warm.load([p], home: home, dir: self.sheets); self.log("\(p.id) 미리 읽음 \(n)MB \(Int(Date().timeIntervalSince(t) * 1000))ms")
      self.q.async { self.ahead(every: 60, .userInitiated) }
    }
  }
  private var warmed = -1e9
  /// 꺼 둔 것들이 쓸 부분을 미리 읽는다. 맥을 켠 뒤, 브라우저를 새로 켤 때, 오래 쉬었다 돌아왔을 때, 하나가 켜졌을 때만. every초 안에 했으면 안 한다. q에서만 부른다
  private func ahead(every: Double, _ how: DispatchQoS.QoSClass) {
    guard going, auto, !ProcessInfo.processInfo.isLowPowerModeEnabled || how == .userInitiated, Awake.now - warmed > (set.object(forKey: "pace") == nil ? every : set.double(forKey: "pace")) else { return } // pace는 시험용
    let l = gates.values.filter { g in g.q.sync { g.state == .rest } }.map(\.prog).sorted { $0.id < $1.id }
    guard !l.isEmpty else { return }
    warmed = Awake.now
    DispatchQueue.global(qos: how).async { let t = Date(), n = Warm.load(l, home: NSHomeDirectory(), dir: self.sheets, ways: how == .utility ? 4 : 8); self.log("모두 미리 읽음 \(n)MB \(Int(Date().timeIntervalSince(t) * 1000))ms") }
  }
  /// 브라우저를 켰거나(new) 다시 앞에 띄웠을 때 부른다. 이미 떠 있던 것은 한 시간에 한 번만
  func near(new: Bool) { q.async { self.ahead(every: new ? 1200 : 3600, .utility) } }
  /// 이 판에서 처음 켜졌으면 무엇을 읽었는지 적어 둔다
  private func jotdown(_ p: Prog) { DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 4) { if !Warm.has(p, home: NSHomeDirectory(), dir: self.sheets) { let n = Warm.save(p, home: NSHomeDirectory(), dir: self.sheets); self.log("\(p.id) 읽은 곳 적음 \(n)MB") } } }
  /// 사이트가 불러서 막 켠 것
  private var woke = Set<String>()
  private func moved(_ g: Gate, _ s: Gate.State) {
    guard gates[g.prog.id] === g else { return } // 모두 켜기나 항상 켜 두기로 치운 문지기가 뒤늦게 "꺼짐"이라고 알려 온 것
    log("\(g.prog.id) \(s)")
    if trying == g.prog.id { return } // 껐다 켜 보는 중이다. 화면과 기록에는 끝난 다음에 적는다
    if let i = items.firstIndex(where: { $0.id == g.prog.id }) { if s != .leaving { items[i].on = s == .awake || s == .waking } } // 끄는 것은 rest가 적는다. 뒤늦게 온 "끄는 중"이 덮어쓰면 기록이 한 줄 더 생긴다
    if s == .awake { last[g.prog.id] = Date().timeIntervalSince1970; start[g.prog.id] = Proc.now(g.prog); jotdown(g.prog); beat(); if woke.remove(g.prog.id) != nil { say(true, [g.prog.id]); mates() } }
    tell()
  }
  /// 듣는 자리가 없어서 스스로는 못 켜는 것(TouchEn). 꺼 두기로 고르셨으면 다른 것이 켜질 때 같이 켠다
  private func mates() {
    let l = gates.values.filter { g in g.prog.doors.isEmpty && g.q.sync { g.state == .rest } }
    guard !l.isEmpty else { return }
    l.forEach { warm($0.prog) }
    let r: [String] = ask { $0.wake(l.map(\.prog.id), back: $1) } ?? []; log("같이 켬 \(r)")
    for g in l where r.contains(g.prog.id) { g.q.sync { g.on() } }
  }
  /// 끄기 전에 메모리와 마지막으로 켜져 있던 때를 적어 둔다
  private func jot(_ l: [Prog]) {
    var w = was
    for p in l { if let i = items.first(where: { $0.id == p.id }), i.on, i.mem > 0, w[p.id] == nil || Date().timeIntervalSince1970 - (start[p.id] ?? 0) > 60 { w[p.id] = Int(i.mem) } } // 막 켜졌을 때는 덜 쓰고 있어서 적지 않는다
    was = w
    var t = last
    for p in l where (t[p.id] ?? 0) < (start[p.id] ?? .infinity) { t[p.id] = Date().timeIntervalSince1970 }
    last = t
  }
  /// still이면 알리지 않는다
  private func rest(_ l: [Prog], still: Bool = false) {
    jot(l)
    for p in l { let g = gate(p); g.q.sync { g.leave() } }
    let r: [String] = ask { $0.sleep(l.map(\.id), back: $1) } ?? []
    log("끔 \(r)")
    let had = l.filter { p in items.contains { $0.id == p.id && $0.on } }.map(\.id).filter(r.contains)
    for p in l {
      let g = gate(p)
      if let i = items.firstIndex(where: { $0.id == p.id }) { items[i].on = !r.contains(p.id); if r.contains(p.id) { items[i].mem = 0 } }
      g.q.sync { if !r.contains(p.id) { g.on() } else if auto { g.rest() } else { g.stop() } }
    }
    if !still { say(false, had) }
  }
  private func ports(_ p: Prog) -> Set<Int> { Set(taught(p).doors.flatMap { [$0.port] + $0.moves }) }
  /// 지금 쓰거나 방금 쓴 번호. 짧게 부르고 끊는 사이트는 이것으로만 알 수 있다
  private func lately(_ l: [Prog]) -> Set<Int> { let n = Array(Set(l.flatMap(ports))); return n.isEmpty || level < 6 || shut ? [] : Set(ask { $0.used(n, back: $1) } ?? []) }
  /// 사이트와 지금 이어져 있거나 방금 이어졌나
  private func using(_ p: Prog, _ seen: Set<Int>? = nil) -> Bool {
    let ports = ports(p)
    return !(seen ?? lately([p])).isDisjoint(with: ports) || Proc.of(p).contains { Proc.busy($0.pid, ports) }
  }

  // MARK: 껐다 켜 보기
  /// 이 맥에서 껐다 켜 보고 배운 자리
  private lazy var learned: [String: Learn] = set.data(forKey: "learned").flatMap { try? JSONDecoder().decode([String: Learn].self, from: $0) } ?? [:]
  /// 다시 안 켜져서 켜 둔 것. 앱을 다시 켜거나 다시 고르면 또 해 본다
  private var failed = Set<String>()
  private var line: [Prog] = [], trying: String?, count = 0, round = 0, done: [String] = []
  private func taught(_ p: Prog) -> Prog { var p = p; if let l = learned[p.id], !l.doors.isEmpty { p.doors = l.doors }; return p }
  /// 이 맥에서 아직 안 해 봤거나 그 뒤로 새 판이 된 것. 자동으로 켜지 않기로 했으면 해 볼 것이 없다
  private func untried(_ p: Prog) -> Bool { auto && hears(p) && learned[p.id]?.stamp != Find.stamp(p, home: NSHomeDirectory()) }
  private func test(_ l: [Prog]) {
    let new = l.filter { p in p.id != trying && !line.contains { $0.id == p.id } }
    line += new; count += new.count
    if trying == nil { next() }
  }
  private func halt() { round += 1; line = []; trying = nil; count = 0; done = [] }
  /// 하나씩 한다. 하나 하는 동안에도 그 사이사이에 다른 사이트가 부르는 것을 켤 수 있다
  private func next() {
    guard going, !line.isEmpty else { let d = done; halt(); say(false, d); busy = false; scan(); beat(); tell(); return }
    let p = line.removeFirst(), t = round
    trying = p.id; look(); tell()
    guard let i = items.first(where: { $0.id == p.id }), i.on, let e = i.ears, !e.isEmpty, !keep(p) else { return skip() }
    if using(p) { trying = nil; let g = gate(p); g.q.sync { if g.state != .awake { g.on() } }; log("\(p.id) 쓰는 중이라 나중에 해 본다"); return next() }
    jot([p]); attempt(p, e, 0, t)
  }
  private func skip() { q.async { self.next() } }
  /// 끄고, 자리를 지키고, 사이트처럼 불러 본다. 두 번까지
  private func attempt(_ p: Prog, _ ears: [Ear], _ n: Int, _ t: Int, six: Bool = false) {
    let known = (learned[p.id]?.doors ?? []) + p.doors; var plan = Learn.plan(ears, known: known, six: six)
    guard !plan.isEmpty else { return lose(p) }
    DispatchQueue.global().async {
      var main: [Int: SecCertificate] = [:]
      let lock = NSLock() // 여러 자리를 한꺼번에 두드린다. 답이 없는 자리는 2초 넘게 걸린다
      DispatchQueue.concurrentPerform(iterations: plan.count) { n in if let c = Knock.cert(plan[n].port) { lock.lock(); main[plan[n].port] = c; lock.unlock() } }
      // ::1에서 받는 방법은 사이트가 localhost로 부를 때만 통한다. 인증서가 localhost용이 아니면 되는 것처럼 보여도 믿지 않고, 같은 방법으로 한 번 더 해 본다
      if plan.contains(where: { d in d.way == .six && !p.doors.contains(d) && main[d.port].map { !Knock.named($0, "localhost") } ?? true }) { plan = Learn.plan(ears, known: known) }
      let plan = plan
      self.q.async {
        guard t == self.round else { return }
        if let g = self.gates.removeValue(forKey: p.id) { g.q.sync { g.stop() } }
        var x = p; x.doors = plan
        let g = self.make(x); self.gates[p.id] = g; g.q.sync { g.leave() }
        let r: [String] = self.ask { $0.sleep([p.id], back: $1) } ?? []
        guard r == [p.id] else { self.log("\(p.id) 안 꺼짐"); return self.lose(p) }
        g.q.sync { g.rest() }
        DispatchQueue.global().async {
          for _ in 0..<50 { if g.q.sync(execute: { g.held }) { break }; usleep(100_000) }
          let at = Awake.now
          var ok = g.q.sync { g.held }
          if ok { if !main.isEmpty {
            // 사이트처럼 여러 자리를 한꺼번에 건다. 걸린 채로 있어도 진짜가 그 자리를 여는지까지 본다
            let l = plan.filter { main[$0.port] != nil }, s = l.map { Knock.dial($0.port, six: $0.way == .six) }; var good = [Bool](repeating: false, count: l.count)
            DispatchQueue.concurrentPerform(iterations: l.count) { n in if let u = s[n], let c = Knock.cert(on: u, wait: 15), Knock.same(c, main[l[n].port]!) { lock.lock(); good[n] = true; lock.unlock() } }
            ok = good.allSatisfy { $0 }
          } else { ok = Knock.touch(plan[0].port, wait: 15) { g.q.sync { g.found } } } }
          let took = Awake.now - at
          if ok { usleep(plan.count > 1 ? 1_200_000 : 200_000); if !Warm.has(p, home: NSHomeDirectory(), dir: self.sheets) { Warm.save(p, home: NSHomeDirectory(), dir: self.sheets) } } // 다른 자리까지 다 열 틈
          self.q.async { if t == self.round { self.judge(p, g, plan, ears, n, t, ok, took) } }
        }
      }
    }
  }
  private func judge(_ p: Prog, _ g: Gate, _ plan: [Door], _ ears: [Ear], _ n: Int, _ t: Int, _ ok: Bool, _ took: Double) {
    guard gates[p.id] === g else { return next() } // 그사이에 "항상 켜 두기"를 골랐다
    woke.remove(p.id); look()
    let now = items.first { $0.id == p.id }?.ears ?? []
    log("\(p.id) 해 봄 \(n + 1)번째 \(ok ? "됨" : "안 됨") \(String(format: "%.1f", took))초 \(plan.map { "\($0.port)\($0.way)" }) 지금 \(now.map(\.port))")
    let doors = Learn.keep(plan, after: now, known: p.doors)
    if ok, !doors.isEmpty {
      learned[p.id] = Learn(stamp: Find.stamp(p, home: NSHomeDirectory()), doors: doors)
      set.set(try? JSONEncoder().encode(learned), forKey: "learned")
      if keep(p) { return free(p) } // 해 보는 사이에 "항상 켜 두기"를 골랐다
      if g.q.sync(execute: { g.live }) > 1 { done.append(p.id); return next() } // 마침 사이트가 쓰기 시작했다. 다 쓰면 꺼진다
      gates[p.id] = nil; g.q.sync { g.stop() }; rest([p], still: true); done.append(p.id); return next()
    }
    guard n == 0 else { return lose(p) }
    gates[p.id] = nil; g.q.sync { g.stop() }; let _: [String]? = ask { $0.wake([p.id], back: $1) }
    q.asyncAfter(deadline: .now() + 3) {
      guard t == self.round else { return }
      // 처음 볼 때 옮겨 가 있던 것은 새로 켜지면 원래 자리를 연다. 그러면 그 자리로 다시 해 보고, 그대로면 방법을 바꿔 본다
      self.look(); let e = self.items.first { $0.id == p.id }?.ears ?? [], new = !e.isEmpty && Set(e) != Set(ears)
      self.attempt(p, new ? e : ears, 1, t, six: !new)
    }
  }
  /// 다시 안 켜지는 것은 켜 둔다. 꺼 두면 은행이 안 된다
  private func lose(_ p: Prog) { failed.insert(p.id); free(p) }
  private func free(_ p: Prog) {
    if let g = gates.removeValue(forKey: p.id) { g.q.sync { g.stop() } }
    let r: [String]? = ask { $0.wake([p.id], back: $1) }; log("\(p.id) 켜 둔다 \(r ?? [])"); look(); next()
  }

  // MARK: 처음 보는 것 찾기
  /// 표에 없던 것 가운데 쓰는 사람이 고른 것, 찾았지만 아직 안 물어본 것
  private var more: [New] = [], fresh: [New] = [], judged: [String: (Bool, Double)] = [:], looking = false
  /// 은행 프로그램은 웹 사이트가 말을 걸 수 있게 자기 인증서를 맥 전체에 심어 둔다. 그 인증서로 답하는 것만 고른다
  func scan() {
    guard Self.ready, going, !old, !shut, !looking, trying == nil, let d: Data = ask({ $0.others($1) }), let l = try? JSONDecoder().decode([New].self, from: d) else { return }
    let had = judged, now = Awake.now, key = { (n: New) in n.id + Find.stamp(n.prog, home: NSHomeDirectory()) }
    looking = true
    DispatchQueue.global(qos: .utility).async {
      let planted = l.isEmpty ? [] : Knock.planted(); var j = had
      for n in l { let k = key(n); if let o = j[k], o.0 || now - o.1 < 600 { continue }; j[k] = (Knock.bank(n.ears, planted), now) }
      self.q.async {
        self.looking = false; self.judged = j; guard self.going else { return }
        let f = l.filter { n in j[key(n)]?.0 == true && Table.by(n.id) == nil }
        guard f != self.fresh else { return }
        self.fresh = f; self.log("처음 보는 것 \(f.map { "\($0.id) \($0.ears.map(\.port))" })"); self.tell()
        let asked = self.set.stringArray(forKey: "asked") ?? []
        if let n = f.first(where: { !asked.contains($0.id) }) { self.set.set(asked + f.map(\.id), forKey: "asked"); DispatchQueue.main.async { self.found(n.name) } }
      }
    }
  }
  /// 처음 보는 것을 어떻게 할지 골랐다. keep이면 켜 둔다
  func adopt(_ id: String, keep: Bool) {
    q.async {
      let ok: Bool? = self.ask { $0.adopt(id, back: $1) }
      self.log("받아들임 \(id) \(ok ?? false)")
      guard ok == true else { self.note = "추가하지 못했어요. 그 프로그램이 켜져 있는지 보고 다시 해 주세요."; return self.tell() }
      self.fresh.removeAll { $0.id == id }
      var d = self.set.dictionary(forKey: "keep") as? [String: Bool] ?? [:]; d[id] = keep; self.set.set(d, forKey: "keep")
      self.note = nil; self.settle()
    }
  }

  // MARK: 다시 끄기
  /// 켜진 것이 있을 때만 돈다. 평소에는 아무것도 하지 않고 기다린다
  private func beat() {
    let any = gates.values.contains { g in g.q.sync { g.state == .awake } }
    if !any { tick?.cancel(); tick = nil; return }
    guard tick == nil else { return }
    let t = DispatchSource.makeTimerSource(queue: q), s = min(20, idle / 3)
    t.schedule(deadline: .now() + s, repeating: s, leeway: .seconds(2))
    t.setEventHandler { [weak self] in self?.check() }
    t.resume(); tick = t
  }
  /// 은행 하나가 여러 프로그램을 같이 쓴다. 그래서 하나라도 쓰는 중이면 모두 그대로 둔다
  private var seen = -1e9
  private func check() {
    let up = gates.values.filter { g in g.prog.id != trying && g.q.sync { g.state == .awake } }
    let near = lately(up.map(\.prog))
    for g in up { let (l, n) = g.q.sync { (g.last, g.live) }, u = n > 0 || using(g.prog, near); seen = max(seen, u ? Awake.now : l); if u { log("쓰는 중 \(g.prog.id) \(n)") } }
    if !up.isEmpty, Awake.now - seen > idle {
      log("쓰지 않아서 끈다"); look()
      let new = up.map(\.prog).filter { learned[$0.id] != nil && untried($0) }, old = up.map(\.prog).filter { p in !new.contains { $0.id == p.id } } // 쓰는 동안 새 판이 된 것은 다시 해 본다
      if !old.isEmpty { rest(old) }; if !new.isEmpty { test(new) }; tell()
    }
    beat()
  }

  // MARK: 누른 것
  /// 모두 끄기. 이제부터 평소에 꺼 두고 사이트를 열면 켠다. 처음이면 맥 암호를 묻는다. 지금 이어져 있는 것도 끈다
  func begin() {
    if going { now(); return }
    guard prepare() else { return }
    going = true; set.synchronize(); shown.going = true; shown.busy = true; say(nil)
    q.async { self.good = nil; self.failed = []; self.busy = true; self.settle(); self.sweep(); if self.trying == nil { self.busy = false; self.scan() }; self.tell() }
  }
  /// 고른 프로그램을 지운다. 창에서 이름을 보여 주고 확인을 받은 뒤에만 부른다
  func drop(_ ids: [String]) {
    guard !ids.isEmpty, prepare() else { return }
    shown.busy = true; shown.cutting = true; say(nil)
    q.async {
      self.busy = true; self.cutting = true; self.good = nil; self.look(); self.weigh()
      let had = self.disk, l = ids.filter { id in self.items.contains { $0.id == id } }
      for id in l { if let g = self.gates.removeValue(forKey: id) { g.q.sync { g.stop() } } }
      let d: Data = self.ask({ $0.drop(l, back: $1) }, limit: 180) ?? Data(), r = (try? JSONDecoder().decode([String: String].self, from: d)) ?? [:]
      self.log("지움 \(r)")
      let name = { (w: String) in l.filter { (r[$0] ?? "fail") == w }.compactMap { Table.by($0)?.name }.joined(separator: ", ") }, ok = l.filter { r[$0] == "ok" }
      for id in ok { self.was[id] = nil; self.last[id] = nil; var k = self.set.dictionary(forKey: "keep") ?? [:]; k[id] = nil; self.set.set(k, forKey: "keep") }
      if !ok.isEmpty { self.good = "\(ok.count)개를 삭제했어요. 저장 공간 \(ok.reduce(0) { $0 + Int((Double(had[$1] ?? 0) / 1_000_000).rounded()) })MB가 비워졌어요." }
      var no: [String] = []
      if !name("cert").isEmpty { no.append("\(name("cert")) 폴더에 공동인증서가 있어서 삭제하지 않았어요. 인증서를 옮긴 뒤 다시 해 주세요.") }
      if !name("fail").isEmpty { no.append("\(name("fail")) 삭제에 실패해서 그대로 두었어요. 시스템 설정의 앱 관리에서 이 앱을 허용한 뒤 다시 해 주세요.") }
      if !no.isEmpty { self.note = no.joined(separator: "\n") }
      self.settle(); self.weigh(); self.busy = false; self.cutting = false; self.tell()
    }
  }
  /// 처음이면 맥 암호를 받아 도우미를 깐다
  private func prepare() -> Bool {
    guard Bundle.main.bundlePath.hasPrefix("/Applications/") || set.bool(forKey: "anywhere") else { say("앱을 응용 프로그램 폴더로 옮긴 뒤 다시 열어 주세요."); return false }
    if !Self.ready || shown.old {
      let q = { (s: String) in "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
      var e: NSDictionary?
      NSAppleScript(source: "do shell script \"/bin/sh -c \" & quoted form of \(q(Setup.script)) & \" install \" & quoted form of \(q(Bundle.main.bundlePath)) with prompt \"보안 프로그램을 관리하려면 맥 암호가 필요해요.\" with administrator privileges")?.executeAndReturnError(&e)
      if e == nil { shown.old = false; self.q.async { self.link?.invalidate(); self.link = nil; self.old = false } }
      if let e { log("깔기 \(e)"); say((e[NSAppleScript.errorNumber] as? Int) == -128 ? nil : "준비하지 못했어요. 앱을 껐다 켠 뒤 다시 해 주세요."); return false }
    }
    return true
  }
  /// 옛 도우미를 새로 깐다. 맥 암호를 묻는다
  func upgrade() { guard prepare() else { return }; say(nil); q.async { self.settle(); self.scan() } }
  /// 모두 켜기. 이제부터 건드리지 않는다
  func finish(_ done: @escaping () -> Void = {}) {
    going = false; shown.going = false; shown.busy = true; changed()
    q.async {
      self.halt(); self.busy = true; self.good = nil; self.look(); let off = self.items.filter { !$0.on && !$0.left }.map(\.id)
      for g in self.gates.values { g.q.sync { g.stop() } }
      self.gates = [:]; self.beat(); self.fresh = []
      let ok: Bool? = Self.ready && !self.shut ? self.ask { $0.leave($1) } : true
      self.log("모두 켬 \(ok ?? false)")
      if ok != true { self.note = "켜지 못한 것이 있어요. 맥을 재시동하면 켜져요." }
      Thread.sleep(forTimeInterval: 0.6)
      self.look(); self.busy = false; self.say(true, off.filter { id in self.items.contains { $0.id == id && $0.on } }, all: true); self.tell(); DispatchQueue.main.async(execute: done)
      for s in [5.0, 60] { self.q.asyncAfter(deadline: .now() + s) { if !self.going { self.look(); self.tell() } } } // 막 켜졌을 때는 메모리를 덜 쓰고 있어서 다시 잰다
    }
  }
  func now() { q.async { self.sweep() } }
  private func sweep() { let l = gates.values.filter { g in g.prog.id != trying && g.q.sync { g.state == .awake } }.map { $0.prog }; if !l.isEmpty { look(); rest(l); beat(); tell() } }
  func auto(_ on: Bool) { auto = on; q.async { for g in self.gates.values { g.q.sync { if !on, g.state == .rest { g.stop() } else if on, g.state == .off { g.rest() } } }; self.tell() } }
  func tidy(_ id: String) { q.async { let ok: Bool? = self.ask { $0.tidy(id, back: $1) }; self.note = ok == true ? nil : "지우지 못했어요."; self.look(); self.tell() } }

  /// 새로 깔리거나 지워지면 다시 맞춘다. 까는 중일 수 있어 조금 기다린다
  private func watch() {
    guard eyes.isEmpty else { return }
    for d in ["/Library/LaunchAgents", "/Library/LaunchDaemons", NSHomeDirectory() + "/Library/LaunchAgents"] {
      let f = Darwin.open(d, O_EVTONLY)
      guard f >= 0 else { continue }
      let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: f, eventMask: .write, queue: q)
      s.setEventHandler { [weak self] in
        self?.again?.cancel()
        let w = DispatchWorkItem { self?.log("자동 실행이 바뀜"); self?.settle(); self?.scan() }
        self?.again = w; self?.q.asyncAfter(deadline: .now() + 60, execute: w)
      }
      s.setCancelHandler { close(f) }
      s.resume(); eyes.append(s)
    }
  }

  // MARK: 보여 줄 것
  private func sight() -> Sight {
    var s = Sight()
    let mb = { (n: Int) in Int((Double(n) / 1_048_576).rounded()) }, w = was, t = last
    for i in items { if let p = Table.by(i.id) { let r = Row(id: p.id, name: p.name, what: p.what, on: i.on, keep: keep(p), sure: p.sure, since: i.since, bad: failed.contains(p.id), mem: mb(i.on ? Int(i.mem) : w[i.id] ?? 0), disk: Int((Double(disk[i.id] ?? 0) / 1_000_000).rounded()), began: i.on ? start[i.id] : nil, last: t[i.id]); if i.left { s.left.append(r) } else { s.rows.append(r) } } }
    s.going = going; s.busy = busy || trying != nil; s.more = more; s.fresh = fresh; s.old = old; s.shut = shut; s.steps = count; s.step = trying == nil ? 0 : count - line.count; s.cutting = cutting; s.auto = auto; s.note = note; s.good = good; s.others = others; s.runs = Array(runs.all.prefix(100)); s.tell = tells
    s.using = mb(items.reduce(0) { $0 + ($1.on ? Int($1.mem) : 0) })
    // 우리 앱과 도우미가 쓰는 만큼은 뺀다
    s.less = going ? max(0, mb(items.reduce(0) { n, i in n + (i.on || i.left ? 0 : w[i.id] ?? 0) } - Int(mine + Proc.mem(getpid())))) : 0
    // 아직 안 껐으면 끌 것만 더하고 우리 몫을 뺀다. 도우미는 깔기 전이라 잰 값 6MB로 본다
    s.could = going ? 0 : max(0, mb(items.reduce(0) { n, i in n + (i.on && !(Table.by(i.id).map(keep) ?? true) ? Int(i.mem) : 0) } - Int(mine > 0 ? mine : 6 << 20) - Int(Proc.mem(getpid()))))
    return s
  }
}
