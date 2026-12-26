import Foundation

/// 자동 실행 하나. sys면 맥 전체(관리자 권한), 아니면 로그인한 사람 것
/// proof는 실행 파일에 회사 서명이 없을 때 대신 볼, 같은 폴더의 서명된 앱(nProtect)
public struct Job: Codable, Equatable { public let sys: Bool, plist: String, label: String; public var proof: String? = nil }

/// 꺼 둔 동안 사이트의 연결을 받는 방법
public enum Way: String, Codable {
  /// 진짜가 *:포트를 연다. 우리가 127.0.0.1을 계속 잡고 127.0.0.2로 이어 준다
  case front
  /// 진짜가 127.0.0.1만 열고 사이트는 localhost로 부른다. ::1을 계속 잡고 127.0.0.1로 이어 준다
  case six
  /// 받은 연결은 쥔 채 자리만 비켜 주고, 진짜가 열면 이어 준다
  case hand
}
public struct Door: Codable, Equatable { public let port: Int, way: Way, moves: [Int]
  /// moves: 자리가 차 있으면 진짜가 옮겨 여는 포트
  public init(_ port: Int, _ way: Way, moves: [Int] = []) { self.port = port; self.way = way; self.moves = moves } }

public struct Prog { public let id, name, what, team: String, home: [String], jobs: [Job]; public var doors: [Door]
  /// 사이트를 열면 저절로 켜지는 것을 확인했나. 아니면 처음에는 늘 켜 둔다
  public let sure: Bool
}

/// 이름과 설명을 아는 것. 여기 없는 것은 New가 찾아서 쓰는 사람에게 물어본 뒤에만 다룬다(회사 VPN, 백신은 묻지도 않는다).
/// 자리(doors)는 이 맥에서 껐다 켜 보기 전에 쓰는 기본값이다. 해 보고 나면 배운 것을 쓴다(Learn)
/// 이름표, 회사 서명, 파일 자리 셋이 다 맞아야 같은 것으로 본다. 회사만 보면 안랩 V3까지 끌 수 있다.
public enum Table {
  static let A = "/Library/LaunchAgents/", D = "/Library/LaunchDaemons/"
  /// 쓰는 사람이 꺼 두겠다고 고른, 표에 없던 것
  public static var more: [Prog] { get { lock.lock(); defer { lock.unlock() }; return extra } set { lock.lock(); extra = newValue; lock.unlock() } }
  private static let lock = NSLock(); private static var extra: [Prog] = []
  public static var all: [Prog] { known + more }
  #if TRY
  /// 시험판만: 이 파일에 적힌 이름표를 모르는 척한다. 처음 보는 프로그램을 찾는 시험(test/in/new.sh)
  public static let known: [Prog] = { let h = (try? String(contentsOfFile: "/Users/Shared/bank-hide", encoding: .utf8)) ?? ""; return full.filter { !h.contains($0.id) } }()
  #else
  public static var known: [Prog] { full }
  #endif
  static let full: [Prog] = [
    Prog(id: "astx", name: "AhnLab Safe Transaction", what: "방화벽", team: "G99MLRF664", home: ["/Applications/AhnLab/ASTx/", "/private/tmp/astxd", "/tmp/astxd"],
      jobs: [Job(sys: true, plist: D + "com.ahnlab.astxd.plist", label: "com.astx.firewall.Daemon"), Job(sys: false, plist: A + "com.ahnlab.astxagent.plist", label: "com.astx.firewall.Agent")],
      doors: [Door(55920, .front, moves: [55921, 55922])], sure: true),
    Prog(id: "inisafe", name: "INISAFE CrossWeb EX", what: "인증서 로그인", team: "BN4D26VM76", home: ["/Applications/CrossWebEX/"],
      jobs: [Job(sys: false, plist: A + "com.initech.INISAFECrossWebEXSvc.plist", label: "com.initech.INISAFECrossWebEXSvc")],
      doors: [Door(4441, .six, moves: [4442, 4443, 4444, 4445])], sure: true),
    Prog(id: "ipinside", name: "IPinside", what: "접속한 컴퓨터 정보 수집", team: "BQNTQCRV77", home: ["/Applications/IPinside.app/"],
      jobs: [Job(sys: true, plist: D + "com.interezen.nwsdaemon.plist", label: "com.interezen.nwsdaemon")],
      doors: [Door(21300, .front), Door(21400, .front)], sure: true), // 21400은 3.0.0.21부터 연다(우리은행, 부산은행, 하나카드)
    Prog(id: "anysign", name: "AnySign4PC", what: "인증서 로그인", team: "5R777FVMKA", home: ["/Applications/SoftForum/"],
      jobs: [Job(sys: true, plist: D + "com.softforum.anysign.plist", label: "com.softforum.anysign")],
      doors: [Door(31027, .six), Door(31026, .hand)], sure: true),
    Prog(id: "veraport", name: "Veraport", what: "보안 프로그램 설치 도우미", team: "C86MGS2A3T", home: ["/Applications/Veraport/"],
      jobs: [Job(sys: false, plist: A + "com.wizvera.veraport.plist", label: "com.wizvera.veraport")],
      doors: [Door(16105, .hand), Door(16115, .hand)], sure: true),
    Prog(id: "delfino", name: "Delfino", what: "인증서 로그인", team: "C86MGS2A3T", home: ["/Applications/Delfino/"],
      jobs: [Job(sys: false, plist: A + "com.wizvera.delfino.plist", label: "com.wizvera.delfino")],
      doors: [Door(16107, .hand), Door(16117, .hand)], sure: true),
    Prog(id: "crossex", name: "CrossEX", what: "키보드 보안을 브라우저와 연결", team: "W77CBPNBYQ", home: ["/Library/Application Support/iniLINE/CrossEX/"],
      jobs: [Job(sys: false, plist: "~/Library/LaunchAgents/kr.co.iniline.crossex-service.plist", label: "kr.co.iniline.crossex-service")],
      doors: [Door(34581, .front, moves: [34582, 34583, 34584, 34585])], sure: true),
    Prog(id: "magicline", name: "MagicLine4NX", what: "인증서 로그인", team: "PVRBEFNNC6", home: ["/Applications/MagicLine4NX/"],
      jobs: [Job(sys: false, plist: A + "com.dreamsecurity.MagicLine4NX.plist", label: "com.dreamsecurity.MagicLine4NX")],
      doors: [Door(42235, .hand)], sure: false),
    Prog(id: "unisign", name: "UniSign", what: "인증서 로그인", team: "LTPC88ZFE8", home: ["/Applications/UniSignCRSV3/"],
      jobs: [Job(sys: false, plist: A + "com.unicrslocalserver.agent.plist", label: "com.unicrslocalserver.agent")],
      doors: [Door(15018, .hand)], sure: false),
    Prog(id: "nprotect", name: "nProtect Online Security", what: "키보드 보안과 방화벽", team: "R2PBZJ465V", home: ["/Applications/nProtect/nProtect Online Security V1/"],
      jobs: [Job(sys: true, plist: D + "com.nprotect.nosintgdmn.plist", label: "com.nprotect.nosintgdmn", proof: "/Applications/nProtect/nProtect Online Security V1/NOS/nosmain.app"), Job(sys: false, plist: A + "com.nprotect.nosmsgbox.plist", label: "com.nprotect.nosmsgbox")],
      doors: [], sure: false),
    Prog(id: "touchen", name: "TouchEn nxKey", what: "키보드 보안", team: "9TKT2BJHQF", home: ["/Library/Application Support/raonsecure/TouchEn nxKey/"],
      jobs: [Job(sys: true, plist: D + "com.raon.touchen.nxkey.plist", label: "com.raon.touchen.nxkey"), Job(sys: false, plist: A + "com.raon.agent.touchen.nxkey.plist", label: "com.raon.agent.touchen.nxkey"), Job(sys: false, plist: A + "com.raon.touchen.UserAgent.plist", label: "com.raon.touchen.UserAgent")],
      doors: [], sure: false),
  ]
  public static func by(_ id: String) -> Prog? { all.first { $0.id == id } }
}
