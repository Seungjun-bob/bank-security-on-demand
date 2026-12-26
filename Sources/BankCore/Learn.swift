import Foundation

/// 프로그램이 듣고 있는 자리 하나. any면 *로, 아니면 127.0.0.1로만 연다
public struct Ear: Codable, Hashable { public let port: Int, any: Bool; public init(_ port: Int, any: Bool) { self.port = port; self.any = any } }

/// 이 맥에서 껐다 켜 보고 배운 자리. 프로그램이 새 판이 되면(stamp) 다시 해 본다
public struct Learn: Codable, Equatable {
  public let stamp: String, doors: [Door]
  public init(stamp: String, doors: [Door]) { self.stamp = stamp; self.doors = doors }

  /// 켜져 있을 때 본 자리로 껐다 켜 볼 방법을 정한다. 표에 있는 자리는 표의 방법을 먼저 쓴다.
  /// six면 127.0.0.1 자리를 ::1에서 받는다. 연결을 쥐고 있으면 옆 자리로 옮겨 가는 것(INISAFE)이 있다
  public static func plan(_ ears: [Ear], known: [Door], six: Bool = false) -> [Door] {
    let ports = Set(ears.map(\.port)); var r: [Door] = []
    for e in ears where e.port >= 1024 && r.count < 8 {
      let near = (1...4).map { e.port + $0 }.filter { !ports.contains($0) && $0 < 65536 }
      // 지금 옮겨 가 있는 것이면 원래 자리를 지켜야 한다. 사이트는 원래 자리부터 부른다(안랩은 55920이 차 있으면 55921로 간다)
      if let d = known.first(where: { $0.port == e.port }) ?? known.first(where: { $0.moves.contains(e.port) }), !(six && d.way == .hand) { if !r.contains(where: { $0.port == d.port }) { r.append(d) }; continue }
      r.append(e.any ? Door(e.port, .front, moves: near) : six ? Door(e.port, .six, moves: near) : Door(e.port, .hand))
    }
    return r
  }
  /// 원래 자리를 두고 옆 자리에 열려 있나. 우리가 원래 자리를 지키는 동안 켜지면 이렇게 된다. 우리가 손을 떼면 원래 자리는 아무도 안 받는다
  public static func strayed(_ doors: [Door], _ ears: [Ear]) -> Bool {
    let p = Set(ears.map(\.port)); return doors.contains { d in !p.contains(d.port) && d.moves.contains(where: p.contains) }
  }
  /// 다시 켜졌을 때도 연 자리만 남긴다. 그때그때 다르게 여는 자리는 지켜도 소용이 없다. 표에 있는 자리는 그대로 둔다
  public static func keep(_ plan: [Door], after: [Ear], known: [Door]) -> [Door] {
    let now = Set(after.map(\.port))
    return plan.filter { d in known.contains(d) || now.contains(d.port) || d.moves.contains(where: now.contains) }
  }
}

/// 이 맥 안의 자리를 두드려 본다. 브라우저처럼 https로 묻고 상대가 보여 주는 인증서를 받는다
public enum Knock {
  /// 자리에 연결만 한다. six면 ::1로 건다(사이트가 localhost로 부를 때)
  public static func dial(_ port: Int, six: Bool = false) -> Int32? {
    if !six { return Net.dial("127.0.0.1", port) }
    let s = socket(AF_INET6, SOCK_STREAM, 0); guard s >= 0 else { return nil }
    Net.set(s, SO_NOSIGPIPE); _ = fcntl(s, F_SETFD, FD_CLOEXEC)
    var a = sockaddr_in6(); a.sin6_len = 28; a.sin6_family = sa_family_t(AF_INET6); a.sin6_port = in_port_t(port).bigEndian; a.sin6_addr = in6addr_loopback
    if withUnsafePointer(to: &a, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, 28) } }) != 0 { close(s); return nil }
    return s
  }
  public static func cert(_ port: Int, six: Bool = false, wait: Double = 2.5) -> SecCertificate? { dial(port, six: six).flatMap { cert(on: $0, wait: wait) } }
  /// 걸어 둔 연결로 https를 묻고 인증서만 받는다. 연결은 여기서 닫는다.
  /// openssl이 직접 걸면 끊은 흔적이 진짜가 열던 자리에 30초쯤 남아서, 끈 다음에 우리가 그 자리를 못 잡는다. 그래서 사이에서 넘겨 주고 흔적 없이 끊는다
  public static func cert(on u: Int32, wait: Double = 2.5) -> SecCertificate? {
    defer { Net.cut(u) }
    guard let l = Net.listen(0, six: false) else { return nil }; defer { close(l) }
    var a = sockaddr_in(), n = socklen_t(16)
    guard withUnsafeMutablePointer(to: &a, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(l, $0, &n) } }) == 0 else { return nil }
    let t = Process(), o = Pipe(), i = Pipe(), end = Awake.now + wait
    t.executableURL = URL(fileURLWithPath: "/usr/bin/openssl"); t.arguments = ["s_client", "-connect", "127.0.0.1:\(UInt16(bigEndian: a.sin_port))", "-servername", "localhost"]
    t.standardOutput = o; t.standardError = FileHandle.nullDevice; t.standardInput = i
    guard (try? t.run()) != nil else { return nil }
    defer { try? i.fileHandleForWriting.close(); if t.isRunning { t.terminate() }; t.waitUntilExit() }
    var w = pollfd(fd: l, events: Int16(POLLIN), revents: 0); guard poll(&w, 1, 2000) == 1 else { return nil }
    let c = accept(l, nil, nil); guard c >= 0 else { return nil }; Net.set(c, SO_NOSIGPIPE); defer { close(c) }
    for s in [c, u] { _ = fcntl(s, F_SETFL, fcntl(s, F_GETFL) & ~O_NONBLOCK) }
    let r = o.fileHandleForReading.fileDescriptor; var d = Data(), b = [UInt8](repeating: 0, count: 16384); let mark = Data("-----END CERTIFICATE-----".utf8)
    // 인증서까지만 읽고 그만둔다
    while Awake.now < end, d.count < 1 << 20 {
      var f = [c, u, r].map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
      guard poll(&f, 3, 200) >= 0 else { break }
      if f[2].revents != 0 { let k = Darwin.read(r, &b, b.count); if k <= 0 { break }; d.append(contentsOf: b[0..<k]); if d.range(of: mark) != nil { break } }
      var over = false
      for (x, from, to) in [(0, c, u), (1, u, c)] where f[x].revents != 0 { let k = Darwin.read(from, &b, b.count); var at = 0; while at < k { let m = b.withUnsafeBytes { write(to, $0.baseAddress! + at, k - at) }; if m <= 0 { break }; at += m }; if k <= 0 { over = true } }
      if over { let rest = o.fileHandleForReading; shutdown(c, SHUT_RDWR); var g = pollfd(fd: r, events: Int16(POLLIN), revents: 0); while poll(&g, 1, 300) == 1 { let x = rest.availableData; if x.isEmpty { break }; d.append(x) }; break } // 상대가 끊었다. 그때까지 받은 것만 본다
    }
    return read(String(decoding: d, as: UTF8.self))
  }
  /// 인증서가 이 이름으로 쓰라고 만든 것인가. 사이트가 localhost로 부르는지 127.0.0.1로 부르는지 짐작한다
  public static func named(_ c: SecCertificate, _ name: String) -> Bool {
    guard let v = SecCertificateCopyValues(c, [kSecOIDSubjectAltName, kSecOIDCommonName] as CFArray, nil) as? [String: [String: Any]] else { return false }
    func has(_ x: Any?) -> Bool { if let s = x as? String { return s == name }; if let l = x as? [Any] { return l.contains(where: has) }; if let d = x as? [String: Any] { return has(d[kSecPropertyKeyValue as String]) }; return false }
    return v.values.contains(where: has)
  }
  /// 인증서를 안 보여 주는 자리는 연결만 걸어 두고 진짜로 이어지는지 본다
  public static func touch(_ port: Int, wait: Double, _ ok: () -> Bool) -> Bool {
    guard let s = Net.dial("127.0.0.1", port) else { return false }; defer { Net.cut(s) }
    let end = Awake.now + wait
    while Awake.now < end { if ok() { return true }; usleep(100_000) }
    return false
  }
  /// 같은 회사가 만든 인증서인가. 다른 프로그램이 그 자리에서 답한 것을 진짜로 잘못 알지 않게
  public static func same(_ a: SecCertificate, _ b: SecCertificate) -> Bool { SecCertificateCopyNormalizedIssuerSequence(a) as Data? == SecCertificateCopyNormalizedIssuerSequence(b) as Data? }
  static func read(_ s: String) -> SecCertificate? {
    guard let a = s.range(of: "-----BEGIN CERTIFICATE-----"), let b = s.range(of: "-----END CERTIFICATE-----"), a.upperBound < b.lowerBound,
          let d = Data(base64Encoded: String(s[a.upperBound..<b.lowerBound]), options: .ignoreUnknownCharacters) else { return nil }
    return SecCertificateCreateWithData(nil, d as CFData)
  }
  /// 듣는 자리 가운데 심어 둔 인증서로 답하는 곳이 있나
  public static func bank(_ e: [Ear], _ planted: Set<Data>) -> Bool { e.prefix(8).contains { cert($0.port).map { ours($0, planted) } ?? false } }
  /// 맥 전체가 믿게 따로 심어 둔 인증서들의 이름
  public static func planted() -> Set<Data> {
    var l: CFArray?
    guard SecTrustSettingsCopyCertificates(.admin, &l) == errSecSuccess, let c = l as? [SecCertificate] else { return [] }
    return Set(c.compactMap { SecCertificateCopyNormalizedSubjectSequence($0) as Data? })
  }
  /// 심어 둔 인증서로 만든 것인가. 웹 사이트가 이 맥 안의 프로그램에 말을 걸게 하려면 이렇게 할 수밖에 없다. 줌, 도커, VPN은 이렇게 하지 않는다
  public static func ours(_ c: SecCertificate, _ planted: Set<Data>) -> Bool { (SecCertificateCopyNormalizedIssuerSequence(c) as Data?).map(planted.contains) ?? false }
}

/// 표에 없는 프로그램. 이름을 몰라도 자동 실행, 회사 서명, 듣는 자리로 찾는다
public struct New: Codable, Equatable {
  public let id, name, team, home: String, jobs: [Job]
  public var ears: [Ear] = []
  public var prog: Prog { Prog(id: id, name: name, what: "이 맥에서 찾은 프로그램", team: team, home: [home], jobs: jobs, doors: [], sure: false) }

  /// 프로그램이 사는 폴더. 은행 프로그램이 깔리는 두 곳만 본다. 맥에 딸린 것과 다른 앱의 도우미는 여기서 빠진다
  static func root(_ exe: String) -> String? {
    guard !exe.contains("/../"), !exe.contains("//") else { return nil }
    for b in ["/Applications/", "/Library/Application Support/"] where exe.hasPrefix(b) {
      let r = exe.dropFirst(b.count).split(separator: "/", omittingEmptySubsequences: false)
      return r.count >= 2 && !r[0].isEmpty ? b + r[0] + "/" : nil
    }
    return nil
  }
  /// 네트워크나 보안 확장을 넣은 회사. 회사 VPN과 백신이라 건드리지 않는다
  static func guards(_ f: String = "/Library/SystemExtensions/db.plist") -> Set<String> {
    guard let d = FileManager.default.contents(atPath: f), let p = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any], let l = p["extensions"] as? [[String: Any]] else { return [] }
    return Set(l.compactMap { $0["teamID"] as? String })
  }
  /// 서명 없는 실행 파일이면 같은 폴더의 앱을 증거로 삼는다(nProtect가 이렇다). 회사가 하나일 때만
  static func proof(_ home: String) -> (String, String)? {
    guard let e = FileManager.default.enumerator(atPath: home) else { return nil }
    var r: [(String, String)] = [], n = 0
    for case let x as String in e { n += 1; if n > 2000 { break }; if x.hasSuffix(".app") { e.skipDescendants(); if let t = Find.team(home + x) { r.append((home + x, t)) } } }
    return Set(r.map { $0.1 }).count == 1 ? r.sorted { $0.0 < $1.0 }.first : nil
  }
  /// 다룰 수 있을 만한 것 전부. 켜져 있고 어디든 듣고 있는 것만
  public static func look(home: String, dirs: [String]? = nil, skip: Set<String>? = nil) -> [New] {
    let f = FileManager.default, bad = skip ?? guards(), labels = Set(Table.known.flatMap { $0.jobs.map(\.label) }), homes = Table.known.flatMap(\.home), run = Proc.all()
    var r: [String: New] = [:], mixed = Set<String>()
    for d in dirs ?? ["/Library/LaunchAgents", "/Library/LaunchDaemons", home + "/Library/LaunchAgents"] {
      for n in ((try? f.contentsOfDirectory(atPath: d)) ?? []).sorted() where n.hasSuffix(".plist") {
        let file = d + "/" + n // 바로가기일 수도 있다(MagicLine). 관리자만 쓸 수 있는 폴더에서만 따라간다
        if d.hasPrefix(home + "/"), !Drop.plain(file) { continue }
        guard let x = f.contents(atPath: file), let p = try? PropertyListSerialization.propertyList(from: x, format: nil) as? [String: Any], let label = p["Label"] as? String, !label.isEmpty, !label.contains("/"), !labels.contains(label), !label.hasPrefix("com.apple."),
              let exe = p["Program"] as? String ?? (p["ProgramArguments"] as? [String])?.first, let h = root(exe), !mixed.contains(h), f.fileExists(atPath: exe), !homes.contains(where: { exe.hasPrefix($0) || $0.hasPrefix(h) }) else { continue }
        var j = Job(sys: d.hasSuffix("LaunchDaemons"), plist: file, label: label), t = Find.team(exe)
        if t == nil, let y = proof(h) { t = y.1; j.proof = y.0 }
        guard let t, t != Name.team, !bad.contains(t) else { continue }
        if let o = r[h] { if o.team == t { r[h] = New(id: o.id, name: o.name, team: t, home: h, jobs: o.jobs + [j]) } else { r[h] = nil; mixed.insert(h) }; continue }
        r[h] = New(id: "new:" + label, name: title(h, exe), team: t, home: h, jobs: [j])
      }
    }
    return r.values.compactMap { n in var n = n; n.ears = Proc.of(n.prog, run).reduce(into: Set<Ear>()) { $0.formUnion(Proc.ears($1.pid)) }.sorted { $0.port < $1.port }; return n.ears.isEmpty ? nil : n }.sorted { $0.id < $1.id }
  }
  /// 우리 앱 새 판의 표에 들어온 것은 표의 것으로 바꾼다. 꺼 둔 것으로 적힌 이름표도 같이 바꿔야 나중에 다시 켤 수 있다
  public static func settle(_ more: [New], _ asleep: [String]) -> ([New], [String]) {
    var l = asleep
    let m = more.filter { n in
      guard let p = Table.known.first(where: { k in k.jobs.contains { j in n.jobs.contains { $0.label == j.label } } }) else { return true }
      if l.contains(n.id) { l = l.filter { $0 != n.id && $0 != p.id } + [p.id] }
      return false
    }
    return (m, l)
  }
  /// 폴더 안의 앱 이름, 없으면 폴더 이름. 회사 이름 폴더 안에 또 폴더가 있으면 그것까지(iniLINE CrossEX)
  static func title(_ h: String, _ exe: String = "") -> String {
    let f = FileManager.default, dir = String(h.dropLast()), last = (dir as NSString).lastPathComponent
    let a = dir.hasSuffix(".app") ? dir : (try? f.contentsOfDirectory(atPath: dir))?.sorted().first { $0.hasSuffix(".app") && !$0.lowercased().contains("uninst") }.map { dir + "/" + $0 }
    let i = a.flatMap { NSDictionary(contentsOfFile: $0 + "/Contents/Info.plist") }
    let n = (i?["CFBundleDisplayName"] ?? i?["CFBundleName"]) as? String ?? ""
    if !n.isEmpty, n.count <= 40 { return n }
    if last.hasSuffix(".app") { return String(last.dropLast(4)) }
    let r = exe.hasPrefix(h) ? exe.dropFirst(h.count).split(separator: "/").map(String.init) : []
    guard r.count > 1, !r[0].contains("."), !["bin", "MacOS", "Contents"].contains(r[0]) else { return last }
    return r[0].lowercased().hasPrefix(last.lowercased()) ? r[0] : last + " " + r[0]
  }
}
