import AppKit
import BankCore
import SwiftUI

/// 메뉴와 창이 같이 쓰는 문장
enum Words {
  static func title(_ s: Sight) -> String {
    if s.rows.isEmpty { return "은행, 관공서용 보안 프로그램이 없어요" }
    if s.busy { return s.cutting ? "삭제하는 중이에요" : s.going ? "끄는 중이에요" : "켜는 중이에요" }
    if !s.going || s.shut { let n = s.rows.filter(\.on).count; return n == 0 ? "켜져 있는 것이 없어요" : "\(n)개가 켜져 있어요" }
    if !s.on.isEmpty { return "\(s.on.count)개를 켰어요" }
    return "\(s.rows.filter { !$0.keep }.count)개를 꺼 두었어요"
  }
  static func menu(_ s: Sight) -> String {
    if s.rows.isEmpty { return "은행이나 관공서 사이트에서 설치하면 여기에 나와요" }
    if s.busy { return s.step > 0 ? "다시 잘 켜지는지 확인하고 있어요 (\(s.step)/\(s.steps))" : "잠시만 기다려 주세요" }
    if s.going, s.shut { return "시스템 설정에서 이 앱의 백그라운드 실행을 켜 주세요" }
    if !s.going { return "메모리 \(s.using)MB를 쓰고 있어요" }
    if !s.on.isEmpty { return "사이트를 닫고 10분쯤 지나면 꺼져요" }
    return s.auto ? "은행이나 관공서 사이트를 열면 켜져요" : "사이트를 열기 전에 모두 켜기를 눌러 주세요"
  }
  static func sub(_ s: Sight) -> String {
    if s.rows.isEmpty { return "은행이나 관공서 사이트에서 설치하면 여기에 나와요." }
    if s.busy { return s.step > 0 ? "다시 잘 켜지는지 하나씩 확인하고 있어요. (\(s.step)/\(s.steps))" : "잠시만 기다려 주세요." }
    if s.going, s.shut { return "지금은 은행 프로그램을 끄지 않고 그대로 두고 있어요." }
    if !s.going { return "안 쓸 때도 메모리 \(s.using)MB를 쓰고 있어요." + (s.could > 0 ? " 모두 끄면 약 \(s.could)MB가 절약되고, 은행이나 관공서 사이트를 열면 켜져요." : "") }
    if !s.on.isEmpty { return "사이트를 닫고 10분쯤 지나면 꺼져요." }
    let less = s.less > 0 ? " 메모리 \(s.less)MB를 절약하고 있어요." : ""
    return (s.auto ? "은행이나 관공서 사이트를 열면 켜져요." : "사이트를 열기 전에 모두 켜기를 눌러 주세요.") + less
  }
  /// 메뉴에 보여 줄 최근 기록. 같은 때 같이 켜지고 꺼진 것은 한 줄로
  static func recent(_ l: [Run], _ n: Int = 5) -> [String] {
    var e: [(Double, Bool, [String])] = []
    for (t, on, id) in (l.map { ($0.on, true, $0.id) } + l.compactMap { r in r.off.map { ($0, false, r.id) } }).sorted(by: { $0.0 > $1.0 }) {
      let name = Table.by(id)?.name ?? id
      if let x = e.last, x.1 == on, When.time(x.0) == When.time(t) { e[e.count - 1].2.append(name) } else if e.count == n { break } else { e.append((t, on, [name])) }
    }
    return e.map { "\(When.time($0.0))  \($0.2[0])\($0.2.count > 1 ? " 외 \($0.2.count - 1)개" : "") \($0.1 ? "켜짐" : "꺼짐")" }
  }
}

final class Board: ObservableObject { @Published var s = Sight(); var say: (Ask) -> Void = { _ in } }

/// 창만 맡는 프로그램. 창을 닫으면 통째로 끝나서 메모리가 남지 않는다.
final class Panes: NSObject, NSApplicationDelegate, NSWindowDelegate {
  let b = Board(); var w: NSWindow?, turn = 0
  func applicationDidFinishLaunching(_ n: Notification) {
    b.say = { FileHandle.standardOutput.write(line($0)) }
    lines(.standardInput, end: { exit(0) }) { d in if let s = try? JSONDecoder().decode(Sight.self, from: d) { DispatchQueue.main.async { self.got(s) } } }
    let m = NSMenu(), i = NSMenuItem(), sub = NSMenu()
    sub.addItem(withTitle: "창 닫기", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    sub.addItem(withTitle: "창 닫기", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    i.submenu = sub; m.addItem(i); NSApp.mainMenu = m
  }
  func got(_ s: Sight) {
    if Table.more.map(\.id) != (s.more + s.fresh).map(\.id) { Table.more = (s.more + s.fresh).map(\.prog) } // 이름과 아이콘을 찾을 때 쓴다
    withAnimation(nil) { b.s = s }
    if w == nil {
      let v = NSHostingController(rootView: Main(b: b))
      v.sizingOptions = [.preferredContentSize]
      let x = NSWindow(contentViewController: v)
      x.title = "보안 프로그램 필요할 때만"; x.styleMask = [.titled, .closable, .miniaturizable]; x.delegate = self; x.isReleasedWhenClosed = false; w = x
      v.view.layoutSubtreeIfNeeded(); x.setContentSize(v.view.fittingSize); x.center() // 크기를 먼저 정해야 가운데에 뜬다
    }
    if s.turn != turn { turn = s.turn; NSApp.activate(ignoringOtherApps: true); w?.makeKeyAndOrderFront(nil); w?.orderFrontRegardless(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.w?.makeFirstResponder(nil) } }
  }
  func windowWillClose(_ n: Notification) { DispatchQueue.main.async { exit(0) } }
}

struct Main: View {
  @ObservedObject var b: Board
  /// 지울 것을 고르는 중인가
  @State private var cut = UserDefaults.standard.string(forKey: "cut") != nil
  @State private var sel = Set((UserDefaults.standard.string(forKey: "cut") ?? "").split(separator: ",").map(String.init))
  /// 켜고 끈 기록을 보는 중인가
  @State private var log = UserDefaults.standard.bool(forKey: "runs-open")
  var s: Sight { b.s }
  var chosen: [Row] { s.rows.filter { sel.contains($0.id) && Drop.table[$0.id] != nil } }
  var top: String {
    if log { return "이 맥에만 저장돼요. 어느 사이트였는지는 저장하지 않아요." }
    if !cut { return s.good ?? (s.note == nil || s.busy ? Words.sub(s) : "") }
    return chosen.isEmpty ? "삭제할 프로그램을 고르세요." : "저장 공간 \(chosen.reduce(0) { $0 + $1.disk })MB가 비워져요."
  }
  /// 꼭 이름을 보여 주고 확인을 받는다. "삭제"를 눌러야만 지운다. 엔터는 아무 일도 안 하고 Esc는 취소다(가상 맥에서 확인, test/in/enter.sh)
  func confirm() {
    let l = chosen, a = NSAlert(), at = Array(Set(l.flatMap { Drop.used[$0.id]?.some ?? [] })).sorted().prefix(3).joined(separator: ", ")
    guard !l.isEmpty, let w = NSApp.windows.first(where: { $0.isVisible }) else { return }
    a.messageText = l.count == 1 ? "\(l[0].name) 프로그램을 삭제할까요?" : "\(l.count)개를 삭제할까요?"
    a.informativeText = (l.count == 1 ? "" : l.map(\.name).joined(separator: "\n") + "\n\n") + "되돌릴 수 없어요. " + (at.isEmpty ? "" : "\(at) 같은 사이트에서 ") + "다시 쓰려면 새로 설치해야 해요. 공동인증서는 삭제하지 않아요."
    a.alertStyle = .warning
    a.addButton(withTitle: "취소"); let d = a.addButton(withTitle: "삭제"); d.hasDestructiveAction = true; d.keyEquivalent = ""
    a.beginSheetModal(for: w) { r in if r == .alertSecondButtonReturn { cut = false; sel = []; b.say(Ask(what: "drop", id: l.map(\.id).joined(separator: ","))) } }
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack(alignment: .center, spacing: 16) {
        VStack(alignment: .leading, spacing: 3) {
          Text(log ? "켜고 끈 기록" : cut ? (chosen.isEmpty ? "프로그램 삭제" : "\(chosen.count)개 선택") : Words.title(s)).font(.title.bold())
          if !top.isEmpty { Text(top).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
          if !cut, !log, let n = s.note { Text(n).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
        }
        Spacer(minLength: 0)
        if s.busy { ProgressView().controlSize(.small) }
        if log { Button("완료") { log = false }.controlSize(.large) } else if cut {
          Button("취소") { cut = false; sel = [] }.controlSize(.large)
          Button("삭제…") { confirm() }.controlSize(.large).disabled(chosen.isEmpty)
        } else if !s.rows.isEmpty {
          HStack(spacing: 8) {
            Button("모두 켜기") { b.say(Ask(what: "finish")) }.disabled(!s.can(on: true))
            if s.going { Button("모두 끄기") { b.say(Ask(what: "begin")) }.disabled(!s.can(on: false)) }
            else { Button("모두 끄기") { b.say(Ask(what: "begin")) }.buttonStyle(.borderedProminent).disabled(!s.can(on: false)) }
          }.controlSize(.large).fixedSize()
        }
      }.padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 16)
      if log { Divider(); Past(l: s.runs) } else if !s.rows.isEmpty {
        Divider()
        VStack(spacing: 0) {
          HStack(spacing: 12) {
            if cut { Color.clear.frame(width: 16, height: 1) }
            Color.clear.frame(width: 28, height: 1); Text("프로그램"); Spacer(); Text("쓰는 곳").frame(width: Wide.used, alignment: .leading)
            Text("설치 날짜").frame(width: Wide.day, alignment: .leading); Text("마지막 실행").frame(width: Wide.last, alignment: .leading); Text(cut ? "저장 공간" : "메모리").frame(width: Wide.mem, alignment: .trailing); if !cut { Color.clear.frame(width: Wide.pick, height: 1) }
          }.font(.callout).foregroundStyle(.secondary).padding(.vertical, 6).accessibilityHidden(true)
          Divider()
          if !cut, s.shut, s.going {
            HStack(spacing: 12) {
              Image(systemName: "gearshape").font(.system(size: 20)).foregroundStyle(.secondary).frame(width: 28)
              Text("시스템 설정에서 이 앱의 백그라운드 실행이 꺼져 있어요. 다시 켜 주세요"); Spacer(minLength: 0); Button("설정 열기") { b.say(Ask(what: "settings")) }
            }.padding(.vertical, 11); Divider().padding(.leading, 40)
          }
          if !cut, s.old, s.going, !s.shut {
            HStack(spacing: 12) {
              Image(systemName: "arrow.down.circle").font(.system(size: 20)).foregroundStyle(.secondary).frame(width: 28)
              Text("업데이트를 마치려면 맥 암호를 한 번 입력해 주세요"); Spacer(minLength: 0); Button("계속") { b.say(Ask(what: "upgrade")) }
            }.padding(.vertical, 11); Divider().padding(.leading, 40)
          }
          if !cut { ForEach(s.fresh, id: \.id) { n in Fresh(n: n) { b.say(Ask(what: "adopt", id: n.id, on: $0)) }; Divider().padding(.leading, 40) } }
          ForEach(s.rows) { r in
            Line(r: r, s: s, cut: cut, sel: $sel) { b.say(Ask(what: "keep", id: r.id, on: $0)) }
            if r.id != s.rows.last?.id { Divider().padding(.leading, 40) }
          }
        }.padding(.horizontal, 24).padding(.vertical, 4)
      }
      if !log { Divider()
      VStack(alignment: .leading, spacing: 12) {
        ForEach(s.left) { r in
          HStack {
            VStack(alignment: .leading, spacing: 1) { Text(r.name); Text("프로그램은 지워졌고 자동 실행 설정만 남아 있어요").font(.callout).foregroundStyle(.secondary) }
            Spacer(); if s.going { Button("삭제") { b.say(Ask(what: "tidy", id: r.id)) } }
          }
        }
        if !s.rows.isEmpty {
          VStack(alignment: .leading, spacing: 1) {
            Text("끄거나 삭제하지 않는 보안 프로그램")
            Text((["맥 기본 보안(XProtect, Gatekeeper)"] + s.others).joined(separator: ", ")).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          }
        }
        HStack(spacing: 16) {
          // 꺼 두는 동안에는 우리 앱이 떠 있어야 해서 이미 켜져 있으면 안 보여 준다
          if !(s.going && s.login) { Toggle("맥 켤 때 같이 켜기", isOn: Binding(get: { s.login }, set: { b.say(Ask(what: "login", on: $0)) })) }
          if !cut, !s.rows.isEmpty { Button("켜고 끈 기록") { log = true } }
          if !cut, !s.rows.isEmpty { Button("프로그램 삭제…") { cut = true }.disabled(s.busy) }
          Spacer(); Text(s.version).font(.callout).foregroundStyle(.secondary)
        }
      }.padding(.horizontal, 24).padding(.vertical, 14).background(Color(nsColor: .windowBackgroundColor)) }
    }.frame(width: 880).background(Color(nsColor: .textBackgroundColor))
  }
}
/// 표에 없던 은행 프로그램. 끌지 물어본다. 고르면 아래 목록에 들어가고 거기서 언제든 바꿀 수 있다
struct Fresh: View {
  let n: New, pick: (Bool) -> Void
  var body: some View {
    HStack(spacing: 12) {
      Image(nsImage: Face.of(n.id)).resizable().frame(width: 28, height: 28)
      VStack(alignment: .leading, spacing: 1) { Text(n.name).lineLimit(1); Text("새로 찾은 보안 프로그램이에요. 안 쓸 때 꺼 둘까요?").font(.callout).foregroundStyle(.secondary) }
      Spacer(minLength: 0)
      Button("항상 켜 두기") { pick(true) }
      Button("필요할 때만") { pick(false) }
    }.padding(.vertical, 9)
  }
}
/// 켜고 끈 기록
struct Past: View {
  let l: [Run]
  func long(_ r: Run) -> String {
    guard let o = r.off else { return "" }
    let m = Int(((o - r.on) / 60).rounded())
    return m < 1 ? "1분 미만" : m < 60 ? "\(m)분" : m < 1440 ? "\(m / 60)시간" + (m % 60 > 0 ? " \(m % 60)분" : "") : "\(m / 1440)일" + (m % 1440 >= 60 ? " \(m % 1440 / 60)시간" : "")
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) { Color.clear.frame(width: 28, height: 1); Text("프로그램"); Spacer(); Text("켜진 시각").frame(width: 130, alignment: .leading); Text("꺼진 시각").frame(width: 130, alignment: .leading); Text("켜져 있던 시간").frame(width: 110, alignment: .trailing) }
        .font(.callout).foregroundStyle(.secondary).padding(.vertical, 6).accessibilityHidden(true)
      Divider()
      if l.isEmpty { Text("아직 기록이 없어요").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 120) } else {
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(Array(l.enumerated()), id: \.offset) { i, r in
              HStack(spacing: 12) {
                Image(nsImage: Face.of(r.id)).resizable().frame(width: 28, height: 28).opacity(r.off == nil ? 1 : 0.45)
                Text(Table.by(r.id)?.name ?? r.id); Spacer(minLength: 0)
                Text(When.at(r.on)).frame(width: 130, alignment: .leading)
                Text(r.off.map(When.at) ?? "켜져 있음").foregroundStyle(r.off == nil ? Color.primary : Color.secondary).frame(width: 130, alignment: .leading)
                Text(long(r)).foregroundStyle(.secondary).monospacedDigit().frame(width: 110, alignment: .trailing)
              }.padding(.vertical, 7)
              if i < l.count - 1 { Divider().padding(.leading, 40) }
            }
          }
        }.frame(height: min(420, Double(l.count) * 43))
      }
    }.padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 12)
  }
}
/// 칸 너비
enum Wide { static let used = 118.0, day = 82.0, last = 112.0, mem = 82.0, pick = 112.0 }
enum When {
  private static func f(_ s: String, _ t: Double) -> String { let d = DateFormatter(); d.locale = Locale(identifier: "ko_KR"); d.dateFormat = s; return d.string(from: Date(timeIntervalSince1970: t)) }
  static func day(_ t: Double) -> String { f(Calendar.current.isDate(Date(timeIntervalSince1970: t), equalTo: Date(), toGranularity: .year) ? "M월 d일" : "yyyy년 M월", t) }
  /// 기록에는 지난 날도 시각까지
  static func at(_ t: Double) -> String { let c = Calendar.current, d = Date(timeIntervalSince1970: t); return c.isDateInToday(d) || c.isDateInYesterday(d) ? time(t) : day(t) + f(" H:mm", t) }
  /// 오늘 것은 시각으로
  static func time(_ t: Double) -> String { let c = Calendar.current, d = Date(timeIntervalSince1970: t); return c.isDateInToday(d) ? "오늘 " + f("H:mm", t) : c.isDateInYesterday(d) ? "어제 " + f("H:mm", t) : day(t) }
}
struct Line: View {
  let r: Row, s: Sight, cut: Bool; @Binding var sel: Set<String>; let pick: (Bool) -> Void
  var used: Used? { Drop.used[r.id] }
  var body: some View {
    HStack(spacing: 12) {
      if cut, Drop.table[r.id] == nil { Color.clear.frame(width: 16, height: 1) } else if cut { Toggle("", isOn: Binding(get: { sel.contains(r.id) }, set: { if $0 { sel.insert(r.id) } else { sel.remove(r.id) } })).toggleStyle(.checkbox).labelsHidden().frame(width: 16).accessibilityLabel(r.name) }
      Image(nsImage: Face.of(r.id)).resizable().frame(width: 28, height: 28).opacity(r.on ? 1 : 0.45)
      VStack(alignment: .leading, spacing: 1) { Text(r.name); Text(r.what + (r.bad ? " (자동 켜기 안 됨)" : r.keep && !r.sure ? " (자동 켜기 확인 전)" : "")).font(.callout).foregroundStyle(.secondary) }.lineLimit(1)
      Spacer(minLength: 0)
      Text(used?.kinds ?? "확인 못 함").foregroundStyle(.secondary).frame(width: Wide.used, alignment: .leading).help(used.map { $0.all.joined(separator: ", ") } ?? "이 프로그램을 쓰는 사이트를 아직 찾지 못했어요")
      Text(r.since.map(When.day) ?? "").foregroundStyle(.secondary).frame(width: Wide.day, alignment: .leading)
      VStack(alignment: .leading, spacing: 1) {
        if r.on { Text("켜져 있음"); if let t = r.began { Text(When.time(t) + "부터").font(.callout).foregroundStyle(.secondary) } }
        else { Text(r.last.map(When.time) ?? "꺼짐").foregroundStyle(.secondary) }
      }.frame(width: Wide.last, alignment: .leading)
      if cut { Text(Drop.table[r.id] == nil ? "삭제 안 됨" : "\(r.disk)MB").monospacedDigit().frame(width: Wide.mem, alignment: .trailing) } else {
      Text(r.mem == 0 ? "" : "\(r.mem)MB" + (r.on ? "" : " 절약")).monospacedDigit().foregroundStyle(r.on ? Color.primary : Color.secondary).frame(width: Wide.mem, alignment: .trailing)
      Picker("", selection: Binding(get: { r.keep }, set: { pick($0) })) { Text("필요할 때만").tag(false); Text("항상 켜 두기").tag(true) }
        .labelsHidden().fixedSize().frame(width: Wide.pick, alignment: .trailing).accessibilityLabel(r.name + " 언제 켤지")
      }
    }.padding(.vertical, 7).contentShape(Rectangle()).onTapGesture { if cut, Drop.table[r.id] != nil { if sel.contains(r.id) { sel.remove(r.id) } else { sel.insert(r.id) } } }
  }
}
/// 그 프로그램의 진짜 아이콘
enum Face {
  static var had: [String: NSImage] = [:]
  static func of(_ id: String) -> NSImage {
    if let i = had[id] { return i }
    let h = Table.by(id)?.home.first ?? "/", f = FileManager.default
    var p = h
    if let r = h.range(of: ".app/") { p = String(h[..<r.lowerBound]) + ".app" } else if let a = (try? f.contentsOfDirectory(atPath: h))?.sorted().first(where: { $0.hasSuffix(".app") && !$0.lowercased().contains("uninst") }) { p = h + a }
    let i = p.hasSuffix(".app") ? NSWorkspace.shared.icon(forFile: p) : NSWorkspace.shared.icon(for: .unixExecutable)
    had[id] = i
    return i
  }
}
