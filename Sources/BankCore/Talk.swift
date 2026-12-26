import Foundation

public enum Name {
  public static let app = "com.seisalab.bank", helper = "com.seisalab.bank.helper", team = "GWY5AXTX2Z"
  public static let tool = "/Library/PrivilegedHelperTools/com.seisalab.bank.helper", plist = "/Library/LaunchDaemons/com.seisalab.bank.helper.plist"
  public static let dir = "/Library/Application Support/com.seisalab.bank"
  /// 도우미 판 번호. 도우미가 하는 일이 바뀌면 올린다
  public static let step = 5
  /// 이보다 옛 도우미에게는 스스로 바꾸라고 하지 않는다. 0.1.14까지는 파일 권한까지 옮겨서 위험하다. 맥 암호를 받아 새로 깐다
  public static let safe = 5
  /// 우리가 서명한 것만 서로 말할 수 있다
  public static func rule(_ id: String) -> String { "anchor apple generic and identifier \"\(id)\" and certificate leaf[subject.OU] = \"\(team)\"" }
}

/// 앱이 관리자 도우미에게 부탁하는 일. 프로그램은 Table에 있는 이름표로만 말할 수 있다
@objc public protocol Work {
  func hello(_ app: String, back: @escaping (Int) -> Void)
  func look(_ back: @escaping (Data) -> Void)
  func sleep(_ ids: [String], back: @escaping ([String]) -> Void)
  func wake(_ ids: [String], back: @escaping ([String]) -> Void)
  func tidy(_ id: String, back: @escaping (Bool) -> Void)
  /// 프로그램을 지운다. 답은 이름표마다 ok, cert(안에 공동인증서가 있음), fail
  func drop(_ ids: [String], back: @escaping (Data) -> Void)
  /// 표에 없지만 다룰 수 있을 만한 것. 은행 것인지는 앱이 인증서를 보고 가린다
  func others(_ back: @escaping (Data) -> Void)
  /// 쓰는 사람이 고른, 표에 없던 것을 받아들인다. 도우미가 스스로 다시 찾아본 것만 받는다
  func adopt(_ id: String, back: @escaping (Bool) -> Void)
  func renew(_ from: String, back: @escaping (Bool) -> Void)
  func leave(_ back: @escaping (Bool) -> Void)
}
