import Foundation
import Security

/// 지금 이 맥에 깔린 것 하나의 상태
public struct Item: Codable, Equatable {
  public var id: String, on: Bool, mem: Int64, since: Double?
  /// 프로그램은 지워졌는데 자동 실행 설정만 남은 것
  public var left: Bool
  /// 지금 듣고 있는 자리
  public var ears: [Ear]? = nil
  /// 표에 없던 것이면 무엇인지
  public var new: New? = nil
  /// 도우미가 스스로를 알려 줄 때 쓰는 이름표
  public static let own = "helper"
  public init(id: String, on: Bool, mem: Int64, since: Double?, left: Bool) { self.id = id; self.on = on; self.mem = mem; self.since = since; self.left = left }
}

public enum Proc {
  public static func path(_ p: pid_t) -> String { var b = [CChar](repeating: 0, count: 4096); return proc_pidpath(p, &b, 4096) > 0 ? String(cString: b) : "" }
  public static func all() -> [(pid: pid_t, path: String)] {
    var p = [pid_t](repeating: 0, count: 8192)
    let n = proc_listallpids(&p, Int32(p.count * MemoryLayout<pid_t>.size))
    return p.prefix(Int(max(0, n))).compactMap { let s = path($0); return s.isEmpty ? nil : ($0, s) }
  }
  /// 이 맥을 시동한 때
  public static func boot() -> Double { var t = timeval(), n = MemoryLayout<timeval>.size; return sysctlbyname("kern.boottime", &t, &n, nil, 0) == 0 ? Double(t.tv_sec) : 0 }
  /// 활성 상태 보기의 "메모리"와 같은 값. 남의 프로그램 것은 관리자만 볼 수 있다
  public static func mem(_ p: pid_t) -> Int64 {
    var r = rusage_info_v4()
    let k = withUnsafeMutablePointer(to: &r) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(p, RUSAGE_INFO_V4, $0) } }
    return k == 0 ? Int64(r.ri_phys_footprint) : 0
  }
  /// 이 프로그램이 띄운 것. 브라우저가 확장 프로그램으로 직접 띄운 것(CrossEX, TouchEn)은 뺀다.
  /// 그것은 쓰는 동안만 떠 있다가 브라우저와 함께 끝나고, 끝내면 로그인하다 끊긴다
  public static func of(_ p: Prog, _ l: [(pid: pid_t, path: String)]? = nil) -> [(pid: pid_t, path: String)] {
    (l ?? all()).filter { r in p.home.contains { r.path.hasPrefix($0) } && !lent(r.pid, p) }
  }
  static func lent(_ x: pid_t, _ p: Prog) -> Bool {
    guard let u = info(x)?.kp_eproc.e_ppid, u > 1 else { return false }
    let f = path(u)
    return f.contains(".app/Contents/") && !p.home.contains { f.hasPrefix($0) }
  }
  public static func now(_ p: Prog) -> Double? { of(p).compactMap { began($0.pid) }.min() }
  /// 언제 켜졌나. 암호 없이도 볼 수 있다
  public static func began(_ p: pid_t) -> Double? {
    guard let t = info(p)?.kp_proc.p_starttime else { return nil }
    return t.tv_sec > 0 ? Double(t.tv_sec) + Double(t.tv_usec) / 1e6 : nil
  }
  /// 인텔용으로 돌고 있나(P_TRANSLATED)
  static func intel(_ p: pid_t) -> Bool { (info(p)?.kp_proc.p_flag ?? 0) & 0x20000 != 0 }
  static func info(_ p: pid_t) -> kinfo_proc? {
    var k = kinfo_proc(), n = MemoryLayout<kinfo_proc>.stride, m = [CTL_KERN, KERN_PROC, KERN_PROC_PID, p]
    return sysctl(&m, 4, &k, &n, nil, 0) == 0 && n > 0 ? k : nil
  }
  /// 도우미를 깔기 전에 관리자 것의 메모리를 맥의 top에 물어본다. 활성 상태 보기와 같은 값이고 1초쯤 걸린다
  public static func ask(_ l: [pid_t]) -> [pid_t: Int64] {
    guard !l.isEmpty else { return [:] }
    let t = Process(), o = Pipe()
    t.executableURL = URL(fileURLWithPath: "/usr/bin/top"); t.arguments = ["-l", "1", "-stats", "pid,mem"] + l.flatMap { ["-pid", String($0)] }
    t.standardOutput = o; t.standardError = FileHandle.nullDevice
    guard (try? t.run()) != nil else { return [:] }
    let d = o.fileHandleForReading.readDataToEndOfFile(); t.waitUntilExit()
    return read(String(decoding: d, as: UTF8.self), Set(l))
  }
  /// "87020  13M" 같은 줄을 읽는다
  static func read(_ s: String, _ l: Set<pid_t>) -> [pid_t: Int64] {
    var r: [pid_t: Int64] = [:]
    for x in s.split(separator: "\n") {
      let w = x.split(separator: " ")
      guard w.count == 2, let p = pid_t(w[0]), l.contains(p) else { continue }
      let v = w[1].trimmingCharacters(in: CharacterSet(charactersIn: "+-")), u: [Character: Double] = ["B": 1, "K": 1024, "M": 1_048_576, "G": 1_073_741_824]
      if let c = v.last, let m = u[c], let n = Double(v.dropLast()) { r[p] = Int64(n * m) }
    }
    return r
  }
  /// 이 포트로 이어져 있는 연결이 있나
  public static func busy(_ p: pid_t, _ ports: Set<Int>) -> Bool { any(p) { $0.tcpsi_state == TSI_S_ESTABLISHED && ports.contains(Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: $0.tcpsi_ini.insi_lport)))) } }
  /// 이 맥 안에서 지금 이어져 있거나 방금 끊은 포트. 짧게 부르고 끊는 사이트도 맥에 30초쯤 흔적이 남는다. 관리자가 아니면 자기 것만 보인다
  public static func recent(_ ports: Set<Int>) -> Set<Int> {
    var n = 0; guard sysctlbyname("net.inet.tcp.pcblist64", nil, &n, nil, 0) == 0, n > 0 else { return [] }
    n += 16384; var b = [UInt8](repeating: 0, count: n) // 재고 읽는 사이에 늘 수 있다
    guard sysctlbyname("net.inet.tcp.pcblist64", &b, &n, nil, 0) == 0 else { return [] }
    return b.withUnsafeBytes { r in
      var at = 0, got = Set<Int>(); let head = MemoryLayout<xinpgen>.size, one = MemoryLayout<xtcpcb64>.size
      while at + 4 <= n {
        let l = Int(r.loadUnaligned(fromByteOffset: at, as: UInt32.self)); guard l > 0 else { break }
        if l > head, l >= one, at + one <= n {
          let t = r.loadUnaligned(fromByteOffset: at, as: xtcpcb64.self), i = t.xt_inpcb
          if t.t_state >= 4, t.t_state != 5 { // 이어짐(ESTABLISHED)부터 끊은 뒤(TIME_WAIT)까지. 상대가 끊었는데 프로그램이 안 치운 것(CLOSE_WAIT)은 언제까지고 남아서 뺀다
            let here = i.inp_vflag & UInt8(INP_IPV4) != 0 ? i.inp_dependfaddr.inp46_foreign.ia46_addr4.s_addr & 0xff == 127 : withUnsafeBytes(of: i.inp_dependfaddr.inp6_foreign) { $0.dropLast().allSatisfy { $0 == 0 } && $0.last == 1 }
            if here { for p in [Int(UInt16(bigEndian: i.inp_lport)), Int(UInt16(bigEndian: i.inp_fport))] where ports.contains(p) { got.insert(p) } }
          }
        }
        at += l
      }
      return got
    }
  }
  /// 어디서든 듣고 있나
  public static func hears(_ p: pid_t) -> Bool { any(p) { $0.tcpsi_state == TSI_S_LISTEN } }
  /// 듣고 있는 자리. 관리자 것은 관리자만 볼 수 있다
  public static func ears(_ p: pid_t) -> Set<Ear> {
    var r = Set<Ear>()
    _ = any(p) { t in
      guard t.tcpsi_state == TSI_S_LISTEN else { return false }
      let i = t.tcpsi_ini, port = Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: i.insi_lport)))
      if i.insi_vflag & UInt8(INI_IPV4) != 0 { r.insert(Ear(port, any: i.insi_laddr.ina_46.i46a_addr4.s_addr == 0)) }
      else { var a = i.insi_laddr.ina_6; if withUnsafeBytes(of: &a, { $0.allSatisfy { $0 == 0 } }) { r.insert(Ear(port, any: true)) } } // ::1만 여는 것은 사이트가 못 부르는 자리라 뺀다
      return false
    }
    return r
  }
  private static func any(_ p: pid_t, _ ok: (tcp_sockinfo) -> Bool) -> Bool {
    let n = proc_pidinfo(p, PROC_PIDLISTFDS, 0, nil, 0)
    guard n > 0 else { return false }
    var f = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(n) / MemoryLayout<proc_fdinfo>.size + 8)
    let m = proc_pidinfo(p, PROC_PIDLISTFDS, 0, &f, Int32(f.count * MemoryLayout<proc_fdinfo>.size))
    for x in f.prefix(Int(max(0, m)) / MemoryLayout<proc_fdinfo>.size) where x.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
      var s = socket_fdinfo()
      guard proc_pidfdinfo(p, x.proc_fd, PROC_PIDFDSOCKETINFO, &s, Int32(MemoryLayout<socket_fdinfo>.size)) > 0, s.psi.soi_kind == SOCKINFO_TCP else { continue }
      if ok(s.psi.soi_proto.pri_tcp) { return true }
    }
    return false
  }
}

public enum Find {
  public static func real(_ j: Job, home: String) -> String { j.plist.hasPrefix("~") ? home + j.plist.dropFirst() : j.plist }
  /// 자동 실행 설정에 적힌 실행 파일
  static func exe(_ f: String, _ label: String) -> String? {
    guard let d = FileManager.default.contents(atPath: f), let p = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any], p["Label"] as? String == label else { return nil }
    return p["Program"] as? String ?? (p["ProgramArguments"] as? [String])?.first
  }
  private static var teams: [String: String?] = [:]; private static let lock = NSLock()
  /// 서명한 회사. 적힌 번호만 읽지 않고, 애플이 그 회사에 준 인증서로 한 진짜 서명이고 실행 파일이 안 바뀌었는지까지 본다.
  /// 딸린 파일은 안 본다. MagicLine과 nProtect는 깔면서 딸린 파일을 바꿔 놓는다
  static func team(_ f: String) -> String? {
    let k = f + mark(f); lock.lock(); if let t = teams[k] { lock.unlock(); return t }; lock.unlock()
    let t = check(f); lock.lock(); teams[k] = .some(t); lock.unlock(); return t
  }
  private static func check(_ f: String) -> String? {
    var c: SecStaticCode?, i: CFDictionary?, r: SecRequirement?
    guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: f) as CFURL, [], &c) == errSecSuccess, let c, SecCodeCopySigningInformation(c, SecCSFlags(rawValue: kSecCSSigningInformation), &i) == errSecSuccess,
          let t = (i as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String, t.count == 10, t.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
          SecRequirementCreateWithString("anchor apple generic and certificate leaf[subject.OU] = \"\(t)\"" as CFString, [], &r) == errSecSuccess, let r,
          SecStaticCodeCheckValidity(c, SecCSFlags(rawValue: kSecCSDoNotValidateResources | kSecCSCheckAllArchitectures), r) == errSecSuccess else { return nil }
    return t
  }
  /// 파일이 바뀌었는지 알아보는 표시
  static func mark(_ f: String) -> String { var s = stat(); return stat(f, &s) == 0 ? "|\(s.st_ino)|\(s.st_size)|\(s.st_mtimespec.tv_sec).\(s.st_mtimespec.tv_nsec)" : "|없음" }
  /// 프로그램의 판. 실행 파일이 바뀌면 달라진다
  public static func stamp(_ p: Prog, home: String) -> String { p.jobs.compactMap { j in exe(real(j, home: home), j.label).map { $0 + mark($0) } }.sorted().joined(separator: "\n") }
  /// 다뤄도 되는 자동 실행만. 이름표, 파일 자리, 회사 서명이 다 맞아야 한다
  public static func jobs(_ p: Prog, home: String) -> [Job] {
    p.jobs.filter { j in
      guard let e = exe(real(j, home: home), j.label), !e.contains("/../"), p.home.contains(where: { e.hasPrefix($0) }) else { return false }
      if let t = team(e) { return t == p.team }
      // 서명이 없으면 같은 폴더의 앱으로 본다. 다른 회사 서명이 있으면 여기까지 오지 않는다
      return FileManager.default.fileExists(atPath: e) && j.proof.map { x in p.home.contains { x.hasPrefix($0) } && team(x) == p.team } ?? false
    }
  }
  /// 프로그램이 없는데 남아 있는 자동 실행 설정 파일
  public static func left(_ p: Prog, home: String) -> [String] {
    p.jobs.compactMap { j in
      let f = real(j, home: home)
      guard let e = exe(f, j.label), p.home.contains(where: { e.hasPrefix($0) }), !FileManager.default.fileExists(atPath: e) else { return nil }
      return f
    }
  }
  /// 프로그램마다 가장 먼저 켜진 때
  public static func began() -> [String: Double] {
    let run = Proc.all(); var r: [String: Double] = [:]
    for p in Table.all { if let t = Proc.of(p, run).compactMap({ Proc.began($0.pid) }).min() { r[p.id] = t } }
    return r
  }
  /// 볼 수 없던 관리자 것의 메모리를 채운다
  public static func fill(_ l: [Item]) -> [Item] {
    let run = Proc.all(); var who: [pid_t: String] = [:]
    for i in l where i.on { if let p = Table.by(i.id) { for x in Proc.of(p, run) where Proc.mem(x.pid) == 0 { who[x.pid] = i.id } } }
    let m = Proc.ask(Array(who.keys))
    return l.map { i in var i = i; i.mem += who.filter { $0.value == i.id }.reduce(0) { $0 + (m[$1.key] ?? 0) }; return i }
  }
  public static func look(home: String) -> [Item] {
    let run = Proc.all()
    return Table.all.compactMap { p in
      let j = jobs(p, home: home)
      if j.isEmpty { return left(p, home: home).isEmpty ? nil : Item(id: p.id, on: false, mem: 0, since: nil, left: true) }
      let mine = Proc.of(p, run)
      // 파일이 만들어진 날은 회사가 만든 날이라, 이 맥에 들어온 날을 쓴다
      let day = try? URL(fileURLWithPath: p.home[0]).resourceValues(forKeys: [.addedToDirectoryDateKey]).addedToDirectoryDate
      var r = Item(id: p.id, on: !mine.isEmpty, mem: mine.reduce(0) { $0 + Proc.mem($1.pid) }, since: day?.timeIntervalSince1970, left: false)
      r.ears = mine.reduce(into: Set<Ear>()) { $0.formUnion(Proc.ears($1.pid)) }.sorted { $0.port < $1.port }
      return r
    }
  }
}
