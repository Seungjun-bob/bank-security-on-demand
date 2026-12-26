@testable import BankCore
import XCTest

/// 진짜 프로그램 흉내. 켜지는 데 시간이 걸리고, 받은 말을 그대로 돌려준다
final class Fake {
  var s: Int32 = -1, src: DispatchSourceRead?
  /// any: *로 연다. reuse: 남은 연결이 있어도 연다
  func open(_ port: Int, any: Bool, reuse: Bool) -> Bool {
    s = socket(AF_INET, SOCK_STREAM, 0); if reuse { Net.set(s, SO_REUSEADDR) }
    var a = Net.addr4(any ? "0.0.0.0" : "127.0.0.1", port)
    guard withUnsafePointer(to: &a, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, 16) } }) == 0, listen(s, 32) == 0 else { close(s); return false }
    let k = s, e = DispatchSource.makeReadSource(fileDescriptor: k, queue: .global())
    e.setEventHandler { let c = accept(k, nil, nil); if c >= 0 { DispatchQueue.global().async { var b = [UInt8](repeating: 0, count: 65536); while true { let n = read(c, &b, b.count); if n <= 0 { break }; var at = 0; while at < n { let w = write(c, Array(b[at..<n]), n - at); if w <= 0 { break }; at += w } }; close(c) } } }
    e.setCancelHandler { close(k) }
    e.resume(); src = e; return true
  }
  func shut() { src?.cancel(); src = nil }
}
func say(_ host: String, _ port: Int, _ text: Data, wait: Int32 = 4) -> Data? {
  let six = host == "::1", s = socket(six ? AF_INET6 : AF_INET, SOCK_STREAM, 0); defer { close(s) }
  Net.set(s, SO_NOSIGPIPE); var tv = timeval(tv_sec: Int(wait), tv_usec: 0); setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
  let r: Int32
  if six { var a = sockaddr_in6(); a.sin6_len = 28; a.sin6_family = sa_family_t(AF_INET6); a.sin6_port = in_port_t(port).bigEndian; a.sin6_addr = in6addr_loopback; r = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, 28) } } }
  else { var a = Net.addr4(host, port); r = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, 16) } } }
  guard r == 0 else { return nil }
  DispatchQueue.global().async { [text] in text.withUnsafeBytes { b in var at = 0; while at < b.count { let n = write(s, b.baseAddress! + at, b.count - at); if n <= 0 { return }; at += n } } }
  var got = Data(), b = [UInt8](repeating: 0, count: 65536)
  while got.count < text.count { let n = read(s, &b, b.count); if n <= 0 { return nil }; got.append(contentsOf: b[0..<n]) }
  return got
}

final class GateTests: XCTestCase {
  func make(_ d: Door, _ up: @escaping () -> Bool) -> Gate {
    let p = Prog(id: "t", name: "t", what: "", team: "", home: [], jobs: [], doors: [d], sure: true)
    return Gate(p, q: DispatchQueue(label: "t"), wake: { _, back in DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { back(up()) } }, changed: { _, _ in })
  }
  func start(_ g: Gate) { g.q.sync { g.rest() }; usleep(50000) }
  func end(_ g: Gate, _ f: Fake) { g.q.sync { g.stop() }; f.shut(); usleep(30000) }
  let hi = Data("안녕".utf8)

  func testHand() { let f = Fake(), g = make(Door(47101, .hand)) { f.open(47101, any: false, reuse: true) }; start(g)
    XCTAssertEqual(say("127.0.0.1", 47101, hi), hi, "처음 온 연결이 끊기지 않고 이어진다"); XCTAssertEqual(say("127.0.0.1", 47101, hi), hi); end(g, f) }
  func testSix() { let f = Fake(), g = make(Door(47102, .six)) { f.open(47102, any: false, reuse: true) }; start(g)
    XCTAssertEqual(say("::1", 47102, hi), hi); XCTAssertEqual(say("::1", 47102, hi), hi, "켜진 뒤에도 ::1로 이어진다"); XCTAssertEqual(say("127.0.0.1", 47102, hi), hi); end(g, f) }
  func testSixFrom4() { let f = Fake(), g = make(Door(47103, .six)) { f.open(47103, any: false, reuse: true) }; start(g); XCTAssertEqual(say("127.0.0.1", 47103, hi), hi); XCTAssertEqual(say("::1", 47103, hi), hi); end(g, f) }
  func testSixMoved() { // ::1로 받는 프로그램이 옆 자리에 열리면 127.0.0.1로 다시 불러도 이어진다
    let f = Fake(), g = make(Door(47132, .six, moves: [47133])) { f.open(47133, any: false, reuse: true) }; start(g)
    XCTAssertEqual(say("::1", 47132, hi), hi); usleep(100_000); XCTAssertEqual(say("127.0.0.1", 47132, hi), hi); XCTAssertEqual(say("::1", 47132, hi), hi); end(g, f) }
  func testMoved() { let f = Fake(), g = make(Door(47104, .front, moves: [47105, 47106])) { f.open(47106, any: true, reuse: true) }; start(g); XCTAssertEqual(say("127.0.0.1", 47104, hi), hi, "진짜가 다른 포트로 옮겨 열어도 찾는다"); end(g, f) }
  func testFull() throws { // 옮겨 갈 자리를 다른 프로그램이 다 쓰고 있으면 원래 자리를 비켜 준다
    var i = Net.addr4("127.0.0.2", 0); let t = socket(AF_INET, SOCK_STREAM, 0); let has = withUnsafePointer(to: &i) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(t, $0, 16) } } == 0; close(t)
    try XCTSkipUnless(has, "127.0.0.2가 있어야 한다(앱의 도우미가 만든다)")
    // 방금 돌린 시험이 남긴 연결 흔적은 30초 뒤에 사라진다. 앱은 흔적이 있는 동안 끄지 않으므로 여기서도 기다린다
    for _ in 0..<80 { let p = Fake(); if p.open(47121, any: true, reuse: false) { p.shut(); usleep(50000); break }; usleep(500_000) }
    let others = [47122, 47123].map { Net.listen($0, six: false)! } // 듣기만 하고 답은 안 한다
    let f = Fake(), g = make(Door(47121, .front, moves: [47122, 47123])) { DispatchQueue.global().asyncAfter(deadline: .now() + 0.4) { XCTAssertTrue(f.open(47121, any: true, reuse: false)) }; return true }; start(g)
    XCTAssertNil(say("127.0.0.1", 47121, hi), "처음은 끊긴다"); usleep(1_200_000); XCTAssertEqual(g.q.sync { g.state }, .awake)
    XCTAssertEqual(say("127.0.0.1", 47121, hi), hi, "다시 물어보면 다른 프로그램이 아니라 진짜가 답한다"); end(g, f); others.forEach { close($0) } }
  func testNoTrace() { // 진짜가 먼저 끊어도 그 자리에 흔적이 안 남아서, 끄자마자 다시 열 수 있다
    var src: DispatchSourceRead?
    let up = { () -> Bool in let s = Net.listen(47114, six: false)!; let e = DispatchSource.makeReadSource(fileDescriptor: s, queue: .global()); e.setEventHandler { let c = accept(s, nil, nil); if c >= 0 { _ = fcntl(c, F_SETFL, 0); var b = [UInt8](repeating: 0, count: 64); let n = read(c, &b, 64); _ = write(c, b, max(0, n)); close(c) } }; e.setCancelHandler { close(s) }; e.resume(); src = e; return true }
    let g = make(Door(47112, .front, moves: [47114]), up); start(g); for _ in 0..<5 { XCTAssertEqual(say("127.0.0.1", 47112, hi), hi) }
    usleep(300000); src?.cancel(); g.q.sync { g.stop() }; usleep(100000); XCTAssertTrue(Net.free(47114), "진짜처럼 다시 열 수 있다") }
  func testBare() { // 이어 줄 때 쓰는 보조 주소가 없으면 알려 준다. 다시 만들면 이어진다
    let f = Fake(), g = make(Door(47131, .front)) { f.open(47131, any: true, reuse: true) }; var n = 0
    g.back = "127.0.0.99"; g.bare = { n += 1; g.q.async { g.back = "127.0.0.1" } }; XCTAssertFalse(Net.here("127.0.0.99")); XCTAssertTrue(Net.here("127.0.0.1"))
    g.q.sync { g.on() }; usleep(200_000); XCTAssertEqual(n, 1); end(g, f) }
  func testRecent() { // 짧게 부르고 끊은 것도 안다. 듣기만 하는 것은 세지 않는다
    let f = Fake(); XCTAssertTrue(f.open(47134, any: false, reuse: true)); XCTAssertEqual(Proc.recent([47134]), [])
    XCTAssertEqual(say("127.0.0.1", 47134, hi), hi); usleep(50_000); XCTAssertEqual(Proc.recent([47134, 47135]), [47134]); f.shut() }
  func testDead() { // 켜졌다는데 아무 자리도 안 열면 알려 준다
    let g = make(Door(47117, .hand)) { true }; g.most = 10; let e = expectation(description: "안 열림"); g.dead = { e.fulfill() }; start(g); XCTAssertNil(say("127.0.0.1", 47117, hi)); wait(for: [e], timeout: 3); g.q.sync { g.stop() } }
  func testOld() { // 두 자리 가운데 하나만 여는 예전 판. 안 여는 자리는 붙잡지 않고 놓아 준다
    let f = Fake(), p = Prog(id: "t", name: "t", what: "", team: "", home: [], jobs: [], doors: [Door(47115, .front), Door(47116, .front)], sure: true)
    let g = Gate(p, q: DispatchQueue(label: "t"), wake: { _, back in back(f.open(47115, any: true, reuse: true)) }, changed: { _, _ in }); start(g)
    let t = Date(); XCTAssertNil(say("127.0.0.1", 47116, hi, wait: 9)); XCTAssertLessThan(Date().timeIntervalSince(t), 4, "오래 붙잡지 않는다"); XCTAssertEqual(say("127.0.0.1", 47115, hi), hi)
    let u = Date(); XCTAssertNil(say("127.0.0.1", 47116, hi, wait: 9)); XCTAssertLessThan(Date().timeIntervalSince(u), 0.2, "다음부터는 바로 거절한다")
    f.shut(); usleep(50000); start(g); usleep(300000); XCTAssertTrue(g.q.sync { g.held }, "꺼 두면 둘 다 다시 지킨다"); end(g, f) }
  func testStuckPort() { // 다른 프로그램이 자리를 쓰고 있어 끝내 못 지키면 알려 준다
    let l = Net.listen(47113, six: false)!; let g = make(Door(47113, .hand)) { false }; g.tries = 3; let e = expectation(description: "못 지킴"); g.stuck = { e.fulfill() }; start(g); wait(for: [e], timeout: 3); g.q.sync { g.stop() }; close(l) }
  func testMany() { let f = Fake(), g = make(Door(47108, .hand)) { f.open(47108, any: false, reuse: true) }; start(g)
    let n = 40; var ok = 0; let l = NSLock(), big = Data((0..<300_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
    let threads = (0..<n).map { _ in Thread { let r = say("127.0.0.1", 47108, big, wait: 10) == big; l.lock(); if r { ok += 1 }; l.unlock() } }; threads.forEach { $0.start() }
    for _ in 0..<100 { usleep(100000); if threads.allSatisfy(\.isFinished) { break } }
    XCTAssertGreaterThanOrEqual(ok, n - 1); usleep(200000); XCTAssertEqual(g.q.sync { g.live }, 0, "다 끝나면 남은 연결이 없다"); end(g, f) }
  func testFail() { var n = 0; let f = Fake(), g = make(Door(47109, .hand)) { n += 1; return false }; start(g)
    XCTAssertNil(say("127.0.0.1", 47109, hi)); usleep(500000); XCTAssertEqual(g.q.sync { g.state }, .rest, "못 켜면 다시 지킨다"); XCTAssertNil(say("127.0.0.1", 47109, hi)); XCTAssertEqual(n, 2); end(g, f) }
  func testAgain() { let f = Fake(), g = make(Door(47110, .hand)) { f.open(47110, any: false, reuse: true) }; start(g)
    for _ in 0..<3 { XCTAssertEqual(say("127.0.0.1", 47110, hi), hi); f.shut(); usleep(50000); start(g); usleep(300000); XCTAssertTrue(g.q.sync { g.held }, "끈 뒤 다시 지킨다") }; end(g, f) }
  func testStuck() { // 말만 받고 스스로는 안 끊는 프로그램
    let l = Net.listen(47111, six: false)!; close(l); var kept: [Int32] = []
    let g = make(Door(47111, .hand)) { let s = Net.listen(47111, six: false)!; let e = DispatchSource.makeReadSource(fileDescriptor: s, queue: .global()); e.setEventHandler { let c = accept(s, nil, nil); if c >= 0 { kept.append(c); let b = [UInt8]("ok".utf8); _ = write(c, b, 2) } }; e.setCancelHandler { close(s) }; e.resume(); self.hold = e; return true }
    start(g); XCTAssertNotNil(say("127.0.0.1", 47111, Data("ab".utf8))); usleep(300000); XCTAssertEqual(g.q.sync { g.live }, 1); usleep(3_500_000); XCTAssertEqual(g.q.sync { g.live }, 0, "브라우저가 끊으면 3초 뒤에는 놓는다")
    g.q.sync { g.stop() }; hold?.cancel(); kept.forEach { close($0) }
  }
  var hold: DispatchSourceRead?
  func testMemory() { // 암호 없이 메모리와 켜진 때를 읽는다
    XCTAssertEqual(Proc.read("PID    MEM  \n87020  13M  \n85825  9171K+\n1  2.5G-\n7  12M\n", [87020, 85825, 1]), [87020: 13 << 20, 85825: 9171 << 10, 1: 2560 << 20])
    XCTAssertGreaterThan(Proc.ask([1])[1] ?? 0, 1 << 20, "관리자 것도 읽는다")
    let b = Proc.began(getpid()) ?? 0; XCTAssertLessThanOrEqual(b, Date().timeIntervalSince1970); XCTAssertGreaterThan(b, Date().timeIntervalSince1970 - 600); XCTAssertNotNil(Proc.began(1)); XCTAssertNil(Proc.began(999_999))
  }
  func testTable() {
    XCTAssertEqual(Set(Table.all.map(\.id)).count, Table.all.count)
    let ports = Table.all.flatMap { $0.doors.flatMap { [$0.port] + $0.moves } }; XCTAssertEqual(Set(ports).count, ports.count, "포트가 겹치지 않는다")
    for p in Table.all { XCTAssertFalse(p.jobs.isEmpty); XCTAssertEqual(p.team.count, 10); if p.sure { XCTAssertFalse(p.doors.isEmpty, "\(p.id)는 저절로 켤 방법이 있어야 한다") } }
  }
  func testDrop() throws { // 지울 자리는 적힌 것뿐이고, 같이 쓰는 폴더와 공동인증서는 남는다
    XCTAssertEqual(Set(Drop.table.keys), Set(Table.all.map(\.id)))
    let l = Drop.table.values.flatMap(\.files); XCTAssertEqual(Set(l).count, l.count, "같은 자리를 두 번 적지 않는다")
    for a in l { XCTAssertGreaterThanOrEqual(a.split(separator: "/").count, 2, a); XCTAssertFalse(a.contains("NPKI")); XCTAssertFalse(a.hasSuffix("/")); for b in l where a != b { XCTAssertFalse(b.hasPrefix(a + "/"), "\(a) 안에 \(b)가 있다") } }
    for w in ["/Applications", "/Library", "/Library/Application Support", "/Library/Application Support/iniLINE", "/Library/Application Support/iniLINE/CrossEX", "/Applications/AhnLab"] { XCTAssertFalse(l.contains(w), w) }
    for c in Drop.table.values.flatMap(\.certs) { XCTAssertFalse(["localhost", "127.0.0.1"].contains(c)) }
    let d = String(cString: realpath(NSTemporaryDirectory(), nil)) + "/" + UUID().uuidString, f = FileManager.default; defer { try? f.removeItem(atPath: d) }
    try f.createDirectory(atPath: d + "/real/app", withIntermediateDirectories: true); try f.createSymbolicLink(atPath: d + "/fake", withDestinationPath: d + "/real")
    XCTAssertTrue(Drop.safe(d + "/real/app")); XCTAssertFalse(Drop.safe(d + "/fake/app"), "윗 폴더가 다른 데로 이어지면 안 지운다"); XCTAssertFalse(Drop.safe(d + "/real/../real/app")); XCTAssertFalse(Drop.safe("/Applications"))
    func prog(_ p: String) -> Prog { Prog(id: "x", name: "", what: "", team: "", home: [], jobs: [Job(sys: false, plist: p, label: "x")], doors: [], sure: false) }
    XCTAssertFalse(Drop.mine(prog(d + "/real/app"), home: "/")); f.createFile(atPath: d + "/real/app/signPri.key", contents: Data(count: 9000)); XCTAssertTrue(Drop.mine(prog(d + "/real/app"), home: "/"), "공동인증서가 있으면 알아챈다"); XCTAssertGreaterThan(Drop.size(prog(d + "/real/app"), home: "/"), 8999)
    XCTAssertEqual(Drop.erase(prog(d + "/fake/app"), home: "/", bin: d + "/bin"), [d + "/fake/app"]); XCTAssertTrue(f.fileExists(atPath: d + "/real/app")); XCTAssertEqual(Drop.erase(prog(d + "/fake"), home: "/", bin: d + "/bin"), []); XCTAssertTrue(f.fileExists(atPath: d + "/real/app"), "바로가기를 지워도 원래 것은 남는다")
    XCTAssertEqual(Drop.erase(prog(d + "/real/app"), home: "/", bin: d + "/bin"), []); XCTAssertFalse(f.fileExists(atPath: d + "/real/app")); XCTAssertEqual(Drop.erase(prog(d + "/none"), home: "/", bin: d + "/bin"), [], "없는 것은 넘어간다")
    try f.createDirectory(atPath: d + "/one/in", withIntermediateDirectories: true); try f.createDirectory(atPath: d + "/two", withIntermediateDirectories: true); f.createFile(atPath: d + "/one/in/x", contents: Data([1])); lchflags(d + "/two", UInt32(UF_IMMUTABLE))
    let both = Prog(id: "x", name: "", what: "", team: "", home: [], jobs: [Job(sys: false, plist: d + "/one", label: "x"), Job(sys: false, plist: d + "/two", label: "y")], doors: [], sure: false)
    XCTAssertEqual(Drop.erase(both, home: "/", bin: d + "/bin"), [d + "/two"]); XCTAssertTrue(f.fileExists(atPath: d + "/one/in/x"), "하나라도 막히면 모두 제자리로"); lchflags(d + "/two", 0)
    lchflags(d + "/one/in/x", UInt32(UF_IMMUTABLE)); XCTAssertEqual(Drop.erase(both, home: "/", bin: d + "/bin"), []); XCTAssertFalse(f.fileExists(atPath: d + "/one") || f.fileExists(atPath: d + "/two"), "안쪽이 잠겨 있어도 다 지운다"); XCTAssertEqual(try f.contentsOfDirectory(atPath: d + "/bin"), [], "남은 것이 없다")
  }
  func testProof() throws { // 서명 없는 실행 파일은 같은 폴더에 그 회사 앱이 있을 때만 우리가 다룬다
    for p in Table.all { for j in p.jobs { if let x = j.proof { XCTAssertTrue(p.home.contains { x.hasPrefix($0) }, x) } } }
    let f = FileManager.default, d = String(cString: realpath(NSTemporaryDirectory(), nil)) + "/" + UUID().uuidString + "/"; defer { try? f.removeItem(atPath: d) }
    try f.createDirectory(atPath: d, withIntermediateDirectories: true); f.createFile(atPath: d + "run", contents: Data("#!/bin/sh\n".utf8))
    try PropertyListSerialization.data(fromPropertyList: ["Label": "x", "ProgramArguments": [d + "run"]], format: .xml, options: 0).write(to: URL(fileURLWithPath: d + "x.plist"))
    let signed = Bundle(for: Self.self).bundlePath, team = Find.team("/Applications/BankKeeper.app") // 우리 앱이 없는 맥에서는 마지막 한 줄을 건너뛴다
    func n(_ t: String, _ proof: String?, _ home: [String]) -> Int { Find.jobs(Prog(id: "x", name: "", what: "", team: t, home: home, jobs: [Job(sys: false, plist: d + "x.plist", label: "x", proof: proof)], doors: [], sure: false), home: "/").count }
    XCTAssertEqual(n("T", nil, [d]), 0, "서명도 증거도 없으면 안 다룬다"); XCTAssertEqual(n("T", signed, [d]), 0, "폴더 밖의 앱은 증거가 안 된다"); XCTAssertEqual(n("T", d + "none.app", [d]), 0)
    if let team { XCTAssertEqual(n("다른 회사", "/Applications/BankKeeper.app", [d, "/Applications/BankKeeper.app"]), 0); XCTAssertEqual(n(team, "/Applications/BankKeeper.app", [d, "/Applications/BankKeeper.app"]), 1) }
  }
  func testLent() throws { // 브라우저가 확장 프로그램으로 띄운 것은 우리 것으로 세지 않는다(끝내면 로그인하다 끊긴다)
    let f = FileManager.default, d = String(cString: realpath(NSTemporaryDirectory(), nil)) + "/" + UUID().uuidString, app = d + "/Browser.app/Contents/MacOS/Browser", home = d + "/home/"; defer { try? f.removeItem(atPath: d) }
    try f.createDirectory(atPath: d + "/Browser.app/Contents/MacOS", withIntermediateDirectories: true); try f.createDirectory(atPath: home + "In.app/Contents/MacOS", withIntermediateDirectories: true)
    let own = home + "In.app/Contents/MacOS/In"
    
    // 시스템 프로그램은 복사하면 맥이 실행을 막아서, 하나를 띄워 놓고 기다리기만 하는 것을 직접 만든다
    let src = d + "/a.c", cc = Process(); try #"#include <unistd.h>\n int main(int n, char **a) { if (n > 1 && !fork()) { execl(a[1], a[1], (char *)0); _exit(1); } sleep(20); return 0; }"#.replacingOccurrences(of: "\\n", with: "\n").write(toFile: src, atomically: true, encoding: .utf8)
    cc.executableURL = URL(fileURLWithPath: "/usr/bin/cc"); cc.arguments = [src, "-o", app]; try cc.run(); cc.waitUntilExit(); XCTAssertEqual(cc.terminationStatus, 0); let plain = d + "/plain"; for x in [own, home + "work", plain] { try f.copyItem(atPath: app, toPath: x) }
    let p = Prog(id: "x", name: "", what: "", team: "", home: [home], jobs: [], doors: [], sure: false)
    func n(_ parent: String) throws -> (all: Int, ours: Int) {
      let t = Process(); t.executableURL = URL(fileURLWithPath: parent); t.arguments = [home + "work"]; try t.run(); defer { t.terminate(); for x in Proc.all() where x.path == home + "work" { kill(x.pid, SIGKILL) } }
      var l: [(pid: pid_t, path: String)] = []; for _ in 0..<50 { l = Proc.all().filter { $0.path == home + "work" }; if !l.isEmpty { break }; usleep(100_000) }
      return (l.count, Proc.of(p).filter { $0.path == home + "work" }.count)
    }
    let a = try n(app); XCTAssertEqual(a.all, 1); XCTAssertEqual(a.ours, 0, "브라우저가 띄운 것")
    let b = try n(own); XCTAssertEqual(b.all, 1); XCTAssertEqual(b.ours, 1, "그 프로그램이 스스로 띄운 딸린 것")
    let c = try n(plain); XCTAssertEqual(c.all, 1); XCTAssertEqual(c.ours, 1, "앱이 아닌 것이 띄운 것")
  }
  func testRuns() { // 켜고 끈 기록: 같은 상태는 다시 안 적고, 막 켤 때 지난번 시각을 쓰지 않고, 다시 시동하면 그때 꺼진 것으로 본다
    var r = Runs()
    XCTAssertTrue(r.see("a", true, start: 100, now: 500)); XCTAssertFalse(r.see("a", true, start: 100, now: 510))
    XCTAssertTrue(r.see("a", false, start: nil, now: 600)); XCTAssertFalse(r.see("a", false, start: 100, now: 610)); XCTAssertFalse(r.see("b", false, start: nil, now: 610))
    XCTAssertEqual(r.all, [Run("a", on: 100, off: 600)])
    XCTAssertTrue(r.see("a", true, start: 100, now: 700)); XCTAssertEqual(r.all.first, Run("a", on: 700), "지난번 켜진 때를 쓰면 안 된다")
    XCTAssertTrue(r.see("b", true, start: 650, now: 710)); XCTAssertEqual(r.all.map(\.id), ["a", "b", "a"], "새것이 앞")
    r.boot(800); XCTAssertEqual(r.all.map(\.off), [800, 800, 600])
    for i in 0..<300 { _ = r.see("c", i % 2 == 0, start: nil, now: 1000 + Double(i)) }
    XCTAssertEqual(r.all.count, 153); for i in 300..<500 { _ = r.see("c", i % 2 == 0, start: nil, now: 1000 + Double(i)) }; XCTAssertEqual(r.all.count, 200)
  }
  func testPlain() throws { // 도우미를 바꿀 때 바로가기는 받지 않는다
    let d = NSTemporaryDirectory() + UUID().uuidString, f = FileManager.default
    try f.createDirectory(atPath: d, withIntermediateDirectories: true); defer { try? f.removeItem(atPath: d) }
    f.createFile(atPath: d + "/real", contents: Data("a".utf8)); try f.createSymbolicLink(atPath: d + "/link", withDestinationPath: d + "/real")
    try f.copyItem(atPath: d + "/link", toPath: d + "/copy"); try f.copyItem(atPath: d + "/real", toPath: d + "/good")
    XCTAssertFalse(Drop.plain(d + "/copy")); XCTAssertTrue(Drop.plain(d + "/good")); XCTAssertFalse(Drop.plain(d)); XCTAssertFalse(Drop.plain(d + "/none"))
  }
  func testNotOurs() throws { // 이름표가 같아도 파일 자리나 서명이 다르면 다루지 않는다
    let d = NSTemporaryDirectory() + UUID().uuidString; try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(atPath: d) }
    func put(_ exe: String) throws { try PropertyListSerialization.data(fromPropertyList: ["Label": "x.y", "ProgramArguments": [exe]], format: .xml, options: 0).write(to: URL(fileURLWithPath: d + "/x.plist")) }
    let p = Prog(id: "x", name: "", what: "", team: "AAAAAAAAAA", home: ["/bin/"], jobs: [Job(sys: false, plist: d + "/x.plist", label: "x.y")], doors: [], sure: false)
    try put("/bin/ls"); XCTAssertTrue(Find.jobs(p, home: "/").isEmpty, "서명이 다르다"); try put("/usr/bin/true"); XCTAssertTrue(Find.jobs(p, home: "/").isEmpty, "자리가 다르다")
    try put("/bin/no-such"); XCTAssertEqual(Find.left(p, home: "/").count, 1, "프로그램이 없으면 남은 설정으로 본다")
  }
}
