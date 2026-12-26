import Foundation

/// 프로그램 하나가 켜졌다 꺼진 기록. 어느 사이트였는지는 알 수 없고 적지도 않는다
public struct Run: Codable, Equatable, Identifiable {
  public let id: String, on: Double; public var off: Double?
  public init(_ id: String, on: Double, off: Double? = nil) { self.id = id; self.on = on; self.off = off }
}
/// 켜고 끈 기록. 새것이 앞에 온다
public struct Runs: Equatable {
  public private(set) var all: [Run]
  public init(_ l: [Run] = []) { all = l }
  /// 맥을 다시 시동했으면 그때 꺼진 것이다
  public mutating func boot(_ t: Double) { for i in all.indices where all[i].off == nil && all[i].on < t { all[i].off = t } }
  /// 지금 모습에 맞춘다. now는 지금, start는 그 프로그램이 켜진 때. 바뀐 것이 있으면 true
  public mutating func see(_ id: String, _ on: Bool, start: Double?, now: Double) -> Bool {
    let i = all.firstIndex { $0.id == id }, open = i.map { all[$0].off == nil } ?? false
    if on == open { return false }
    if on {
      // 막 켜는 중이면 start가 지난번 것일 수 있다
      let past = i.flatMap { all[$0].off } ?? 0, t = start.flatMap { $0 > past && $0 <= now ? $0 : nil } ?? now
      all.insert(Run(id, on: t), at: all.firstIndex { $0.on <= t } ?? all.count)
      if all.count > 200 { all.removeLast(all.count - 200) }
    } else { all[i!].off = max(now, all[i!].on) }
    return true
  }
}
