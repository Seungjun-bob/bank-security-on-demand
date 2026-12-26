import XCTest
@testable import BankCore

final class WarmTests: XCTestCase {
  private func prog(_ h: String) -> Prog { Prog(id: "new:a/b", name: "", what: "", team: "", home: [h], jobs: [], doors: [], sure: true) }
  func testCut() {
    let l = [Warm.Part(file: "a", size: 1, runs: [0, 3, 10, 4]), Warm.Part(file: "b", size: 1, runs: [5, 9])]
    XCTAssertEqual(Warm.cut(l, pages: 100), l)
    XCTAssertEqual(Warm.cut(l, pages: 5), [Warm.Part(file: "a", size: 1, runs: [0, 3, 10, 2])])
    XCTAssertEqual(Warm.cut(l, pages: 8), [l[0], Warm.Part(file: "b", size: 1, runs: [5, 1])])
  }
  func testMerge() { // 겹치는 부분은 한 번만 읽는다. 크기가 다르면 파일이 바뀐 것이라 뒤의 것은 버린다
    let a = Warm.Part(file: "a", size: 9, runs: [0, 3, 10, 4]), b = Warm.Part(file: "a", size: 9, runs: [2, 3, 14, 1, -5, 2, 30, 0]), c = Warm.Part(file: "b", size: 1, runs: [1, 1]), d = Warm.Part(file: "a", size: 8, runs: [50, 5])
    XCTAssertEqual(Warm.merge([a, c, b, d]), [Warm.Part(file: "a", size: 9, runs: [0, 5, 10, 5]), c]); XCTAssertEqual(Warm.merge([]), [])
    XCTAssertEqual(Warm.merge([a, b], least: 2), [Warm.Part(file: "a", size: 9, runs: [2, 1])]) // 둘 다 쓰는 것은 2뿐
  }
  func testCore() { // 많으면 같이 쓰는 부분만 남긴다. 자기 파일은 남긴다
    let f = Warm.shared[0] + "x86_64", o = Warm.Part(file: "/Applications/B/b", size: 9, runs: [0, 2])
    let l = [Warm.Part(file: f, size: 9, runs: [0, 10]), Warm.Part(file: f, size: 9, runs: [5, 10]), o]
    XCTAssertEqual(Warm.core(l, programs: 2, pages: 100), [o, Warm.Part(file: f, size: 9, runs: [0, 15])])
    XCTAssertEqual(Warm.core(l, programs: 2, pages: 8), [o, Warm.Part(file: f, size: 9, runs: [5, 5])])
    XCTAssertEqual(Warm.core(l, programs: 2, pages: 4), [o, Warm.Part(file: f, size: 9, runs: [5, 2])])
    XCTAssertEqual(Warm.core([], programs: 0, pages: 4), [])
  }
  func testOnlyOurFiles() { // 적어 둔 파일을 누가 고쳐도 다른 폴더는 읽지 않는다
    let p = prog("/Applications/Bank/")
    XCTAssertTrue(Warm.ok("/Applications/Bank/x", p)); XCTAssertTrue(Warm.ok(Warm.shared[0] + "aot_shared_cache.0", p))
    XCTAssertFalse(Warm.ok(NSHomeDirectory() + "/Documents/x", p)); XCTAssertFalse(Warm.ok("/Applications/Bank/../../etc/hosts", p)); XCTAssertFalse(Warm.ok("/Applications/Bank2/x", p))
  }
  func testHereAndLoad() throws {
    let d = NSTemporaryDirectory() + "warm-\(getpid())/"; try FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(atPath: d) }
    let f = d + "x", pg = Int(getpagesize()); try Data(repeating: 7, count: pg * 5 + 10).write(to: URL(fileURLWithPath: f)); _ = try Data(contentsOf: URL(fileURLWithPath: f))
    let x = try XCTUnwrap(Warm.here(f)); XCTAssertEqual(x.runs, [0, 6]); XCTAssertEqual(x.size, Int64(pg * 5 + 10))
    symlink(f, d + "link"); XCTAssertNil(Warm.here(d + "link")); mkfifo(d + "pipe", 0o600); XCTAssertNil(Warm.here(d + "pipe")); XCTAssertNil(Warm.here(d + "없음"))
    let p = prog(d), s = Warm.Sheet(stamp: Warm.stamp(p, home: ""), page: Int32(pg), parts: [x, Warm.Part(file: "/etc/hosts", size: 1, runs: [0, 1]), Warm.Part(file: d + "pipe", size: 1, runs: [0, 1]), Warm.Part(file: f, size: x.size, runs: [-3, 9, 0, -1])])
    let e = PropertyListEncoder(); e.outputFormat = .binary; try e.encode(s).write(to: URL(fileURLWithPath: Warm.file(p, d))); XCTAssertEqual(Warm.file(p, d), d + "/new-a-b.warm")
    XCTAssertTrue(Warm.has(p, home: "", dir: d)); XCTAssertEqual(Warm.load([p], home: "", dir: d), 0) // 1MB가 안 된다
    try Data("깨진 파일".utf8).write(to: URL(fileURLWithPath: Warm.file(p, d))); XCTAssertFalse(Warm.has(p, home: "", dir: d)); XCTAssertEqual(Warm.load([p], home: "", dir: d), 0)
  }
}
