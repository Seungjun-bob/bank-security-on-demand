@testable import BankCore
import XCTest

final class LearnTests: XCTestCase {
  func testPlan() { // 켜져 있을 때 본 자리에서 방법을 정한다
    let e = [Ear(80, any: true), Ear(21300, any: true), Ear(16107, any: false)]
    XCTAssertEqual(Learn.plan(e, known: []), [Door(21300, .front, moves: [21301, 21302, 21303, 21304]), Door(16107, .hand)])
    XCTAssertEqual(Learn.plan(e, known: [], six: true)[1], Door(16107, .six, moves: [16108, 16109, 16110, 16111]))
    XCTAssertEqual(Learn.plan([Ear(55920, any: true)], known: [Door(55920, .front, moves: [55921, 55922])]), [Door(55920, .front, moves: [55921, 55922])], "표에 있으면 표의 방법")
    XCTAssertEqual(Learn.plan([Ear(16107, any: false)], known: [Door(16107, .hand)], six: true)[0].way, .six, "표의 방법이 안 되면 바꿔 본다")
    XCTAssertEqual(Learn.plan([Ear(5000, any: true), Ear(5001, any: true)], known: [])[0].moves, [5002, 5003, 5004], "자기가 여는 다른 자리는 옮겨 갈 자리가 아니다")
  }
  func testPlanMoved() { // 옮겨 간 채로 켜져 있어도 사이트가 부르는 원래 자리를 배운다
    let a = Door(55920, .front, moves: [55921, 55922])
    XCTAssertEqual(Learn.plan([Ear(55921, any: true)], known: [a]), [a]); XCTAssertEqual(Learn.plan([Ear(55920, any: true), Ear(55921, any: true)], known: [a]), [a], "두 번 넣지 않는다")
  }
  func testStrayed() { // 옆 자리에 열린 채 손을 떼면 사이트가 못 찾는다
    let a = [Door(55920, .front, moves: [55921, 55922])]
    XCTAssertTrue(Learn.strayed(a, [Ear(55921, any: true)])); XCTAssertFalse(Learn.strayed(a, [Ear(55920, any: true), Ear(55921, any: true)])); XCTAssertFalse(Learn.strayed(a, [])); XCTAssertFalse(Learn.strayed([Door(16107, .hand)], [Ear(16108, any: false)]))
  }
  func testBridge() { // 이미 옆 자리에 열린 진짜를 켜지도 끄지도 않고 원래 자리에서 이어 준다
    let l = Net.listen(47222, six: false)!, q = DispatchQueue(label: "t"), src = DispatchSource.makeReadSource(fileDescriptor: l, queue: q)
    src.setEventHandler { let c = accept(l, nil, nil); if c >= 0 { _ = write(c, "real", 4); close(c) } }; src.setCancelHandler { close(l) }; src.resume(); defer { src.cancel() }
    let g = Gate(Prog(id: "t", name: "", what: "", team: "", home: [], jobs: [], doors: [Door(47221, .front, moves: [47222])], sure: true), q: DispatchQueue(label: "g"), wake: { _, b in XCTFail("켜라고 하면 안 된다"); b(false) }, changed: { _, _ in }); g.back = "127.0.0.1"
    g.q.sync { g.on() }; usleep(200_000)
    let s = Net.dial("127.0.0.1", 47221)!; _ = fcntl(s, F_SETFL, fcntl(s, F_GETFL) & ~O_NONBLOCK); var b = [UInt8](repeating: 0, count: 8); XCTAssertEqual(Darwin.read(s, &b, 8), 4); close(s); g.q.sync { g.stop() }
  }
  func testKeep() { // 켤 때마다 달라지는 자리는 버린다
    let p = [Door(100, .hand), Door(200, .hand), Door(300, .front, moves: [301])]
    XCTAssertEqual(Learn.keep(p, after: [Ear(100, any: false), Ear(301, any: true)], known: []), [p[0], p[2]])
    XCTAssertEqual(Learn.keep(p, after: [], known: [p[1]]), [p[1]], "표에 있는 자리는 남긴다")
  }
  func testEars() { // 듣는 자리를 읽는다
    let a = Net.listen(47201, six: false)!, b = Net.listen(47202, six: true)!; defer { close(a); close(b) }
    let s = socket(AF_INET, SOCK_STREAM, 0); defer { close(s) }; var x = Net.addr4("0.0.0.0", 47203)
    XCTAssertEqual(withUnsafePointer(to: &x) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(s, $0, 16) } }, 0); XCTAssertEqual(Darwin.listen(s, 1), 0)
    let e = Proc.ears(getpid()); XCTAssertTrue(e.contains(Ear(47201, any: false))); XCTAssertTrue(e.contains(Ear(47203, any: true))); XCTAssertFalse(e.contains { $0.port == 47202 }, "::1만 여는 자리")
  }
  func testCert() throws { // https로 답하는 자리의 인증서를 읽고, 심어 둔 인증서로 만든 것인지 가린다
    let d = NSTemporaryDirectory() + UUID().uuidString; try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(atPath: d) }
    func ssl(_ a: String) throws { let t = Process(); t.executableURL = URL(fileURLWithPath: "/bin/sh"); t.arguments = ["-c", "cd '\(d)' && /usr/bin/openssl " + a + " 2>/dev/null"]; try t.run(); t.waitUntilExit(); XCTAssertEqual(t.terminationStatus, 0, a) }
    try ssl("req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem -days 2 -subj '/CN=Test Bank CA'"); try ssl("req -newkey rsa:2048 -nodes -keyout s.key -out s.csr -subj '/CN=localhost'"); try "subjectAltName=DNS:bank.test,IP:127.0.0.1".write(toFile: d + "/x", atomically: true, encoding: .utf8); try ssl("x509 -extfile x -req -in s.csr -CA ca.pem -CAkey ca.key -CAcreateserial -out s.pem -days 2")
    let t = Process(); t.executableURL = URL(fileURLWithPath: "/usr/bin/openssl"); t.arguments = ["s_server", "-accept", "47204", "-cert", d + "/s.pem", "-key", d + "/s.key", "-quiet"]; t.standardOutput = FileHandle.nullDevice; t.standardError = FileHandle.nullDevice; try t.run(); defer { t.terminate() }
    var c: SecCertificate?; for _ in 0..<20 { c = Knock.cert(47204); if c != nil { break }; usleep(100_000) }
    let leaf = try XCTUnwrap(c), ca = try XCTUnwrap(Knock.read(String(contentsOfFile: d + "/ca.pem", encoding: .utf8))), name = try XCTUnwrap(SecCertificateCopyNormalizedSubjectSequence(ca) as Data?)
    XCTAssertTrue(Knock.ours(leaf, [name])); XCTAssertFalse(Knock.ours(leaf, [])); XCTAssertTrue(Knock.same(leaf, leaf)); XCTAssertTrue(Knock.named(leaf, "localhost")); XCTAssertTrue(Knock.named(leaf, "bank.test")); XCTAssertTrue(Knock.named(leaf, "127.0.0.1")); XCTAssertFalse(Knock.named(leaf, "bank")); XCTAssertFalse(Knock.named(ca, "localhost"))
    let n = Process(), np = Pipe(); n.executableURL = URL(fileURLWithPath: "/usr/sbin/netstat"); n.arguments = ["-anp", "tcp"]; n.standardOutput = np; try n.run(); let ns = String(decoding: np.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); XCTAssertFalse(ns.split(separator: "\n").contains { $0.contains("47204") && $0.contains("TIME_WAIT") }, "불러 본 흔적이 남으면 그 자리를 우리가 못 잡는다");
    let l = Net.listen(47205, six: false)!; defer { close(l) }; let at = Date(); XCTAssertNil(Knock.cert(47205, wait: 1)); XCTAssertLessThan(Date().timeIntervalSince(at), 2.5, "답이 없는 자리에서 오래 안 기다린다"); XCTAssertNil(Knock.cert(47206))
  }
  func testRoot() { // 은행 프로그램이 깔리는 두 곳만 본다
    XCTAssertEqual(New.root("/Applications/Foo/foo.app/Contents/MacOS/foo"), "/Applications/Foo/"); XCTAssertEqual(New.root("/Applications/Foo.app/Contents/MacOS/foo"), "/Applications/Foo.app/"); XCTAssertEqual(New.root("/Library/Application Support/Foo/bar/x"), "/Library/Application Support/Foo/")
    for x in ["/usr/libexec/rapportd", "/Library/PrivilegedHelperTools/com.docker.vmnetd", "/Applications/foo", "/Applications/Foo/../../etc/x", "/Users/me/x/y", "/opt/cisco/bin/vpnd"] { XCTAssertNil(New.root(x), x) }
  }
  func testMoreToKnown() { // 물어보고 넣은 것이 나중에 우리 표에 들어왔다
    let a = New(id: "new:com.wizvera.veraport", name: "Veraport", team: "C86MGS2A3T", home: "/Applications/Veraport/", jobs: [Job(sys: false, plist: "x", label: "com.wizvera.veraport")]), b = New(id: "new:z", name: "z", team: "Z", home: "/Applications/z/", jobs: [Job(sys: false, plist: "z", label: "z")])
    let (m, l) = New.settle([a, b], ["astx", "new:com.wizvera.veraport", "new:z"]); XCTAssertEqual(m, [b]); XCTAssertEqual(l, ["astx", "new:z", "veraport"])
    let (n, k) = New.settle([a], ["astx"]); XCTAssertEqual(n, []); XCTAssertEqual(k, ["astx"])
  }
  func testTitle() { // 앱이 없으면 폴더 이름으로. 회사 이름만 나오지 않게
    for (h, e, n) in [("/Library/Application Support/iniLINE/", "CrossEX/crossex/CrossEXService", "iniLINE CrossEX"), ("/Applications/zzProtect/", "zzProtect Online Security V1/x", "zzProtect Online Security V1"), ("/Applications/zz/", "bin/x", "zz"), ("/Applications/zz/", "x", "zz")] { XCTAssertEqual(New.title(h, h + e), n) }
  }
  func testNew() throws { // 표에 있는 것, 서명 없는 것, 회사 보안은 새로 찾은 것으로 내놓지 않는다
    let l = New.look(home: NSHomeDirectory()), g = New.guards()
    for n in l { XCTAssertNil(Table.known.first { $0.id == n.id }); XCTAssertEqual(n.team.count, 10); XCTAssertFalse(g.contains(n.team)); XCTAssertFalse(n.ears.isEmpty); XCTAssertTrue(n.home.hasSuffix("/")) }
    let d = NSTemporaryDirectory() + UUID().uuidString; try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(atPath: d) }
    try PropertyListSerialization.data(fromPropertyList: ["Label": "a.b", "Program": "/Applications/Safari.app/Contents/MacOS/Safari"], format: .xml, options: 0).write(to: URL(fileURLWithPath: d + "/a.plist"))
    XCTAssertEqual(New.look(home: "/", dirs: [d], skip: []), [], "맥에 딸린 앱은 회사 서명이 없다")
  }
  func testTeam() throws { // 회사 번호만 적힌 가짜 서명은 받지 않는다
    let app = "/Applications/BankKeeper.app/Contents/MacOS/BankKeeper"; try XCTSkipUnless(FileManager.default.fileExists(atPath: app))
    XCTAssertEqual(Find.team(app), Name.team)
    let f = NSTemporaryDirectory() + UUID().uuidString; try FileManager.default.copyItem(atPath: "/Library/PrivilegedHelperTools/com.seisalab.bank.helper", toPath: f); defer { try? FileManager.default.removeItem(atPath: f) }
    XCTAssertEqual(Find.team(f), Name.team); let h = try FileHandle(forUpdating: URL(fileURLWithPath: f)); try h.seek(toOffset: 40000); let b = try h.read(upToCount: 1)!; try h.seek(toOffset: 40000); try h.write(contentsOf: Data([b[0] ^ 0xff])); try h.close()
    XCTAssertNil(Find.team(f), "실행 파일이 바뀌면 진짜로 안 본다")
  }
  func testFreshCopy() throws { // 도우미를 바꿀 때 내용만 옮긴다. 권한 목록이 따라오면 누구나 관리자 도우미를 고칠 수 있다
    let d = NSTemporaryDirectory() + UUID().uuidString, a = d + "/a", b = d + "/b"; try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(atPath: d) }
    func sh(_ c: String) throws -> String { let t = Process(), o = Pipe(); t.executableURL = URL(fileURLWithPath: "/bin/sh"); t.arguments = ["-c", c]; t.standardOutput = o; try t.run(); let x = o.fileHandleForReading.readDataToEndOfFile(); t.waitUntilExit(); return String(decoding: x, as: UTF8.self) }
    try Data((0..<200_000).map { UInt8($0 % 251) }).write(to: URL(fileURLWithPath: a)); _ = try sh("/bin/chmod +a 'everyone allow write' '\(a)'; /bin/chmod 777 '\(a)'"); XCTAssertTrue(try sh("/bin/ls -le '\(a)'").contains("everyone allow write"))
    XCTAssertTrue(Fresh.copy(a, to: b)); XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: a)), try Data(contentsOf: URL(fileURLWithPath: b)))
    let l = try sh("/bin/ls -le '\(b)'"); XCTAssertFalse(l.contains("allow"), l); XCTAssertTrue(l.hasPrefix("-rw-------"), l)
    symlink(a, d + "/s"); XCTAssertFalse(Fresh.copy(d + "/s", to: d + "/c"), "바로가기는 안 따라간다"); XCTAssertFalse(Fresh.copy(d + "/none", to: d + "/c"))
    symlink(a, d + "/t"); XCTAssertTrue(Fresh.copy(b, to: d + "/t")); XCTAssertTrue(Drop.plain(d + "/t"), "미리 놓아 둔 바로가기를 따라 쓰지 않는다")
  }
  func testOldNote() throws { // 예전 앱과 도우미가 남긴 것도 읽힌다
    let i = try JSONDecoder().decode(Item.self, from: Data(#"{"id":"astx","on":true,"mem":1,"left":false}"#.utf8)); XCTAssertNil(i.ears); XCTAssertNil(i.new)
    let l = Learn(stamp: "x", doors: [Door(1, .front, moves: [2])]); XCTAssertEqual(try JSONDecoder().decode(Learn.self, from: JSONEncoder().encode(l)), l)
  }
  func testAwake() { let a = Awake.now; usleep(50_000); XCTAssertEqual(Awake.now - a, 0.05, accuracy: 0.05) }
}
