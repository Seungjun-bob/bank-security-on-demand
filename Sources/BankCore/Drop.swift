import Foundation

/// 프로그램을 지울 때 같이 지울 것. 여기 적힌 자리만 지운다. 공동인증서(~/Library/Preferences/NPKI)와 사람 폴더 안의 설정은 적지 않는다
public struct Rest {
  /// 폴더와 파일
  var files: [String] = []
  /// 맥 전체 키체인에 넣어 둔 회사 인증서 이름. 127.0.0.1, localhost 같은 이름은 누구 것인지 몰라 두고 간다
  public var certs: [String] = []
  /// 설치 기록. *로 끝나면 그렇게 시작하는 것 전부
  public var pkgs: [String] = []
}
/// 쓰는 곳. 2026-12-25에 사이트 44곳을 열어 그 프로그램을 부르거나 페이지에 넣어 둔 곳만 적었다
public struct Used { public var bank: [String] = [], card: [String] = [], gov: [String] = []
  /// "은행, 카드, 관공서"
  public var kinds: String { [("은행", bank), ("카드", card), ("관공서", gov)].filter { !$0.1.isEmpty }.map { $0.0 }.joined(separator: ", ") }
  public var all: [String] { bank + card + gov }
  /// 하나씩만 뽑은 보기
  public var some: [String] { [bank.first, card.first, gov.first].compactMap { $0 } }
}

public enum Drop {
  static let S = "/Library/Application Support/", N = "/Library/Google/Chrome/NativeMessagingHosts/", M = "/Library/Application Support/Mozilla/NativeMessagingHosts/", P = "/Library/Internet Plug-Ins/"
  public static let table: [String: Rest] = [
    "astx": Rest(files: ["/Applications/AhnLab/ASTx", "/private/var/log/astx.log", "/private/var/log/astxerr.log"], certs: ["ASTxLocalCA"], pkgs: ["com.ahnlab.astx.AhnLab.pkg", "com.ahnlab.astxagent.pkg", "com.ahnlab.astxd.pkg"]),
    // iniLINE/CrossEX 폴더는 INISAFE와 CrossEX가 나눠 쓴다. 통째로 지우지 않는다
    "inisafe": Rest(files: ["/Applications/CrossWebEX", S + "iniLINE/CrossWebEX", S + "iniLINE/CrossEX/crosswebex", "/Library/Frameworks/CrossWebEXFramework.framework", P + "npinilinecrosswebex.plugin", N + "kr.co.iniline.crosswebex.json", M + "kr.co.iniline.crosswebex.firefox.json"], certs: ["Initech Root Authority - CrossWeb EX"], pkgs: ["kr.co.initech.pkg.CrossWebEX"]),
    "ipinside": Rest(files: ["/Applications/IPinside.app"], certs: ["INTEREZEN CA"], pkgs: ["com.interezen.IPinside"]),
    "anysign": Rest(files: ["/Applications/SoftForum"], certs: ["Hancom With Root Authority"], pkgs: ["com.softforum.anysign4pc"]),
    "veraport": Rest(files: ["/Applications/Veraport", S + "wizvera/veraport"], certs: ["VERAPORT-CA"], pkgs: ["com.wizvera.vp20handler"]),
    "delfino": Rest(files: ["/Applications/Delfino", S + "wizvera/delfino"], certs: ["DELFINO-CA"], pkgs: ["com.wizvera.delfino"]),
    "crossex": Rest(files: [S + "iniLINE/CrossEX/crossex", S + "iniLINE/CrossEX/touchenex", "/Applications/CrossEX/crossex", "/Applications/CrossEX/touchenex", P + "npraontouchenex.plugin", N + "kr.co.raon.touchenex.json", M + "kr.co.raon.touchenex.firefox.json"], certs: ["iniLINE CrossEX RootCA2"], pkgs: ["kr.co.iniline.pkg.CrossEXPackage", "kr.co.iniline.pkg.CrossEXServicePackage"]),
    "magicline": Rest(files: ["/Applications/MagicLine4NX"], certs: ["Dreamsecurity ROOT CA"], pkgs: ["com.dreamsecurity.MagicLine4NX"]),
    "unisign": Rest(files: ["/Applications/UniSignCRSV3"], certs: ["Crosscert_Trust_Root_CA"], pkgs: ["com.crosscert.unicrslocalserver.installer"]),
    "nprotect": Rest(files: ["/Applications/nProtect/nProtect Online Security V1"], certs: ["INCA Internet Co., Ltd. G3"], pkgs: ["com.nprotect.nprotectOnlineSecurityV1.*"]),
    "touchen": Rest(files: [S + "raonsecure/TouchEn nxKey", "/Applications/TouchEn nxKey", "/Library/Extensions/TKVHD.kext"], pkgs: ["com.raonsecure.pkg.nxkey"]),
  ]
  public static let used: [String: Used] = [
    "astx": Used(bank: ["국민은행", "신한은행", "우리은행", "농협", "새마을금고", "산업은행", "부산은행"], card: ["국민카드"], gov: ["건강보험"]),
    "inisafe": Used(bank: ["신한은행", "농협", "수협은행", "광주은행", "SC제일은행"], card: ["BC카드"]),
    "ipinside": Used(bank: ["하나은행", "기업은행", "수협은행", "광주은행", "전북은행", "경남은행"], card: ["우리카드", "삼성카드"], gov: ["홈택스"]),
    "anysign": Used(bank: ["우리은행", "전북은행", "산업은행", "우체국"], card: ["롯데카드"], gov: ["전자소송", "건강보험", "고용24", "인터넷등기소"]),
    "veraport": Used(bank: ["수협은행", "부산은행", "광주은행", "전북은행"], card: ["우리카드", "하나카드"], gov: ["홈택스"]),
    "delfino": Used(bank: ["신협", "국민은행", "하나은행", "기업은행", "새마을금고", "경남은행"], card: ["신한카드", "국민카드", "현대카드", "하나카드"]),
    "crossex": Used(bank: ["신한은행", "하나은행", "우리은행", "농협", "기업은행", "수협은행"], card: ["우리카드"], gov: ["홈택스", "위택스", "건강보험", "국민연금", "고용24", "인터넷등기소"]),
    "magicline": Used(bank: ["국민은행", "하나은행", "우리은행", "전북은행", "산업은행"], card: ["삼성카드"], gov: ["홈택스", "나라장터"]),
    "nprotect": Used(bank: ["우체국", "신협", "전북은행", "저축은행", "경남은행"], card: ["삼성카드", "현대카드", "BC카드"], gov: ["인터넷등기소", "가족관계등록"]),
    "touchen": Used(bank: ["신한은행", "하나은행", "우리은행", "농협", "기업은행", "수협은행"], card: ["우리카드"], gov: ["홈택스", "위택스", "건강보험", "국민연금", "고용24", "인터넷등기소"]),
  ]
  /// 지울 자리. 자동 실행 설정까지
  public static func files(_ p: Prog, home: String) -> [String] { (table[p.id]?.files ?? []) + p.jobs.map { Find.real($0, home: home) } }
  static func there(_ f: String) -> Bool { var s = stat(); return lstat(f, &s) == 0 }
  /// 바로가기가 아니라 진짜 파일인가. 이름이 여럿인 파일(하드 링크)도 아니어야 한다
  public static func plain(_ f: String) -> Bool { var s = stat(); return lstat(f, &s) == 0 && s.st_mode & S_IFMT == S_IFREG && s.st_nlink == 1 }
  /// 적힌 자리가 정말 그 자리인가. 윗 폴더를 다른 데로 돌려 놓았으면 지우지 않는다
  public static func safe(_ f: String) -> Bool {
    let up = (f as NSString).deletingLastPathComponent
    guard f.hasPrefix("/"), !f.contains("/../"), !f.contains("//"), f.split(separator: "/").count >= 2, let r = realpath(up, nil) else { return false }
    defer { free(r) }; return String(cString: r) == up
  }
  /// 저장 공간(바이트)
  public static func size(_ p: Prog, home: String) -> Int {
    files(p, home: home).filter(there).reduce(0) { n, f in
      let k: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .isSymbolicLinkKey], u = URL(fileURLWithPath: f)
      var t = (try? u.resourceValues(forKeys: k)).map { $0.isSymbolicLink == true ? 0 : $0.totalFileAllocatedSize ?? 0 } ?? 0
      if let e = FileManager.default.enumerator(at: u, includingPropertiesForKeys: Array(k)) { for case let x as URL in e { t += (try? x.resourceValues(forKeys: k))?.totalFileAllocatedSize ?? 0 } }
      return n + t
    }
  }
  /// 사람이 넣은 공동인증서가 폴더 안에 있나. 있으면 지우지 않는다
  public static func mine(_ p: Prog, home: String) -> Bool {
    files(p, home: home).contains { f in
      guard let e = FileManager.default.enumerator(atPath: f) else { return false }
      for case let x as String in e { let n = (x as NSString).lastPathComponent.lowercased(); if ["signcert.der", "signpri.key", "kmcert.der", "kmpri.key"].contains(n) || n.hasSuffix(".pfx") || n.hasSuffix(".p12") { return true } }
      return false
    }
  }
  /// 지운다. 먼저 모두 bin으로 옮겨 보고, 하나라도 안 옮겨지면 제자리로 돌려놓고 그 자리를 알려 준다. 반만 지워지는 일이 없게 한다
  public static func erase(_ p: Prog, home: String, bin: String) -> [String] {
    let f = FileManager.default, d = bin + "/" + UUID().uuidString
    var bad: [String] = [], went: [(from: String, to: String)] = []
    guard (try? f.createDirectory(atPath: d, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])) != nil else { return [d] }
    chmod(bin, 0o700) // 지우는 사이에 다른 사람이 안을 바꿔치지 못하게 한다
    for (n, x) in files(p, home: home).enumerated() where there(x) {
      if safe(x), rename(x, "\(d)/\(n)") == 0 { went.append((x, "\(d)/\(n)")) } else { bad.append(x); break }
    }
    if !bad.isEmpty { for w in went.reversed() { rename(w.to, w.from) }; rmdir(d); return bad }
    unlock(d); try? f.removeItem(atPath: d)
    // 다른 프로그램과 같이 쓰던 윗 폴더는 비었을 때만 지운다
    for w in went {
      var up = (w.from as NSString).deletingLastPathComponent
      while ["/Applications/", S].contains(where: { up.hasPrefix($0) }), !up.hasPrefix(S + "Mozilla") { unlink(up + "/.DS_Store"); guard rmdir(up) == 0 else { break }; up = (up as NSString).deletingLastPathComponent }
    }
    return []
  }
  /// 잠긴 파일의 잠금을 푼다. 옮겨 놓은 것에만 쓴다
  public static func unlock(_ d: String) { lchflags(d, 0); if let e = FileManager.default.enumerator(atPath: d) { for case let x as String in e { lchflags(d + "/" + x, 0) } } }
}

/// 파일 내용만 새 파일로 옮긴다. FileManager.copyItem은 권한 목록(ACL)까지 옮겨서, 누구나 쓸 수 있게 해 둔 파일을 넘기면 관리자 자리에 그대로 앉는다
public enum Fresh {
  public static func copy(_ from: String, to: String) -> Bool {
    let r = open(from, O_RDONLY | O_NOFOLLOW | O_CLOEXEC); guard r >= 0 else { return false }; defer { close(r) }
    var s = stat(); guard fstat(r, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_size > 0, s.st_size < 64 << 20 else { return false }
    unlink(to); let w = open(to, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600); guard w >= 0 else { return false }; defer { close(w) }
    var b = [UInt8](repeating: 0, count: 1 << 16), n = 0
    while true { let k = read(r, &b, b.count); if k == 0 { break }; guard k > 0, write(w, b, k) == k else { unlink(to); return false }; n += k; if n >= 64 << 20 { unlink(to); return false } }
    return fsync(w) == 0
  }
}

/// 우리가 건드리지 않는 보안 프로그램. 맥에 등록된 네트워크와 보안 확장에서 읽는다(회사 VPN, 백신, 회사 보안)
public enum Others {
  public static func names(_ f: String = "/Library/SystemExtensions/db.plist") -> [String] {
    guard let d = FileManager.default.contents(atPath: f), let p = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any], let l = p["extensions"] as? [[String: Any]] else { return [] }
    var r: [String] = []
    for e in l where e["state"] as? String == "activated_enabled" {
      guard let c = e["categories"] as? [String], c.contains(where: { $0.hasSuffix("network_extension") || $0.hasSuffix("endpoint_security_extension") }), let o = e["originPath"] as? String, let i = o.range(of: ".app/") else { continue }
      let a = String(o[..<i.lowerBound]) + ".app"
      guard FileManager.default.fileExists(atPath: a) else { continue }
      let n = FileManager.default.displayName(atPath: a), s = n.hasSuffix(".app") ? String(n.dropLast(4)) : n
      if !r.contains(s) { r.append(s) }
    }
    return r.sorted()
  }
}
