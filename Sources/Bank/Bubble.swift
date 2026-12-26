import AppKit
import BankCore

/// 켜거나 껐을 때 메뉴 막대 아이콘 아래에 잠깐 떴다가 사라지는 말풍선. 쓰던 창의 입력은 건드리지 않는다
final class Bubble: NSObject {
  private let pop = NSPopover(), head = NSTextField(labelWithString: ""), body = NSTextField(labelWithString: ""), tail = NSTextField(labelWithString: ""), face = NSImageView()
  private var on = true, names: [String] = [], away: DispatchWorkItem?, spot: NSPanel?
  var tapped: () -> Void = {}

  override init() {
    super.init()
    head.font = .systemFont(ofSize: 13, weight: .semibold)
    for (t, c) in [(body, NSColor.labelColor), (tail, .secondaryLabelColor)] { t.font = .systemFont(ofSize: 12); t.textColor = c; t.maximumNumberOfLines = 0 }
    face.symbolConfiguration = .init(pointSize: 22, weight: .regular); face.setContentHuggingPriority(.required, for: .horizontal)
    let v = NSView(), t = NSStackView(views: [head, body, tail]); t.orientation = .vertical; t.alignment = .leading; t.spacing = 3; t.setCustomSpacing(6, after: body)
    for x in [face, t] { x.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(x) }
    NSLayoutConstraint.activate([
      face.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 14), face.topAnchor.constraint(equalTo: v.topAnchor, constant: 13), face.widthAnchor.constraint(equalToConstant: 24),
      t.leadingAnchor.constraint(equalTo: face.trailingAnchor, constant: 10), t.topAnchor.constraint(equalTo: v.topAnchor, constant: 12), v.trailingAnchor.constraint(greaterThanOrEqualTo: t.trailingAnchor, constant: 16), v.bottomAnchor.constraint(greaterThanOrEqualTo: t.bottomAnchor, constant: 13)])
    v.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(tap)))
    let c = NSViewController(); c.view = v
    pop.contentViewController = c; pop.behavior = .applicationDefined; pop.animates = true
  }
  @objc private func tap() { hide(); tapped() }
  func hide() { away?.cancel(); pop.performClose(nil); if pop.isShown { pop.close() }; spot?.orderOut(nil) }

  /// 거의 같이 켜진 것은 한 말풍선에 모은다
  func say(_ now: Bool, _ ids: [String], foot: String, from b: NSStatusBarButton?) {
    let n = ids.compactMap { Table.by($0)?.name }
    names = pop.isShown && on == now ? names + n.filter { !names.contains($0) } : n; on = now
    head.stringValue = "보안 프로그램 \(names.count)개를 " + (now ? "켰어요" : "껐어요")
    put(names.prefix(4).joined(separator: "\n") + (names.count > 4 ? "\n외 \(names.count - 4)개" : ""), foot, 5, b)
  }
  /// 표에 없던 은행 프로그램을 찾았다. 누르면 창이 열린다
  func ask(_ n: String, from b: NSStatusBarButton?) { ask("새 보안 프로그램을 찾았어요", n, "눌러서 안 쓸 때 꺼 둘지 골라 주세요", from: b) }
  func ask(_ h: String, _ l: String, _ foot: String, from b: NSStatusBarButton?) {
    names = []; on = false; head.stringValue = h
    put(l, foot, 12, b)
  }
  private func put(_ l: String, _ foot: String, _ long: Double, _ b: NSStatusBarButton?) {
    let now = on
    body.stringValue = l; tail.stringValue = foot; tail.isHidden = foot.isEmpty
    face.image = NSImage(systemSymbolName: now ? "shield.fill" : "shield", accessibilityDescription: nil)
    face.contentTintColor = now ? .controlAccentColor : .secondaryLabelColor
    // 글 크기로 잰다. 보이는 중에는 창에 맞춘 크기가 돌아와서 못 쓴다
    let z = [head, body, tail].filter { !$0.isHidden }.map(\.intrinsicContentSize)
    pop.contentSize = NSSize(width: (z.map(\.width).max() ?? 0).rounded(.up) + 64, height: z.reduce(0) { $0 + $1.height }.rounded(.up) + 25 + (foot.isEmpty ? 3 : 9))
    if !pop.isShown { show(b) }
    NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: head.stringValue + " " + l, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    away?.cancel()
    let w = DispatchWorkItem { [weak self] in self?.leave() }
    away = w; DispatchQueue.main.asyncAfter(deadline: .now() + long, execute: w)
  }
  /// 마우스를 올려 두고 읽는 중이면 기다린다
  private func leave() {
    if let f = pop.contentViewController?.view.window?.frame, f.contains(NSEvent.mouseLocation) {
      let w = DispatchWorkItem { [weak self] in self?.leave() }
      away = w; DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w); return
    }
    pop.close(); spot?.orderOut(nil)
  }
  /// 아이콘에 직접 붙이면 떠 있는 동안 아이콘을 눌러도 메뉴가 안 열린다. 그래서 바로 아래에 안 보이는 자리를 하나 두고 거기에 붙인다
  private func show(_ b: NSStatusBarButton?) {
    var at: NSPoint?
    if let b, let w = b.window, w.occlusionState.contains(.visible), let s = w.screen, s.frame.contains(NSPoint(x: w.frame.midX, y: w.frame.minY + 1)) { at = NSPoint(x: w.convertToScreen(b.convert(b.bounds, to: nil)).midX - 1, y: w.frame.minY) }
    // 전체 화면이거나 아이콘이 가려져 있으면 화면 오른쪽 위에 띄운다
    guard let o = at ?? NSScreen.main.map({ NSPoint(x: $0.visibleFrame.maxX - 150, y: $0.visibleFrame.maxY - 2) }) else { return }
    let p = spot ?? NSPanel(contentRect: .init(x: 0, y: 0, width: 2, height: 2), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.level = .statusBar; p.ignoresMouseEvents = true; p.isReleasedWhenClosed = false
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    p.setFrameOrigin(o); p.orderFrontRegardless(); spot = p
    if let v = p.contentView { pop.show(relativeTo: v.bounds, of: v, preferredEdge: .minY) }
  }
}
