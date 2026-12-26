import Foundation

/// 꺼 둔 지 오래된 프로그램은 켜는 데 몇 초씩 걸린다. 맥이 그 파일들을 기억에서 치워서, 쓸 때마다 조금씩 찾아 읽기 때문이다. 그사이에 사이트가 포기한다(신한은행은 5초).
/// 한 번 켜졌을 때 어느 파일의 어느 부분이 기억에 올라와 있는지 적어 두었다가, 다음에 켤 때 그 부분을 한꺼번에 읽는다.
/// 인텔용 프로그램이 같이 쓰는 맥의 공용 파일이 대부분이다. 읽기만 하고 붙잡아 두지 않아서, 맥이 필요하면 언제든 치운다
public enum Warm {
  /// runs는 (몇 번째 쪽부터, 몇 쪽)을 이어 적은 것
  struct Part: Codable, Equatable { let file: String, size: Int64, runs: [Int32] }
  struct Sheet: Codable, Equatable { let stamp: String, page: Int32; var parts: [Part] }

  /// 인텔용 프로그램을 돌릴 때 쓰는 맥의 공용 파일이 있는 곳. 맥 판마다 다르다
  static let shared = ["/System/Volumes/Preboot/Cryptexes/Rosetta/System/Library/dyld/", "/System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld/", "/System/Library/dyld/"]
  static func common() -> [String] {
    for d in shared { let l = ((try? FileManager.default.contentsOfDirectory(atPath: d)) ?? []).filter { $0.contains("x86_64") || $0.hasPrefix("aot_shared_cache") }.sorted(); if !l.isEmpty { return l.map { d + $0 } } }
    return []
  }
  static func own(_ p: Prog) -> [String] {
    var r: [String] = []
    for h in p.home where h.hasPrefix("/Applications/") || h.hasPrefix("/Library/") {
      guard let e = FileManager.default.enumerator(at: URL(fileURLWithPath: h), includingPropertiesForKeys: [.isRegularFileKey]) else { continue }
      for case let u as URL in e { if r.count >= 3000 { break }; if (try? u.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true { r.append(u.path) } }
    }
    return r.sorted()
  }
  /// 맥 판이나 프로그램 판이 바뀌면 처음부터 다시 적는다
  static func stamp(_ p: Prog, home: String) -> String { ProcessInfo.processInfo.operatingSystemVersionString + "\n" + Find.stamp(p, home: home) }
  static func file(_ p: Prog, _ dir: String) -> String { dir + "/" + p.id.map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined() + ".warm" }
  static func read(_ p: Prog, home: String, _ dir: String) -> Sheet? {
    guard let d = FileManager.default.contents(atPath: file(p, dir)), let s = try? PropertyListDecoder().decode(Sheet.self, from: d), s.stamp == stamp(p, home: home), s.page == Int32(getpagesize()) else { return nil }
    return s
  }
  public static func has(_ p: Prog, home: String, dir: String) -> Bool { read(p, home: home, dir) != nil }

  /// 지금 기억에 올라와 있는 쪽
  static func here(_ f: String) -> Part? {
    let d = open(f, O_RDONLY | O_NOFOLLOW | O_NONBLOCK); guard d >= 0 else { return nil }; defer { close(d) }
    var s = stat(); guard fstat(d, &s) == 0, s.st_mode & S_IFMT == S_IFREG, s.st_size > 0, let m = mmap(nil, Int(s.st_size), PROT_READ, MAP_SHARED, d, 0), m != MAP_FAILED else { return nil }
    defer { munmap(m, Int(s.st_size)) }
    let pg = Int(getpagesize()), n = (Int(s.st_size) + pg - 1) / pg, step = 65536; var runs: [Int32] = [], from = -1, v = [CChar](repeating: 0, count: step)
    for a in stride(from: 0, to: n, by: step) {
      let k = min(step, n - a); guard mincore(m + a * pg, k * pg, &v) == 0 else { return nil }
      for i in 0..<k { let on = Int32(v[i]) & MINCORE_INCORE != 0; if on, from < 0 { from = a + i } else if !on, from >= 0 { runs += [Int32(from), Int32(a + i - from)]; from = -1 } }
    }
    if from >= 0 { runs += [Int32(from), Int32(n - from)] }
    return runs.isEmpty ? nil : Part(file: f, size: Int64(s.st_size), runs: runs)
  }
  /// 너무 많이 읽지 않게 자른다. 앞에 있는 것이 먼저다
  static func cut(_ l: [Part], pages: Int) -> [Part] {
    var left = pages, r: [Part] = []
    for p in l where left > 0 {
      var runs: [Int32] = []
      for i in stride(from: 0, to: p.runs.count - 1, by: 2) where left > 0 { let n = min(Int(p.runs[i + 1]), left); runs += [p.runs[i], Int32(n)]; left -= n }
      r.append(Part(file: p.file, size: p.size, runs: runs))
    }
    return r
  }
  /// 한 번에 읽을 가장 많은 쪽 수. 맥 메모리의 16분의 1까지
  static var most: Int { min(512 << 20, Int(ProcessInfo.processInfo.physicalMemory / 16)) / Int(getpagesize()) }
  /// 막 켜져서 다 자리 잡은 뒤에 부른다. 적은 크기(MB)를 돌려준다. 0.3초쯤 걸린다
  @discardableResult public static func save(_ p: Prog, home: String, dir: String) -> Int {
    let l = Proc.of(p); guard !l.isEmpty else { return 0 }
    let pg = Int(getpagesize())
    let parts = cut((own(p) + (l.contains { Proc.intel($0.pid) } ? common() : [])).compactMap(here), pages: most)
    let e = PropertyListEncoder(); e.outputFormat = .binary
    guard !parts.isEmpty, let d = try? e.encode(Sheet(stamp: stamp(p, home: home), page: Int32(pg), parts: parts)) else { return 0 }
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    try? d.write(to: URL(fileURLWithPath: file(p, dir)), options: .atomic)
    return count(parts) * pg >> 20
  }
  /// 여러 프로그램 것을 파일마다 하나로 모은다. least개 이상이 쓰는 부분만 남긴다
  static func merge(_ l: [Part], least: Int = 1) -> [Part] {
    var order: [String] = [], all: [String: (Int64, [(Int, Int)])] = [:]
    for p in l {
      if let o = all[p.file], o.0 != p.size { continue }
      if all[p.file] == nil { order.append(p.file); all[p.file] = (p.size, []) }
      for i in stride(from: 0, to: p.runs.count - 1, by: 2) where p.runs[i] >= 0 && p.runs[i + 1] > 0 { let a = Int(p.runs[i]); all[p.file]!.1 += [(a, 1), (a + Int(p.runs[i + 1]), -1)] }
    }
    return order.compactMap { f in
      var r: [Int32] = [], n = 0, from = -1
      for (at, d) in all[f]!.1.sorted(by: { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 > $1.1 }) { n += d; if n >= least, from < 0 { from = at } else if n < least, from >= 0 { if at > from { r += [Int32(from), Int32(at - from)] }; from = -1 } }
      return r.isEmpty ? nil : Part(file: f, size: all[f]!.0, runs: r)
    }
  }
  static func count(_ l: [Part]) -> Int { l.reduce(0) { n, x in n + stride(from: 1, to: x.runs.count, by: 2).reduce(0) { $0 + Int(x.runs[$1]) } } }
  /// 읽을 것이 너무 많으면, 자기 파일은 두고 맥의 공용 파일은 여러 프로그램이 같이 쓰는 부분만 남긴다
  static func core(_ l: [Part], programs: Int, pages: Int) -> [Part] {
    let mine = merge(l.filter { p in !shared.contains { p.file.hasPrefix($0) } }), rest = l.filter { p in shared.contains { p.file.hasPrefix($0) } }, left = max(0, pages - count(mine))
    for k in 1...max(1, programs) { let m = merge(rest, least: k); if count(m) <= left { return cut(mine + m, pages: pages) } }
    return cut(mine + merge(rest, least: max(1, programs)), pages: pages)
  }
  /// 적어 둔 부분 가운데 기억에 없는 것만 한꺼번에 읽는다. 읽은 크기(MB)를 돌려준다. ways는 줄기 수
  @discardableResult public static func load(_ l: [Prog], home: String, dir: String, ways: Int = 8) -> Int {
    let pg = Int(getpagesize()), chunk = 32, limit = l.count > 1 ? min(512 << 20, max(256 << 20, Int(ProcessInfo.processInfo.physicalMemory / 32))) / pg : most
    let parts = core(l.flatMap { p in (read(p, home: home, dir)?.parts ?? []).filter { ok($0.file, p) } }, programs: l.count, pages: limit)
    var jobs: [(Int32, Int, Int)] = [], used: [Int32] = []; defer { used.forEach { close($0) } }
    for x in parts {
      let d = open(x.file, O_RDONLY | O_NOFOLLOW | O_NONBLOCK); guard d >= 0 else { continue }; used.append(d)
      var t = stat(); guard fstat(d, &t) == 0, t.st_mode & S_IFMT == S_IFREG, Int64(t.st_size) == x.size, x.size > 0, let m = mmap(nil, Int(x.size), PROT_READ, MAP_SHARED, d, 0), m != MAP_FAILED else { continue }
      defer { munmap(m, Int(x.size)) }
      let end = (Int(x.size) + pg - 1) / pg; var v = [CChar](repeating: 0, count: chunk)
      for i in stride(from: 0, to: x.runs.count - 1, by: 2) {
        var a = Int(x.runs[i]), n = min(Int(x.runs[i + 1]), end - a)
        while n > 0 { let k = min(chunk, n); if mincore(m + a * pg, k * pg, &v) != 0 || v[0..<k].contains(where: { Int32($0) & MINCORE_INCORE == 0 }) { jobs.append((d, a, k)) }; a += k; n -= k }
      }
    }
    guard !jobs.isEmpty else { return 0 }
    let lock = NSLock(); var at = 0, sum = 0
    DispatchQueue.concurrentPerform(iterations: ways) { _ in
      let size = chunk * pg; guard let b = mmap(nil, size, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0), b != MAP_FAILED else { return }; defer { munmap(b, size) }
      while true {
        lock.lock(); let i = at; at += 1; lock.unlock(); guard i < jobs.count else { return }
        let r = pread(jobs[i].0, b, jobs[i].2 * pg, off_t(jobs[i].1 * pg)); if r > 0 { lock.lock(); sum += r; lock.unlock() }
      }
    }
    return sum >> 20
  }
  /// 적어 둔 파일을 누가 고쳐 놓아도 엉뚱한 파일은 읽지 않는다
  static func ok(_ f: String, _ p: Prog) -> Bool { !f.contains("/../") && (shared + p.home).contains { f.hasPrefix($0) } }
}
