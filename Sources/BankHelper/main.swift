import BankCore
import Foundation
import Security
import SystemConfiguration

/// 관리자 권한으로 도는 작은 도우미. 하는 일은 표에 있는 프로그램을 끄고 켜고 지우는 것과, 쓰는 사람이 고른 은행 프로그램을 끄고 켜는 것뿐이다.
/// 우리 앱이 없어지거나 안 켜지면 꺼 둔 것을 모두 원래대로 켠다. 은행이 안 되는 채로 남으면 안 된다.
struct Note: Codable { var uid: uid_t = 0, app = "", asleep: [String] = []
  /// 표에 없던 것 가운데 쓰는 사람이 고른 것
  var more: [New]? }

final class Helper: NSObject, NSXPCListenerDelegate, Work {
  let q = DispatchQueue(label: "bank.helper"), file = Name.dir + "/state.json"
  var note = Note(), friends = 0, timer: DispatchSourceTimer?, links: [NSXPCConnection] = []

  override init() {
    super.init()
    if let d = FileManager.default.contents(atPath: file), let n = try? JSONDecoder().decode(Note.self, from: d) { note = n }
    if let m = note.more { let (a, b) = New.settle(m, note.asleep); if a != m || b != note.asleep { note.more = a; note.asleep = b; save() } }
    Table.more = (note.more ?? []).map(\.prog)
    let b = Name.dir + "/bin"; if FileManager.default.fileExists(atPath: b) { Drop.unlock(b); try? FileManager.default.removeItem(atPath: b) } // 지우다 꺼졌으면 마저 지운다
    watch(after: note.asleep.isEmpty ? 600 : 120)
  }
  func save() {
    try? FileManager.default.createDirectory(atPath: Name.dir, withIntermediateDirectories: true)
    if let d = try? JSONEncoder().encode(note) { try? d.write(to: URL(fileURLWithPath: file), options: .atomic) }
  }
  var home: String { getpwuid(note.uid).map { String(cString: $0.pointee.pw_dir) } ?? "/var/empty" }
  func read(_ tool: String, _ a: [String]) -> String {
    let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = a; p.standardOutput = o; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return "" }
    let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
    return String(decoding: d, as: UTF8.self)
  }
  @discardableResult func run(_ tool: String, _ a: [String]) -> Int32 {
    let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = a; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
    do { try p.run() } catch { return -1 }
    p.waitUntilExit()
    return p.terminationStatus
  }
  func ctl(_ a: String...) -> Int32 { run("/bin/launchctl", a) }
  func place(_ j: Job) -> String { j.sys ? "system" : "gui/\(note.uid)" }
  func loaded(_ j: Job) -> Bool { ctl("print", "\(place(j))/\(j.label)") == 0 }

  /// 껐나. 되살아나지 않게 자동 실행도 함께 끈다
  func down(_ p: Prog) -> Bool {
    let l = Find.jobs(p, home: home)
    guard !l.isEmpty else { return false }
    if !note.asleep.contains(p.id) { note.asleep.append(p.id); save() } // 중간에 멈춰도 되돌릴 수 있게 먼저 적는다
    for j in l { _ = ctl("disable", "\(place(j))/\(j.label)"); if loaded(j) { _ = ctl("bootout", "\(place(j))/\(j.label)") } }
    // 끄라고 한 뒤에도 정리하느라 몇 초 걸리는 것이 있다(안랩, AnySign)
    // 자동 실행과 따로 떠 있는 딸린 앱은 직접 끝낸다(안랩의 astxStatus)
    for n in 0..<60 {
      let r = running(p)
      if r.isEmpty, l.allSatisfy({ !loaded($0) }) { return true }
      if n == 8 || n == 40 { for x in r { kill(x, n == 8 ? SIGTERM : SIGKILL) } }
      usleep(100_000)
    }
    return false
  }
  /// 지우는 앱은 빼고 센다. 쓰는 사람이 지우는 중일 수 있다
  func running(_ p: Prog) -> [pid_t] { Proc.of(p).filter { !$0.path.lowercased().contains("uninst") }.map { $0.pid } }
  /// 켰나. keep이면 다음에 다시 끌 것이라 목록에 남긴다
  func up(_ p: Prog, keep: Bool) -> Bool {
    let l = Find.jobs(p, home: home)
    for j in l {
      _ = ctl("enable", "\(place(j))/\(j.label)")
      if !loaded(j) { _ = ctl("bootstrap", place(j), Find.real(j, home: home)) }
      _ = ctl("kickstart", "\(place(j))/\(j.label)")
    }
    if !keep { note.asleep.removeAll { $0 == p.id }; save() }
    return !l.isEmpty && l.allSatisfy(loaded)
  }
  func all() { for id in note.asleep { if let p = Table.by(id) { _ = up(p, keep: false) } }; note.asleep = []; save(); alias(false) }
  /// 우리 앱이 원래 자리를 지키는 동안 켜져서 옆 자리에 열린 것을 껐다 켜서 되돌린다. 앱이 없을 때만 한다. 앱이 있으면 앱이 이어 준다
  func straight() {
    for i in Find.look(home: home) where i.on && !i.left {
      guard let p = Table.by(i.id), Learn.strayed(p.doors, i.ears ?? []), down(p) else { continue }
      _ = up(p, keep: false)
    }
  }
  /// 진짜가 연 자리로 이어 줄 주소. 이 맥 안에서만 쓴다
  func alias(_ on: Bool) { run("/sbin/ifconfig", on ? ["lo0", "alias", "127.0.0.2", "netmask", "255.0.0.0"] : ["lo0", "-alias", "127.0.0.2"]) }

  // MARK: 앱이 없을 때
  var someone: Bool { var u: uid_t = 0; return SCDynamicStoreCopyConsoleUser(nil, &u, nil) != nil && u >= 500 }
  /// 앱과 끊기면 기다렸다가, 그래도 안 오면 모두 켠다. 로그인 화면에 머무는 동안은 기다린다
  func watch(after s: Double) {
    timer?.cancel()
    let t = DispatchSource.makeTimerSource(queue: q)
    t.schedule(deadline: .now() + s, leeway: .seconds(2))
    t.setEventHandler { [weak self] in
      guard let self, self.friends == 0 else { return }
      guard self.someone else { return self.watch(after: 60) }
      if !self.note.asleep.isEmpty { self.all() }
      self.straight()
      if !self.note.app.isEmpty, !FileManager.default.fileExists(atPath: self.note.app) { self.bye() } else { self.watch(after: 600) }
    }
    t.resume(); timer = t
  }
  /// 앱을 지웠으면 우리도 남지 않는다
  func bye() {
    all()
    for f in [Name.plist, Name.tool, Name.dir] { try? FileManager.default.removeItem(atPath: f) }
    _ = ctl("bootout", "system/\(Name.helper)")
    exit(0)
  }

  /// 시스템 설정에서 우리 백그라운드 실행을 끄면 여기로 온다. 꺼 둔 채로 끝나면 은행이 안 되므로 모두 켜고 끝낸다.
  /// 앱이 번호를 잡고 있으면 켜도 못 여니 앱에 먼저 알린다. 맥이 꺼지는 중이면 그대로 끝낸다
  func end() {
    var v: Int32 = 0, n = MemoryLayout<Int32>.size
    guard sysctlbyname("kern.willshutdown", &v, &n, nil, 0) == 0, v == 0, !note.asleep.isEmpty else { exit(0) }
    let s = DispatchSemaphore(value: 0), l = links
    for c in l { (c.remoteObjectProxyWithErrorHandler { _ in s.signal() } as? Back)?.closing { s.signal() } }
    let by = DispatchTime.now() + 1.5; for _ in l { _ = s.wait(timeout: by) }
    all(); exit(0)
  }

  // MARK: 앱과 말하기
  func listener(_ l: NSXPCListener, shouldAcceptNewConnection c: NSXPCConnection) -> Bool {
    let u = c.effectiveUserIdentifier
    guard u >= 500 else { return false }
    c.exportedInterface = NSXPCInterface(with: Work.self)
    c.exportedObject = self
    c.remoteObjectInterface = NSXPCInterface(with: Back.self)
    q.sync { friends += 1; links.append(c); timer?.cancel(); if note.uid != u { if !note.asleep.isEmpty { all() }; note.uid = u; save() } }
    let who = ObjectIdentifier(c)
    c.invalidationHandler = { [weak self] in self?.q.async { guard let s = self else { return }; s.links.removeAll { ObjectIdentifier($0) == who }; s.friends -= 1; if s.friends == 0 { s.watch(after: 30) } } }
    c.resume()
    return true
  }
  func hello(_ app: String, back: @escaping (Int) -> Void) { q.async { if app.hasSuffix(".app"), app != self.note.app { self.note.app = app; self.save() }; self.alias(true); back(Name.step) } }
  func look(_ back: @escaping (Data) -> Void) { q.async { let l = Find.look(home: self.home).map { i in var i = i; i.new = self.note.more?.first { $0.id == i.id }; return i }; back((try? JSONEncoder().encode(l + [Item(id: Item.own, on: true, mem: Proc.mem(getpid()), since: nil, left: false)])) ?? Data()) } }
  func sleep(_ ids: [String], back: @escaping ([String]) -> Void) { q.async { self.alias(true); back(ids.filter { Table.by($0).map(self.down) ?? false }) } }
  func wake(_ ids: [String], back: @escaping ([String]) -> Void) { q.async { self.alias(true); back(ids.filter { Table.by($0).map { self.up($0, keep: true) } ?? false }) } }
  func rouse(_ ids: [String], back: @escaping ([String]) -> Void) {
    q.async { self.alias(true); back(ids.filter { id in
      guard let p = Table.by(id) else { return false }
      if !self.running(p).isEmpty || Find.jobs(p, home: self.home).contains(where: self.loaded) { _ = self.down(p) }
      return self.up(p, keep: true)
    }) }
  }
  func used(_ ports: [Int], back: @escaping ([Int]) -> Void) { q.async { back(Array(Proc.recent(Set(ports)))) } }
  func leave(_ back: @escaping (Bool) -> Void) { q.async { self.all(); back(true) } }
  func others(_ back: @escaping (Data) -> Void) { q.async { let had = Set(Table.more.map(\.id)); back((try? JSONEncoder().encode(New.look(home: self.home).filter { !had.contains($0.id) })) ?? Data()) } }
  /// 앱이 준 것은 이름표뿐이다. 자리, 회사 서명, 회사 보안인지, 은행 프로그램처럼 심어 둔 인증서로 답하는지까지 여기서 다시 본다
  func adopt(_ id: String, back: @escaping (Bool) -> Void) {
    q.async {
      if Table.by(id) != nil { return back(true) }
      guard var n = New.look(home: self.home).first(where: { $0.id == id }), Knock.bank(n.ears, Knock.planted()) else { return back(false) }
      n.ears = []; self.note.more = (self.note.more ?? []).filter { $0.home != n.home } + [n]; self.save(); Table.more = self.note.more!.map(\.prog); back(true)
    }
  }
  /// 프로그램은 없는데 남은 자동 실행 설정을 치운다. 지우지 않고 따로 모아 둔다
  func tidy(_ id: String, back: @escaping (Bool) -> Void) {
    q.async {
      guard let p = Table.by(id) else { return back(false) }
      let l = Find.left(p, home: self.home), d = Name.dir + "/moved"
      try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true)
      for j in p.jobs where l.contains(Find.real(j, home: self.home)) { _ = self.ctl("bootout", "\(self.place(j))/\(j.label)") }
      back(!l.isEmpty && l.allSatisfy { f in let t = d + "/" + (f as NSString).lastPathComponent; try? FileManager.default.removeItem(atPath: t); return (try? FileManager.default.moveItem(atPath: f, toPath: t)) != nil })
    }
  }
  func drop(_ ids: [String], back: @escaping (Data) -> Void) {
    q.async {
      var r: [String: String] = [:]
      for id in ids where Drop.table[id] != nil { if let p = Table.by(id) { r[id] = self.drop(p) } } // 무엇을 지울지 아는 것만
      back((try? JSONEncoder().encode(r)) ?? Data())
    }
  }
  /// 멈추고, 지우고, 같이 넣은 회사 인증서와 설치 기록을 치운다
  func drop(_ p: Prog) -> String {
    if Drop.mine(p, home: home) { return "cert" }
    let was = note.asleep.contains(p.id)
    if !Find.jobs(p, home: home).isEmpty { guard down(p) else { if !was { _ = up(p, keep: false) }; return "fail" } }
    else { for j in p.jobs { _ = ctl("bootout", "\(place(j))/\(j.label)") } }
    let rest = Proc.all().filter { r in p.home.contains { r.path.hasPrefix($0) } }.map { $0.pid } // 브라우저가 띄워 둔 것도 지울 때는 끝낸다
    let bad = Drop.erase(p, home: home, bin: Name.dir + "/bin")
    // 나중에 다시 설치하면 켜질 수 있게 "끔" 표시를 푼다
    if !bad.isEmpty { FileHandle.standardError.write(Data("못 지움 \(bad)\n".utf8)); if !was { _ = up(p, keep: false) }; return "fail" }
    for x in rest { kill(x, SIGTERM) }
    for j in p.jobs { _ = ctl("enable", "\(place(j))/\(j.label)") }
    note.asleep.removeAll { $0 == p.id }; save()
    let k = "/Library/Keychains/System.keychain"
    for c in Drop.table[p.id]?.certs ?? [] {
      let l = read("/usr/bin/security", ["find-certificate", "-a", "-c", c, "-Z", k]).components(separatedBy: "SHA-1 hash: ").dropFirst()
      for x in l where x.contains("\"labl\"<blob>=\"\(c)\"") { run("/usr/bin/security", ["delete-certificate", "-Z", String(x.prefix(40)), "-t", k]) }
    }
    let have = read("/usr/sbin/pkgutil", ["--pkgs"]).split(separator: "\n").map(String.init)
    for w in Drop.table[p.id]?.pkgs ?? [] { for h in have where w.hasSuffix("*") ? h.hasPrefix(w.dropLast()) : h == w { run("/usr/sbin/pkgutil", ["--forget", h]) } }
    return "ok"
  }
  /// 앱이 새 판이 되면 도우미도 바꾼다. 우리 서명이 아니면 바꾸지 않는다. 바로가기는 옮긴 뒤에 가리키는 파일을 바꿀 수 있어서 받지 않는다
  func renew(_ from: String, back: @escaping (Bool) -> Void) {
    q.async {
      let t = Name.tool + ".new"
      guard Fresh.copy(from, to: t), Drop.plain(t), Helper.ours(t), chown(t, 0, 0) == 0, chmod(t, 0o755) == 0, rename(t, Name.tool) == 0 else { try? FileManager.default.removeItem(atPath: t); return back(false) }
      back(true)
      self.q.asyncAfter(deadline: .now() + 0.5) { exit(0) } // launchd가 새 것으로 다시 켠다
    }
  }
  static func ours(_ f: String) -> Bool {
    var c: SecStaticCode?, r: SecRequirement?
    guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: f) as CFURL, [], &c) == errSecSuccess, let c, SecRequirementCreateWithString(Name.rule(Name.helper) as CFString, [], &r) == errSecSuccess, let r else { return false }
    return SecStaticCodeCheckValidity(c, SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures), r) == errSecSuccess
  }
}

guard getuid() == 0 else { print("관리자 도우미는 앱이 켭니다"); exit(1) }
let me = Helper(), l = NSXPCListener(machServiceName: Name.helper)
l.setConnectionCodeSigningRequirement(Name.rule(Name.app))
l.delegate = me
signal(SIGTERM, SIG_IGN)
let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: me.q)
term.setEventHandler { me.end() }
term.resume()
l.resume()
dispatchMain()
