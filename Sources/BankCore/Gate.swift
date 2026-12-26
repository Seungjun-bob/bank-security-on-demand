import Foundation

/// 맥이 깨어 있던 시간(초)
public enum Awake { public static var now: Double { ProcessInfo.processInfo.systemUptime } }

/// 이 맥 안의 자리(소켓). 내용은 보지 않고 그대로 넘긴다.
enum Net {
  static func addr4(_ ip: String, _ port: Int) -> sockaddr_in { var a = sockaddr_in(); a.sin_len = 16; a.sin_family = sa_family_t(AF_INET); a.sin_port = in_port_t(port).bigEndian; a.sin_addr.s_addr = inet_addr(ip); return a }
  static func set(_ s: Int32, _ k: Int32, _ v: Int32 = 1) { var y = v; setsockopt(s, SOL_SOCKET, k, &y, 4) }
  static func listen(_ port: Int, six: Bool) -> Int32? {
    let s = socket(six ? AF_INET6 : AF_INET, SOCK_STREAM, 0)
    guard s >= 0 else { return nil }
    set(s, SO_REUSEADDR); set(s, SO_NOSIGPIPE); _ = fcntl(s, F_SETFD, FD_CLOEXEC); _ = fcntl(s, F_SETFL, O_NONBLOCK)
    let r: Int32
    if six {
      var y: Int32 = 1; setsockopt(s, IPPROTO_IPV6, IPV6_V6ONLY, &y, 4)
      var a = sockaddr_in6(); a.sin6_len = 28; a.sin6_family = sa_family_t(AF_INET6); a.sin6_port = in_port_t(port).bigEndian; a.sin6_addr = in6addr_loopback
      r = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, 28) } }
    } else {
      var a = addr4("127.0.0.1", port)
      r = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, 16) } }
    }
    guard r == 0, Darwin.listen(s, 128) == 0 else { close(s); return nil }
    return s
  }
  /// 다른 프로그램이 안 쓰는 자리인가. 진짜 프로그램처럼 *로 잡아 본다
  static func free(_ port: Int) -> Bool {
    let s = socket(AF_INET, SOCK_STREAM, 0); guard s >= 0 else { return true }; defer { close(s) }
    var a = addr4("0.0.0.0", port)
    return withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, 16) } } == 0
  }
  /// 이 맥에 있는 주소인가
  static func here(_ ip: String) -> Bool {
    let s = socket(AF_INET, SOCK_STREAM, 0); guard s >= 0 else { return true }; defer { close(s) }
    var a = addr4(ip, 0)
    return withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, 16) } } == 0
  }
  /// 보내는 주소는 늘 127.0.0.1로 한다. 다른 주소면 IPinside가 끊는다
  static func dial(_ ip: String, _ port: Int) -> Int32? {
    let s = socket(AF_INET, SOCK_STREAM, 0)
    guard s >= 0 else { return nil }
    set(s, SO_NOSIGPIPE); _ = fcntl(s, F_SETFD, FD_CLOEXEC)
    var me = addr4("127.0.0.1", 0), to = addr4(ip, port)
    // 이 맥 안이라 바로 이어진다. 보조 주소(127.0.0.2)가 없으면 한없이 기다리므로 0.3초에서 그만둔다
    _ = fcntl(s, F_SETFL, O_NONBLOCK)
    var ok = withUnsafePointer(to: &me) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, 16) } } == 0
    if ok, withUnsafePointer(to: &to, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, 16) } }) != 0 {
      var w = pollfd(fd: s, events: Int16(POLLOUT), revents: 0), e: Int32 = 0, n = socklen_t(4)
      ok = errno == EINPROGRESS && poll(&w, 1, 300) == 1 && getsockopt(s, SOL_SOCKET, SO_ERROR, &e, &n) == 0 && e == 0
    }
    if !ok { close(s); return nil }
    return s
  }
  static func cut(_ s: Int32) { var l = linger(l_onoff: 1, l_linger: 0); setsockopt(s, SOL_SOCKET, SO_LINGER, &l, socklen_t(MemoryLayout<linger>.size)); close(s) }
}

/// 두 연결을 이어 붙인다
final class Pipe2 {
  static let q = DispatchQueue(label: "bank.pipe", attributes: .concurrent)
  private let lock = NSLock(); private var left = 2
  /// 진짜가 먼저 끊었나. 그러면 맺음말을 보내지 않고 바로 놓는다. 보내면 진짜가 열던 자리에 30초쯤 흔적이 남아서, 껐다 바로 켤 때 안랩이 그 자리를 못 연다.
  /// 둘이 같이 끊어도 흔적이 남는다. 그래서 브라우저가 끊으면 진짜가 스스로 끊을 틈을 조금 준 다음에 우리가 끊는다
  private var bye = false
  /// a는 브라우저, b2는 진짜 프로그램
  init(_ a: Int32, _ b2: Int32, moved: @escaping () -> Void, end: @escaping () -> Void) {
    for s in [a, b2] { _ = fcntl(s, F_SETFL, fcntl(s, F_GETFL) & ~O_NONBLOCK) }
    for (f, t) in [(a, b2), (b2, a)] {
      let s = DispatchSource.makeReadSource(fileDescriptor: f, queue: DispatchQueue(label: "bank.way", target: Pipe2.q))
      s.setEventHandler { [self] in
        withUnsafeTemporaryAllocation(byteCount: 16384, alignment: 16) { b in
          let n = read(f, b.baseAddress, b.count)
          var at = 0
          while n > 0, at < n { let k = write(t, b.baseAddress! + at, n - at); if k <= 0 { break }; at += k }
          if n <= 0 || at < n {
            if n > 0 { shutdown(f, SHUT_RD) }
            if f == b2 { lock.lock(); if n <= 0 { bye = true }; lock.unlock(); shutdown(a, SHUT_WR) } else {
              let k = self, late = { (s: Double, how: Int32) in DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + s) { k.lock.lock(); if k.left > 0, !k.bye { shutdown(b2, how) }; k.lock.unlock() } }
              late(0.15, SHUT_WR); late(3, SHUT_RDWR) // 브라우저가 끊었는데 진짜가 안 끊는 것이 있다. 3초 뒤에는 우리가 끊는다
            }
            s.cancel()
          } else { moved() }
        }
      }
      s.setCancelHandler { [self] in
        lock.lock(); left -= 1; let z = left == 0; if z { close(a); if bye { Net.cut(b2) } else { close(b2) } }; lock.unlock()
        if z { end() }
      }
      s.resume()
    }
  }
}

/// 프로그램 하나를 꺼 둔 동안 그 자리를 지킨다. 연결이 오면 진짜를 켜고 이어 준다.
public final class Gate {
  public enum State { case off, rest, waking, awake, leaving }
  public let prog: Prog
  public private(set) var state = State.off
  /// 마지막으로 무엇이든 오간 때(Awake.now). 맥이 잠든 시간은 세지 않는다. 세면 은행 탭을 둔 채 맥을 덮었다 열 때마다 껐다 켠다
  public private(set) var last = -1e9
  public private(set) var live = 0
  /// 진짜를 켜 달라고 부탁한다(관리자 도우미). 끝나면 됐는지 알려 준다
  let wake: (Prog, @escaping (Bool) -> Void) -> Void
  let changed: (Gate, State) -> Void
  /// 1분 동안 자리를 못 잡았을 때 부른다. 꺼 두면 사이트를 열어도 켤 수 없으니 켜 두어야 한다
  public var stuck: () -> Void = {}
  /// 켰는데 20초가 지나도 자리를 하나도 안 열었을 때 부른다. 멈춘 것이라 껐다 켜야 한다
  public var dead: () -> Void = {}
  /// 이어 줄 때 쓰는 보조 주소(127.0.0.2)가 사라졌을 때 부른다
  public var bare: () -> Void = {}
  public let q: DispatchQueue
  private var ears: [String: (DispatchSourceRead, Way)] = [:], wait: [(Int32, Door)] = [], to: [Int: (String, Int)] = [:], turn = 0
  /// 옮겨 갈 자리가 다 차서 진짜에게 내준 자리. 진짜가 열 때까지 다시 잡지 않는다
  private var lent = Set<Int>()
  /// 켜기 전부터 다른 프로그램이 듣고 있던 옆 자리. 진짜로 잘못 알고 이어 주지 않는다
  private var other = Set<Int>()
  /// 켜 봤더니 진짜가 안 여는 자리(예전 판). 꺼 둘 때까지 놓아 둔다. 붙잡고 있으면 사이트가 답을 기다리느라 멈춘다
  private var none = Set<Int>()
  /// 시험할 때 127.0.0.2가 없는 곳에서 다른 주소를 쓴다
  public var back = "127.0.0.2"
  /// 0.25초마다 몇 번까지 다시 잡아 보나
  var tries = 240
  /// 하나는 열었는데 다른 자리를 안 열 때 0.05초마다 몇 번까지 기다리나
  var late = 40
  /// 진짜가 열 때까지 0.05초마다 몇 번까지 기다리나
  var most = 400

  public init(_ p: Prog, q: DispatchQueue, wake: @escaping (Prog, @escaping (Bool) -> Void) -> Void, changed: @escaping (Gate, State) -> Void) { prog = p; self.q = q; self.wake = wake; self.changed = changed }

  private func go(_ s: State) { guard s != state else { return }; state = s; changed(self, s) }

  /// 진짜가 꺼진 뒤 부른다. 자리가 아직 안 비었으면 잠깐 뒤에 다시 잡는다
  /// 끄는 사이에 온 연결이 있으면 바로 다시 켠다
  public func rest() { turn += 1; to = [:]; lent = []; other = []; none = []; go(.rest); hold(turn, 0); if !wait.isEmpty { start() } }
  /// 이제 진짜를 끈다. 그동안 오는 연결은 붙잡아 둔다
  public func leave() { turn += 1; to = [:]; go(.leaving) }
  /// 진짜가 이미 켜져 있을 때. 끊지 않는 자리만 잡아 두고 이어 준다
  public func on() { turn += 1; go(.awake); last = Awake.now; find(turn) }
  public func stop() { turn += 1; for (_, e) in ears { e.0.cancel() }; ears = [:]; for (s, _) in wait { Net.cut(s) }; wait = []; go(.off) }
  /// 진짜가 연 자리를 찾았나
  public var found: Bool { !to.isEmpty }
  /// 지키고 있는 자리 수. 다 못 잡았으면 켜 두는 편이 낫다
  public var held: Bool { prog.doors.allSatisfy { d in ears[key(d.port, d.way == .six)] != nil } }

  private func key(_ p: Int, _ six: Bool) -> String { "\(p)\(six ? "s" : "")" }
  private func hold(_ t: Int, _ n: Int) {
    guard t == turn, state == .rest else { return }
    var miss = false
    for d in prog.doors {
      if d.way == .six, !ear(d, six: true) { miss = true }
      if !ear(d, six: false) { miss = true }
    }
    if miss, n < tries { q.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.hold(t, n + 1) } } else if miss { stuck() }
  }
  private func ear(_ d: Door, six: Bool) -> Bool {
    let k = key(d.port, six)
    if ears[k] != nil { return true }
    guard let s = Net.listen(d.port, six: six) else { return false }
    let e = DispatchSource.makeReadSource(fileDescriptor: s, queue: q)
    // six로 부르는 자리라도 127.0.0.1로 오는 연결은 자리를 비켜 줘야 진짜가 연다
    let way: Way = d.way == .six && !six ? .hand : d.way
    e.setEventHandler { [weak self] in while true { let c = accept(s, nil, nil); if c < 0 { return }; Net.set(c, SO_NOSIGPIPE); _ = fcntl(c, F_SETFD, FD_CLOEXEC); self?.came(c, d) ?? { close(c) }() } }
    e.setCancelHandler { close(s) }
    e.resume()
    ears[k] = (e, way)
    return true
  }
  private func came(_ c: Int32, _ d: Door) {
    last = Awake.now
    if state == .awake, let t = to[d.port] { join(c, t, d); return } else { wait.append((c, d)) }
    if state == .awake { find(turn) } else if state == .rest { start() }
  }
  private func start() {
    turn += 1
    let t = turn
    go(.waking)
    // 거의 같이 온 연결까지 받은 다음, 비켜 줘야 하는 자리를 닫는다. 계속 잡아도 되는 자리는 그대로 둔다
    q.asyncAfter(deadline: .now() + 0.04) { [weak self] in
      guard let self, t == self.turn else { return }
      for (k, e) in self.ears where e.1 == .hand { e.0.cancel(); self.ears[k] = nil }
      // 꺼 둔 사이에 새로 깔려서 진짜가 벌써 옆 자리에 떠 있을 수 있다. 그것은 빼고 적는다
      let moves = self.prog.doors.flatMap(\.moves), own = moves.isEmpty ? [] : Set(Proc.of(self.prog).flatMap { Proc.ears($0.pid).map(\.port) })
      for p in moves where !own.contains(p) { if let s = Net.dial("127.0.0.1", p) { close(s); self.other.insert(p) } }
      // 안랩은 우리가 지키는 자리 대신 옆 자리에 연다. 옆 자리를 다른 프로그램이 다 쓰고 있으면 비켜 준다. 남은 연결이 있어도 못 열어서 지금 온 것은 끊고, 다시 물어볼 때 이어진다
      for d in self.prog.doors where d.way == .front && !d.moves.isEmpty && !d.moves.contains(where: Net.free) {
        self.lent.insert(d.port); let k = self.key(d.port, false); self.ears[k]?.0.cancel(); self.ears[k] = nil
        for (c, x) in self.wait where x.port == d.port { Net.cut(c) }; self.wait.removeAll { $0.1.port == d.port }
      }
      self.q.async { self.wake(self.prog) { ok in self.q.async { guard t == self.turn else { return }; if ok { self.go(.awake); self.last = Awake.now; self.find(t) } else { for (c, _) in self.wait { Net.cut(c) }; self.wait = []; self.rest() } } } }
    }
  }
  /// 진짜가 연 자리를 찾아 기다리던 연결을 이어 준다
  private func find(_ t: Int, _ n: Int = 0) {
    guard t == turn, state == .awake else { return }
    if n % 20 == 0, prog.doors.contains(where: { $0.way == .front }), !Net.here(back) { bare() }
    var miss = false
    for d in prog.doors where to[d.port] == nil && !none.contains(d.port) {
      let l = [(d.way == .front ? back : "127.0.0.1", d.port)] + d.moves.filter { !other.contains($0) }.map { ("127.0.0.1", $0) }
      if let x = l.first(where: { a in if let s = Net.dial(a.0, a.1) { if d.moves.isEmpty { close(s) } else { Net.cut(s) }; return true }; return false }) { to[d.port] = x } else { miss = true }
    }
    for (c, d) in wait { if let x = to[d.port] { join(c, x, d) } }
    wait.removeAll { to[$0.1.port] != nil }
    if miss, n >= late, !to.isEmpty { // 다른 자리는 열었는데 여기만 안 연다
      for d in prog.doors where to[d.port] == nil { none.insert(d.port); let k = key(d.port, false); ears[k]?.0.cancel(); ears[k] = nil; for (c, x) in wait where x.port == d.port { Net.cut(c) }; wait.removeAll { $0.1.port == d.port } }
      miss = false
    }
    for d in prog.doors where d.way == .front && !none.contains(d.port) && (to[d.port] != nil || !lent.contains(d.port)) { _ = ear(d, six: false) }
    for d in prog.doors where d.way == .six { _ = ear(d, six: true); if let x = to[d.port], x.1 != d.port { _ = ear(d, six: false) } } // 진짜가 옆 자리로 갔으면 127.0.0.1로 부르는 것도 우리가 받는다
    guard miss else { return }
    if n < most { q.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.find(t, n + 1) } } else { for (c, _) in wait { Net.cut(c) }; wait = []; if to.isEmpty { dead() } }
  }
  private func join(_ c: Int32, _ t: (String, Int), _ d: Door) {
    guard let u = Net.dial(t.0, t.1) else { // 옮겨 갔거나 죽었다. 다시 찾는다
      to[d.port] = nil; wait.append((c, d)); let k = turn; q.async { [weak self] in self?.find(k) }; return
    }
    live += 1
    _ = Pipe2(c, u, moved: { [weak self] in self?.q.async { self?.last = Awake.now } }, end: { [weak self] in self?.q.async { self?.live -= 1; self?.last = Awake.now } })
  }
}
