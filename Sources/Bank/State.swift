import BankCore
import Foundation

/// 창 한 줄
struct Row: Codable, Equatable, Identifiable {
  var id: String, name: String, what: String, on: Bool, keep: Bool, sure: Bool, since: Double?
  /// 껐다 켜 봤는데 다시 안 켜져서 켜 둔 것
  var bad = false
  /// 쓰는 메모리(꺼 두었으면 줄어든 만큼, MB), 저장 공간(MB), 켜진 때, 꺼 두기 전 마지막으로 켜져 있던 때
  var mem = 0, disk = 0, began: Double?, last: Double?
}
/// 메뉴 막대 쪽이 창에 알려 주는 것
struct Sight: Codable, Equatable {
  var rows: [Row] = [], left: [Row] = []
  /// 평소에 꺼 두는 중인가
  var going = false, busy = false, cutting = false, auto = true, login = false
  /// 지금 쓰는 메모리, 꺼 둬서 줄어든 메모리, 꺼 두면 줄어들 메모리(MB)
  var using = 0, less = 0, could = 0, note: String?, good: String?, others: [String] = [], version = "", updates = false, turn = 0
  /// 켜고 끈 기록, 켜고 끌 때 알려 줄까
  var runs: [Run] = [], tell = true
  /// 표에 없던 것 가운데 고른 것과 아직 물어볼 것, 껐다 켜 보기 몇 개 중 몇 번째
  var more: [New] = [], fresh: [New] = [], step = 0, steps = 0
  /// 업데이트를 마치려면 맥 암호가 있어야 하나
  var old = false
  /// 도우미가 꺼져 있나(시스템 설정에서 백그라운드 실행을 끔)
  var shut = false
  /// note는 안 된 일(빨간 글), good은 된 일, others는 건드리지 않는 보안 프로그램
  var on: [Row] { rows.filter { $0.on && !$0.keep } }
  /// 모두 켜기, 모두 끄기를 누를 수 있나
  /// 하나씩 껐다 켜 보는 동안에도 모두 켜기는 누를 수 있다
  func can(on: Bool) -> Bool { !(going && shut) && (!busy || on && step > 0) && (on ? going || rows.contains { !$0.on } : !going || !self.on.isEmpty) }
}
/// 창에서 누른 것
struct Ask: Codable { var what: String, id = "", on = false }

/// 줄마다 JSON 하나씩 읽는다
func lines(_ h: FileHandle, end: @escaping () -> Void = {}, _ got: @escaping (Data) -> Void) {
  var rest = Data()
  h.readabilityHandler = { h in
    let d = h.availableData
    if d.isEmpty { h.readabilityHandler = nil; end(); return }
    rest.append(d)
    while let i = rest.firstIndex(of: 10) { got(Data(rest[rest.startIndex..<i])); rest = Data(rest[(i + 1)...]) }
  }
}
func line<T: Encodable>(_ v: T) -> Data { ((try? JSONEncoder().encode(v)) ?? Data()) + [10] }
