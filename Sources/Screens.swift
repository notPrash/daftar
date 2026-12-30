import SwiftUI
import UniformTypeIdentifiers

extension Color {
  init(_ rgb: UInt32) { self.init(.sRGB, red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255) }
}
func sign(_ size: CGFloat) -> Font { .custom(signFont, fixedSize: size) }
func words(_ size: CGFloat, _ bold: Bool = false) -> Font { .custom(bold ? bookFont : "KohinoorDevanagari-Regular", fixedSize: size) }

/// Letters the way a sign painter does them: a solid shadow down to the right.
struct Painted: View {
  let text: String, size: CGFloat, ink: UInt32, shade: UInt32; var lines = 3
  var body: some View { let one = Text(text).font(sign(size)).lineLimit(lines).minimumScaleFactor(0.5).multilineTextAlignment(.leading); let d = max(1, size * 0.045)
    ZStack { ForEach([1.0, 0.75, 0.5, 0.25], id: \.self) { k in one.foregroundColor(Color(shade)).offset(x: d * k, y: d * k) }; one.foregroundColor(Color(ink)) }.accessibilityElement(children: .ignore).accessibilityLabel(text) }
}

// ---- Answers in simple Markdown ----

struct Marked: View {
  let text: String; var size: CGFloat = 14, ink = Color.white, faint = Color.white.opacity(0.09)
  private enum Block: Hashable { case head(String), line(String, String, Int), code(String), words(String) }
  private var blocks: [Block] {
    var out: [Block] = [], code: [String]?, para: [String] = []; func flush() { if !para.isEmpty { out.append(.words(para.joined(separator: "\n"))); para = [] } }
    for l in text.components(separatedBy: "\n") { let t = l.trimmingCharacters(in: .whitespaces)
      if t.hasPrefix("```") { if let c = code { out.append(.code(c.joined(separator: "\n"))); code = nil } else { flush(); code = [] }; continue }; if code != nil { code!.append(l); continue }
      if t.isEmpty { flush(); continue }; if t.hasPrefix("#") { flush(); out.append(.head(t.trimmingCharacters(in: CharacterSet(charactersIn: "# ")))); continue }
      if let r = t.range(of: "^([*•+-]|\\d{1,2}[.)]) +", options: .regularExpression) { flush(); let m = t[r].trimmingCharacters(in: .whitespaces); out.append(.line(m.first!.isNumber ? m : "•", String(t[r.upperBound...]), min(3, l.prefix { $0 == " " }.count / 2))); continue }
      para.append(t) }
    if let c = code { out.append(.code(c.joined(separator: "\n"))) }; flush(); return out
  }
  static func inline(_ s: String) -> AttributedString { (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s) }
  var body: some View {
    VStack(alignment: .leading, spacing: size * 0.55) { ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in
      switch b {
      case let .head(s): Text(Self.inline(s)).font(words(size + 1, true)).padding(.top, size * 0.2)
      case let .line(m, s, d): HStack(alignment: .firstTextBaseline, spacing: 6) { Text(m).font(words(size)).frame(minWidth: 12, alignment: .trailing); Text(Self.inline(s)).font(words(size)).fixedSize(horizontal: false, vertical: true) }.padding(.leading, CGFloat(d) * 14)
      case let .code(s): ScrollView(.horizontal, showsIndicators: false) { Text(s).font(.system(size: size - 2, design: .monospaced)).padding(9) }.background(faint).overlay(alignment: .topTrailing) { CopyButton(text: s) }
      case let .words(s): Text(Self.inline(s)).font(words(size)).fixedSize(horizontal: false, vertical: true) }
    } }.foregroundStyle(ink).tint(ink).textSelection(.enabled).lineSpacing(size * 0.22).frame(maxWidth: .infinity, alignment: .leading)
  }
}
struct CopyButton: View { let text: String; @State private var done = false
  var body: some View { Button(done ? "Copied" : "Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string); done = true; DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { done = false } }.buttonStyle(.plain).font(words(11, true)).padding(7).opacity(0.75) } }

// ---- Where you write. Return sends, Shift and Return starts a new line. ----

struct Writing: NSViewRepresentable {
  @Binding var text: String; var hint: String, size: CGFloat = 14, ink: NSColor, focus = true, lines = false, gap: CGFloat = 0; @Binding var height: CGFloat; var send: () -> Void
  final class Field: NSTextView { var hint = "", send: () -> Void = {}, lines = false
    override func keyDown(with e: NSEvent) { if !lines || e.modifierFlags.contains(.command), e.keyCode == 36 || e.keyCode == 76, !hasMarkedText() { if e.modifierFlags.contains(.shift) || e.modifierFlags.contains(.option) { insertNewlineIgnoringFieldEditor(nil) } else { send() }; return }; super.keyDown(with: e) }
    override func cancelOperation(_ s: Any?) { RoomView.leave(from: self) }
    override func insertTab(_ s: Any?) { RoomView.next(after: self) }
    override func insertBacktab(_ s: Any?) { RoomView.next(after: self) }
    override func draw(_ r: NSRect) { super.draw(r); if string.isEmpty && !hasMarkedText() { let p = NSMutableParagraphStyle(); p.lineSpacing = defaultParagraphStyle?.lineSpacing ?? 0; (hint as NSString).draw(in: NSRect(x: textContainerInset.width + 5, y: textContainerInset.height, width: bounds.width - 12, height: 300), withAttributes: [.font: font!, .foregroundColor: textColor!.withAlphaComponent(0.45), .paragraphStyle: p]) } } }
  final class Pen: NSObject, NSTextViewDelegate { var me: Writing; init(_ m: Writing) { me = m }
    func textDidChange(_ n: Notification) { guard let v = n.object as? NSTextView else { return }; me.text = v.string; v.needsDisplay = true; measure(v) }
    func measure(_ v: NSTextView) { guard let l = v.layoutManager, let c = v.textContainer else { return }; l.ensureLayout(for: c); let h = max(l.usedRect(for: c).height, v.font!.pointSize * 1.4) + v.textContainerInset.height * 2; if abs(h - me.height) > 0.5 { DispatchQueue.main.async { self.me.height = h } } } }
  func makeCoordinator() -> Pen { Pen(self) }
  func makeNSView(context: Context) -> NSScrollView {
    let s = NSScrollView(), v = Field(frame: .zero); s.documentView = v; s.drawsBackground = false; s.hasVerticalScroller = false; v.drawsBackground = false; v.isRichText = false; v.allowsUndo = true; v.delegate = context.coordinator; v.font = NSFont(name: "KohinoorDevanagari-Regular", size: size) ?? .systemFont(ofSize: size); v.textColor = ink; v.insertionPointColor = ink; v.textContainerInset = NSSize(width: 4, height: 7)
    v.isVerticallyResizable = true; v.autoresizingMask = .width; v.textContainer?.widthTracksTextView = true; v.isAutomaticQuoteSubstitutionEnabled = false; v.isAutomaticDashSubstitutionEnabled = false; v.setAccessibilityLabel(hint); v.lines = lines; if gap > 0 { let p = NSMutableParagraphStyle(); p.lineSpacing = gap; v.defaultParagraphStyle = p; v.typingAttributes = [.font: v.font!, .foregroundColor: ink, .paragraphStyle: p] }; v.string = text
    if focus { DispatchQueue.main.async { v.window?.makeFirstResponder(v) } }; return s
  }
  func updateNSView(_ s: NSScrollView, context: Context) { let v = s.documentView as! Field; context.coordinator.me = self; v.hint = hint; v.send = send; v.textColor = ink; if v.string != text { v.string = text; v.needsDisplay = true }; context.coordinator.measure(v) }
}
/// One line to write in, that takes the keyboard as soon as it shows.
struct Line: NSViewRepresentable {
  @Binding var text: String; let hint: String, size: CGFloat, ink: NSColor; var focus = true, move: (Int) -> Void = { _ in }, done: (() -> Void)? = nil // without `done`, Return goes to the next field
  final class Pen: NSObject, NSTextFieldDelegate { var me: Line; init(_ l: Line) { me = l }
    func controlTextDidChange(_ n: Notification) { if let f = n.object as? NSTextField { me.text = f.stringValue } }
    func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
      switch s { case #selector(NSResponder.moveDown(_:)): me.move(1); case #selector(NSResponder.moveUp(_:)): me.move(-1); case #selector(NSResponder.insertNewline(_:)): if let d = me.done { d() } else { RoomView.next(after: c) }; case #selector(NSResponder.insertTab(_:)): RoomView.next(after: c); case #selector(NSResponder.cancelOperation(_:)): RoomView.leave(from: c); default: return false }; return true } }
  func makeCoordinator() -> Pen { Pen(self) }
  func makeNSView(context: Context) -> NSTextField {
    let f = NSTextField(), font = NSFont(name: bookFont, size: size) ?? .boldSystemFont(ofSize: size); f.isBordered = false; f.drawsBackground = false; f.focusRingType = .none; f.font = font; f.textColor = ink; f.delegate = context.coordinator; f.lineBreakMode = .byTruncatingTail; f.cell?.isScrollable = true; f.placeholderAttributedString = NSAttributedString(string: hint, attributes: [.font: font, .foregroundColor: ink.withAlphaComponent(0.42)]); f.setAccessibilityLabel(hint)
    if focus { DispatchQueue.main.async { f.window?.makeFirstResponder(f) } }; return f
  }
  func updateNSView(_ f: NSTextField, context: Context) { context.coordinator.me = self; if f.stringValue != text { f.stringValue = text } }
}
struct Composer: View {
  @Binding var text: String; let hint: String, button: String, ink: Color, on: Color, off: Color; var nsInk: NSColor = .white, busy = false, focus = true, send: () -> Void, stop: () -> Void = {}
  @State private var height: CGFloat = 34; private var ready: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  var body: some View { HStack(alignment: .bottom, spacing: 10) {
    Writing(text: $text, hint: hint, ink: nsInk, focus: focus, height: $height, send: { if ready { send() } }).frame(height: min(130, height))
    if busy { Button("Stop", action: stop).buttonStyle(Slab(ground: Color(0xc22f22), ink: .white)) }
    if !busy || ready { Button(button) { send() }.buttonStyle(Slab(ground: on, ink: off)).disabled(!ready).opacity(ready ? 1 : 0.45) }
  }.foregroundStyle(ink) }
}
/// A plain painted button.
struct Slab: ButtonStyle { var ground: Color, ink: Color, size: CGFloat = 13
  func makeBody(configuration c: Configuration) -> some View { c.label.font(words(size, true)).foregroundStyle(ink).padding(.horizontal, 13).padding(.vertical, 7).background(ground).overlay(Rectangle().stroke(ink.opacity(0.0))).offset(y: c.isPressed ? 1 : 0).brightness(c.isPressed ? -0.06 : 0).contentShape(Rectangle()) } }
struct Plain: ButtonStyle { var ink: Color; func makeBody(configuration c: Configuration) -> some View { c.label.font(words(12.5, true)).foregroundStyle(ink).underline(true, color: ink.opacity(0.45)).opacity(c.isPressed ? 0.6 : 1).contentShape(Rectangle()) } }

private struct PageKey: PreferenceKey { static var defaultValue = CGRect.zero; static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() } }
/// Follows the newest words until you scroll up to read, then waits for you.
/// With `reads` it shows a finished text from its beginning instead.
struct Following<Content: View>: View {
  let yours: Int, ink: Color, paper: Color; var reads: UUID? = nil; @ViewBuilder var content: () -> Content; @State private var page = CGRect.zero; @State private var tall: CGFloat = 0; @State private var follow = true
  var body: some View { ScrollViewReader { r in ScrollView { VStack(spacing: 0) { Color.clear.frame(height: 0).id("top"); content(); Color.clear.frame(height: 1).id("end") }.background(GeometryReader { Color.clear.preference(key: PageKey.self, value: $0.frame(in: .named("page"))) }) }.coordinateSpace(name: "page")
    .background(GeometryReader { g in Color.clear.onAppear { tall = g.size.height }.onChange(of: g.size.height) { tall = g.size.height; if follow && reads == nil { r.scrollTo("end", anchor: .bottom) } } })
    .onPreferenceChange(PageKey.self) { f in let grew = abs(f.height - page.height) > 0.5; page = f; if !grew { follow = f.maxY <= tall + 40 } else if follow && reads == nil { DispatchQueue.main.async { r.scrollTo("end", anchor: .bottom) } } } // only you scrolling moves the page without making it longer
    .onAppear { if reads == nil { r.scrollTo("end", anchor: .bottom) } }.onChange(of: reads) { if reads != nil { follow = false; DispatchQueue.main.async { r.scrollTo("top", anchor: .top) } } }.onChange(of: yours) { follow = true; r.scrollTo("end", anchor: .bottom) }
    .overlay(alignment: .bottomTrailing) { if !follow && reads == nil { Button("Newest ↓") { follow = true; withAnimation { r.scrollTo("end", anchor: .bottom) } }.buttonStyle(Slab(ground: ink, ink: paper, size: 12)).padding(8) } } } }
}

// ---- A conversation ----

struct Talk: View {
  @ObservedObject var agent: Agent; let you: Color, ink: Color, name: String; var work: (Desk.Handover) -> Void = { _ in }
  /// Steps in a row become one block, so the words stand out.
  private var parts: [(id: UUID, who: Agent.Line.Who, text: [String])] { var o: [(id: UUID, who: Agent.Line.Who, text: [String])] = []; for l in agent.log.suffix(160) { if l.who == .step, o.last?.who == .step { o[o.count - 1].text.append(l.text) } else { o.append((l.id, l.who, [l.text])) } }; return o }
  var body: some View {
    Following(yours: agent.log.filter { $0.who == .you }.count, ink: ink, paper: .black) { VStack(alignment: .leading, spacing: 14) {
      ForEach(parts, id: \.id) { p in
        switch p.who {
        case .you: Text(p.text[0]).font(words(14, true)).foregroundStyle(you).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).padding(.leading, 11).overlay(alignment: .leading) { Rectangle().fill(you).frame(width: 3) }.padding(.top, 4)
        case .them: let h = Desk.handovers(p.text[0]); VStack(alignment: .leading, spacing: 9) { if !h.words.isEmpty { Marked(text: h.words, ink: ink, faint: ink.opacity(0.08)) }
          ForEach(Array(h.work.enumerated()), id: \.offset) { _, w in VStack(alignment: .leading, spacing: 7) { Text(w.task).font(words(13)).foregroundStyle(ink.opacity(0.85)).fixedSize(horizontal: false, vertical: true); Button(w.new ? "Start \(w.name) as a new project" : "Give this to \(w.name)") { work(w) }.buttonStyle(Slab(ground: you, ink: Color(0x1a1208))) }.padding(11).frame(maxWidth: .infinity, alignment: .leading).overlay(Rectangle().stroke(you.opacity(0.6))) } }
        case .step: VStack(alignment: .leading, spacing: 2) { if p.text.count > 4 { Text("\(p.text.count - 4) earlier steps") }; ForEach(Array(p.text.suffix(4).enumerated()), id: \.offset) { Text($1.components(separatedBy: "\n")[0]).lineLimit(1).truncationMode(.middle) } }.font(.system(size: 11.5, design: .monospaced)).foregroundStyle(ink.opacity(0.55))
        case .problem: Text(p.text[0]).font(words(13.5)).foregroundStyle(Color(0xff9c8a)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
      }
      if !agent.partial.isEmpty { Marked(text: Desk.handovers(agent.partial).words, ink: ink, faint: ink.opacity(0.08)) }
      else if agent.busy && agent.asks.isEmpty { Waiting(text: agent.awake ? "\(name) is working on it" : "\(name) is getting ready").foregroundStyle(ink.opacity(0.65)) }
    }.padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading) }
  }
}
struct Waiting: View { let text: String; var body: some View { TimelineView(.periodic(from: .now, by: 0.45)) { t in Text(text + String(repeating: ".", count: 1 + Int(t.date.timeIntervalSinceReferenceDate / 0.45) % 3)).font(words(13)) } } }

/// They want to do something that needs your yes.
struct AskBox: View {
  let ask: Agent.Ask, dir: String, answer: (Agent.Answer) -> Void
  var body: some View { VStack(alignment: .leading, spacing: 9) {
    Text(ask.tool == "Bash" ? "Can I run this?" : ask.tool == "WebFetch" ? "Can I open this page?" : "Can I do this? \(Agent.describe(ask.tool, ask.input, dir))").font(words(14, true)).lineLimit(3).fixedSize(horizontal: false, vertical: true)
    ScrollView { Text(Agent.inFull(ask)).font(.system(size: 12, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(8) }.frame(maxHeight: 150).fixedSize(horizontal: false, vertical: Agent.inFull(ask).count < 260).background(Color(0x1a1208).opacity(0.1))
    HStack(spacing: 9) { Button("Yes") { answer(.yes) }.buttonStyle(Slab(ground: Color(0x1a1208), ink: Color(0xffc53d))); if let a = ask.always { Button(a) { answer(.always) }.buttonStyle(Slab(ground: Color(0x1a1208).opacity(0.16), ink: Color(0x1a1208))) }; Button("No") { answer(.no) }.buttonStyle(Slab(ground: Color(0x1a1208).opacity(0.16), ink: Color(0x1a1208))) }
  }.foregroundStyle(Color(0x1a1208)).padding(13).frame(maxWidth: .infinity, alignment: .leading).background(Color(0xffc53d)) }
}

// ---- Their laptop: on the left what the project is, on the right your conversation ----

struct LaptopScreen: View {
  @ObservedObject var desk: Desk; let id: String; @ObservedObject var agent: Agent
  var body: some View {
    let p = desk.project(id) ?? Project(id: id, name: Projects.tidy((id as NSString).lastPathComponent)), b = Board(p.name), night = Color(blend(b.ground == 0xf4efe2 ? 0x1b3f8b : b.ground, 0x07080b, 0.86))
    GeometryReader { g in HStack(spacing: 0) { about(p, b).frame(width: g.size.width * 0.4); talk(p, b).frame(maxWidth: .infinity).background(night) } }
  }
  private func about(_ p: Project, _ b: Board) -> some View {
    let f = desk.facts[id], ink = Color(b.text)
    return VStack(alignment: .leading, spacing: 0) {
      Painted(text: p.name, size: 46, ink: b.letters, shade: b.shade).padding(.bottom, 8)
      Text(state(p)).font(words(13.5, true)).padding(.bottom, 12)
      ScrollView { VStack(alignment: .leading, spacing: 14) {
        if let f { if f.about.isEmpty { Text("Nobody wrote down what this is.").font(words(14.5)); Button("Ask them what it is") { desk.say(id, "Read this project without changing anything. Then tell me in about six short sentences what it is, who it is for, what works already, and what is unfinished.") }.buttonStyle(Slab(ground: Color(b.letters), ink: Color(b.ground))).disabled(agent.busy) } else { Text(f.about).font(words(14.5)).lineSpacing(3.5).textSelection(.enabled) }
          VStack(alignment: .leading, spacing: 9) {
            fact("Made with", f.made); fact("Files", f.files > 0 ? "\(f.files)" : ""); fact("Last change", f.file.map { "\($0), \(ago(f.changed))" } ?? "")
            fact("Commits", f.commits.prefix(3).map { "\($0.message), \(ago($0.time))" }.joined(separator: "\n")); fact("Not committed", f.unsaved > 0 ? "\(f.unsaved) file\(f.unsaved == 1 ? "" : "s")" : ""); fact("You last asked", f.lastAsked) }
        } else { Waiting(text: "Reading") } }.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 8) }.scrollIndicators(.automatic)
      HStack(spacing: 15) { Button(f?.hasSession == true ? "Open in Claude" : "Open in Terminal") { desk.openClaude(id) }; Button("Show folder") { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: id) } }.buttonStyle(Plain(ink: ink)).padding(.top, 10)
    }.foregroundStyle(ink).padding(EdgeInsets(top: 20, leading: 22, bottom: 17, trailing: 18)).frame(maxHeight: .infinity, alignment: .top).background(Color(b.ground))
  }
  private func fact(_ title: String, _ text: String) -> some View { Group { if !text.isEmpty { VStack(alignment: .leading, spacing: 1) { Text(title).font(words(11.5, true)).opacity(0.72); Text(text).font(words(13)).lineLimit(5).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) } } } }
  private func state(_ p: Project) -> String { p.needsYou ? "Waiting for your yes or no" : p.trouble != nil ? "Stopped by a problem" : p.status == .working ? "Typing now" : p.newHire ? "First day" : p.status == .asleep ? "Asleep since \(ago(p.last))" : "Last worked \(ago(p.last))" }
  private func talk(_ p: Project, _ b: Board) -> some View {
    let ink = Color(0xf2f1ee), mark = Color(b.ground == 0xf4efe2 ? 0xf0a51e : b.line == 0x1c3d7a || b.line == 0x1d3f73 ? b.ground : b.line)
    return VStack(alignment: .leading, spacing: 12) {
      HStack { if desk.elsewhere(id) { Text("Already typing in another window. A second Claude here could get in its way.").font(words(12.5)).foregroundStyle(Color(0xffc53d)) }; Spacer(); if !agent.log.isEmpty && !agent.busy { Button("Start over") { agent.fresh() }.buttonStyle(Plain(ink: ink.opacity(0.7))).help("Forget this conversation") }; Button("Back  esc") { desk.close() }.buttonStyle(Plain(ink: ink)) }
      if agent.log.isEmpty && !agent.busy { VStack(alignment: .leading, spacing: 6) { Spacer(); Text("What should \(p.name) do?").font(words(19, true)); Text("Claude works in this folder and asks you before it changes anything or runs a command.").font(words(13.5)).opacity(0.7).fixedSize(horizontal: false, vertical: true); Spacer() }.foregroundStyle(ink).frame(maxWidth: .infinity, alignment: .leading) } else { Talk(agent: agent, you: mark, ink: ink, name: p.name.count > 16 ? "Claude" : p.name) }
      if let a = agent.asks.first { AskBox(ask: a, dir: id) { agent.answer(a.id, $0) } }
      Composer(text: Binding(get: { desk.drafts[id] ?? "" }, set: { desk.drafts[id] = $0 }), hint: agent.log.isEmpty ? "Write the first task" : "Write to \(p.name.count > 24 ? "them" : p.name)", button: "Send", ink: ink, on: mark, off: Color(0x14100a), busy: agent.busy, send: { desk.say(id, desk.drafts[id] ?? "") }, stop: { agent.stop() }).padding(.top, 9).overlay(alignment: .top) { Rectangle().fill(ink.opacity(0.2)).frame(height: 1) }
    }.padding(EdgeInsets(top: 16, leading: 22, bottom: 14, trailing: 18))
  }
}

// ---- Your assistant: a normal chat with Claude ----

struct HelperPanel: View {
  @ObservedObject var desk: Desk; @ObservedObject var agent: Agent; private let ink = Color(0xf7efe4), gold = Color(0xe9b949)
  var body: some View { VStack(alignment: .leading, spacing: 12) {
    HStack(alignment: .firstTextBaseline, spacing: 14) { Painted(text: "Assistant", size: 34, ink: 0xe9b949, shade: 0x12050c, lines: 1); Spacer()
      Picker("Model", selection: Binding(get: { desk.model }, set: { desk.use($0) })) { Text("Usual model").tag(""); Text("Opus").tag("opus"); Text("Sonnet").tag("sonnet"); Text("Haiku").tag("haiku") }.labelsHidden().pickerStyle(.menu).fixedSize().disabled(agent.busy)
      if !desk.older.isEmpty { Menu("Earlier") { ForEach(Array(desk.older.enumerated()), id: \.offset) { k, t in Button(String((t.log.first { $0.who == .you }?.text ?? "Chat").prefix(60))) { desk.reopen(k) } } }.menuStyle(.button).buttonStyle(Plain(ink: ink)).fixedSize() }
      if !agent.log.isEmpty { Button("New chat") { desk.newChat() }.buttonStyle(Plain(ink: ink)) }; Button("Back  esc") { desk.close() }.buttonStyle(Plain(ink: ink)) }
    if agent.log.isEmpty && !agent.busy { VStack(alignment: .leading, spacing: 13) { Spacer(); Text("Ask anything. It is Claude, and it knows your projects.").font(words(18, true)).fixedSize(horizontal: false, vertical: true)
      ForEach(["Which project should I finish first, and why?", "What did I work on this week?", "Help me plan tomorrow"], id: \.self) { q in Button(q) { agent.say(q) }.buttonStyle(Plain(ink: gold)) }; Spacer() }.foregroundStyle(ink).frame(maxWidth: .infinity, alignment: .leading) } else { Talk(agent: agent, you: gold, ink: ink, name: "Claude", work: { desk.hand($0) }) }
    if let a = agent.asks.first { AskBox(ask: a, dir: agent.dir) { agent.answer(a.id, $0) } }
    Composer(text: Binding(get: { desk.drafts["assistant"] ?? "" }, set: { desk.drafts["assistant"] = $0 }), hint: "Write to Claude", button: "Send", ink: ink, on: gold, off: Color(0x1a1208), busy: agent.busy, send: { let t = desk.drafts["assistant"] ?? ""; desk.drafts["assistant"] = ""; agent.say(t.trimmingCharacters(in: .whitespacesAndNewlines)) }, stop: { agent.stop() }).padding(.top, 9).overlay(alignment: .top) { Rectangle().fill(ink.opacity(0.22)).frame(height: 1) }
  }.padding(EdgeInsets(top: 18, leading: 24, bottom: 15, trailing: 22)).background(Color(0x2a0d1b))
    .onDrop(of: [UTType.fileURL], isTargeted: nil) { items in for i in items { _ = i.loadObject(ofClass: URL.self) { u, _ in if let u { DispatchQueue.main.async { desk.drafts["assistant", default: ""] += (desk.drafts["assistant", default: ""].isEmpty ? "" : " ") + u.path + " " } } } }; return true } }
}

// ---- A new project starts with a letter ----

struct Letter: View {
  @ObservedObject var desk: Desk; @State private var height: CGFloat = 120
  private let ink = Color(0x1b2450), red = Color(0xb3261e)
  private var pitch: CGFloat { let f = NSFont(name: "KohinoorDevanagari-Regular", size: 15) ?? .systemFont(ofSize: 15); return NSLayoutManager().defaultLineHeight(for: f) }
  var body: some View {
    let folder = Projects.folder(for: desk.letterName), ready = !desk.letterName.trimmingCharacters(in: .whitespaces).isEmpty && !desk.letterJob.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .firstTextBaseline) { Text("DAFTAR").font(sign(44)).foregroundStyle(red); Spacer(); Text(Date(), format: .dateTime.day().month(.wide).year()).font(words(13)) }
      Rectangle().fill(red).frame(height: 3).padding(.top, 2).padding(.bottom, 20)
      Text("Appointment letter").font(words(21, true)).padding(.bottom, 16)
      Text("Name of the project").font(words(12.5, true)).opacity(0.75)
      Line(text: $desk.letterName, hint: "Chai order counter", size: 20, ink: NSColor(ink), focus: desk.letterName.isEmpty).frame(height: 30).padding(.vertical, 2).overlay(alignment: .bottom) { Rectangle().fill(ink.opacity(0.55)).frame(height: 1) }
      Text(folder.isEmpty ? "Gets its own folder in your home folder" : "Gets the folder ~/\(folder)").font(words(12)).opacity(0.65).padding(.top, 5).padding(.bottom, 16)
      Text("What it should do").font(words(12.5, true)).opacity(0.75)
      ScrollView { Writing(text: $desk.letterJob, hint: "Two or three sentences are enough. Say who it is for and what the first version must do.", size: 15, ink: NSColor(ink), focus: !desk.letterName.isEmpty, lines: true, gap: 26 - pitch, height: $height, send: { desk.hire() }).frame(height: max(136, height)).padding(.horizontal, -8)
        .background(alignment: .top) { Canvas { c, s in var y: CGFloat = 7 + 22; while y < s.height { c.fill(Path(CGRect(x: 0, y: y, width: s.width, height: 0.9)), with: .color(ink.opacity(0.17))); y += 26 } } } }.frame(height: 137)
      Text(desk.letterTrouble).font(words(13, true)).foregroundStyle(red).frame(minHeight: 20, alignment: .topLeading).fixedSize(horizontal: false, vertical: true)
      HStack(alignment: .center) {
        VStack(alignment: .leading, spacing: 5) { Text("Claude starts the moment you stamp this.").font(words(12.5)).opacity(0.75); Button("Put it away  esc") { desk.close() }.buttonStyle(Plain(ink: ink)) }; Spacer()
        Button { desk.hire() } label: { Stamp(down: desk.stamped) }.buttonStyle(.plain).disabled(!ready || desk.stamped).opacity(ready ? 1 : 0.35).keyboardShortcut(.return, modifiers: .command).help("Hire and start (⌘ Return)")
      }
    }.foregroundStyle(ink).padding(EdgeInsets(top: 26, leading: 34, bottom: 22, trailing: 34)).background(Color(0xfdfdfb)).rotationEffect(.degrees(-0.7)).shadow(color: .black.opacity(0.45), radius: 18, x: 6, y: 14)
  }
}
/// The rubber stamp. It comes down when you hire.
struct Stamp: View { let down: Bool
  var body: some View { ZStack { Circle().strokeBorder(lineWidth: 3); Circle().strokeBorder(lineWidth: 1.2).padding(6); VStack(spacing: -4) { Text("HIRE").font(sign(27)); Text("& START").font(sign(19)) } }.foregroundStyle(Color(0x5b2d9c)).frame(width: 96, height: 96).rotationEffect(.degrees(down ? -14 : -8)).scaleEffect(down ? 0.93 : 1).opacity(down ? 0.8 : 1).animation(.spring(response: 0.18, dampingFraction: 0.45), value: down).contentShape(Circle()) } }

// ---- The radio ----

struct RadioPanel: View {
  @ObservedObject var radio: Radio; let close: () -> Void; private let brass = Color(0xe6c27a), glow = Color(0xffb454)
  var body: some View { VStack(alignment: .leading, spacing: 12) {
    ZStack(alignment: .bottomLeading) { // the dial: turn it to a station
      Rectangle().fill(radio.playing ? glow : Color(0x5a3a1c)).animation(.easeOut(duration: 0.4), value: radio.playing)
      GeometryReader { g in let w = g.size.width / 4
        Canvas { c, s in for k in 0..<61 { let x = s.width * CGFloat(k) / 60; c.fill(Path(CGRect(x: x, y: s.height - (k % 5 == 0 ? 17 : 10), width: 1.4, height: k % 5 == 0 ? 17 : 10)), with: .color(Color(0x3a1706).opacity(0.75))) } }
        HStack(spacing: 0) { ForEach(Radio.Station.allCases, id: \.self) { s in Button { radio.choose(s) } label: { Text(s.name).font(sign(20)).foregroundStyle(Color(0x3a1706).opacity(radio.station == s ? 1 : 0.6)).frame(width: w, height: g.size.height - 18).contentShape(Rectangle()) }.buttonStyle(.plain).disabled(s == .spotify && !Radio.hasSpotify).opacity(s == .spotify && !Radio.hasSpotify ? 0.3 : 1) } }
        Rectangle().fill(Color(0xd01f16)).frame(width: 3, height: 25).offset(x: w * (CGFloat(radio.station.rawValue) + 0.5) - 1.5, y: g.size.height - 25).animation(.spring(response: 0.5, dampingFraction: 0.7), value: radio.station).allowsHitTesting(false) }
    }.frame(height: 66)
    HStack(spacing: 13) {
      if radio.station.rawValue > 1 { knob("backward.fill", "Previous") { radio.next(-1) } }; knob(radio.playing ? "pause.fill" : "play.fill", radio.playing ? "Pause" : "Play") { radio.toggle() }; if radio.station.rawValue > 1 { knob("forward.fill", "Next") { radio.next() } }
      Text(radio.trouble.isEmpty ? (radio.title.isEmpty ? "Off" : radio.title) : radio.trouble).font(words(14.5, true)).foregroundStyle(radio.trouble.isEmpty ? brass : Color(0xff9c7a)).lineLimit(2); Spacer(); Button("Back  esc", action: close).buttonStyle(Plain(ink: brass)) }
    if radio.station == .songs { ScrollView { LazyVStack(alignment: .leading, spacing: 0) { ForEach(Array(radio.songs.enumerated()), id: \.element.id) { k, s in Button { radio.play(k) } label: { HStack { Text(s.title).font(words(13.5, k == radio.current && radio.playing)); Spacer(); Text(s.artist).font(words(12)).opacity(0.7) }.lineLimit(1).foregroundStyle(k == radio.current && radio.playing ? glow : brass).padding(.vertical, 5).contentShape(Rectangle()) }.buttonStyle(.plain) } } }.frame(maxHeight: 130); Button("Use another folder") { radio.addFolder() }.buttonStyle(Plain(ink: brass)) }
  }.padding(18).background(Color(0x2b170b)).onExitCommand(perform: close) }
  private func knob(_ icon: String, _ name: String, _ act: @escaping () -> Void) -> some View { Button(action: act) { Image(systemName: icon).font(.system(size: 15, weight: .bold)).foregroundStyle(Color(0x2b170b)).frame(width: 38, height: 38).background(Circle().fill(brass)).contentShape(Circle()) }.buttonStyle(.plain).accessibilityLabel(name).help(name) }
}

// ---- Name boards at the entrance: go to anyone ----

struct Entrance: View {
  @ObservedObject var desk: Desk; var point: (String?) -> Void; @State private var text = ""; @State private var chosen = 0
  private var hits: [Project] { let q = text.trimmingCharacters(in: .whitespaces); return q.isEmpty ? desk.list : desk.list.filter { $0.name.localizedCaseInsensitiveContains(q) }.sorted { ($0.name.lowercased().hasPrefix(q.lowercased()) ? 0 : 1) < ($1.name.lowercased().hasPrefix(q.lowercased()) ? 0 : 1) } }
  var body: some View { VStack(spacing: 5) {
    Line(text: $text, hint: "Who do you want to see?", size: 19, ink: .white, move: { chosen = min(max(0, chosen + $0), max(0, hits.count - 1)) }, done: go).frame(height: 28).padding(EdgeInsets(top: 8, leading: 11, bottom: 9, trailing: 11))
    ScrollViewReader { reader in ScrollView { LazyVStack(spacing: 4) { ForEach(Array(hits.enumerated()), id: \.element.id) { k, p in let b = Board(p.name)
      Button { desk.open(.project(p.id)) } label: { HStack(alignment: .firstTextBaseline) { Painted(text: p.name, size: 25, ink: b.letters, shade: b.shade, lines: 1); Spacer(); Text(p.needsYou ? "needs you" : p.trouble != nil ? "stuck" : p.status == .working ? "typing now" : ago(p.last)).font(words(12.5, true)).foregroundStyle(Color(b.text)) }.padding(.horizontal, 13).frame(height: 40).background(Color(b.ground)).overlay(Rectangle().inset(by: 2).stroke(Color(b.line), lineWidth: k == chosen ? 3 : 0)).contentShape(Rectangle()) }.buttonStyle(.plain).id(p.id).onHover { if $0 { chosen = k } } } } }.onChange(of: chosen) { if hits.indices.contains(chosen) { reader.scrollTo(hits[chosen].id); point(hits[chosen].id) } } }
    if hits.isEmpty { Text("Nobody by that name works here.").font(words(14)).foregroundStyle(.white.opacity(0.8)).padding(16) }
  }.padding(7).background(Color(0x2e1a10)).onAppear { point(hits.first?.id) }.onDisappear { point(nil) }.onChange(of: text) { chosen = 0; point(hits.first?.id) } }
  private func go() { if hits.indices.contains(chosen) { desk.open(.project(hits[chosen].id)) } }
}

// ---- The switchboard ----

struct Switches: View {
  @ObservedObject var desk: Desk; @ObservedObject var radio: Radio; var stand: () -> Void
  var body: some View { HStack(alignment: .top, spacing: 7) {
    rocker("New project", "N", desk.spot == .letter) { desk.spot == .letter ? desk.close() : desk.open(.letter) }; rocker("Go to", "⌘K", desk.finding) { desk.finding.toggle() }; rocker("Assistant", "C", desk.spot == .helper) { desk.spot == .helper ? desk.close() : desk.open(.helper) }; rocker("Meeting", "M", desk.spot == .meeting) { desk.spot == .meeting ? desk.close() : desk.open(.meeting) }
    rocker("Radio", "R", radio.playing) { desk.spot == .radio ? desk.close() : desk.open(.radio) }; rocker("Chai", "T", false) { desk.open(.kettle) }; rocker(desk.spot == .walk ? "Sit down" : "Walk", "W", desk.spot == .walk) { desk.spot == .walk ? desk.go(.seat) : stand() }
    rocker("Settings", "⌘,", false) { NSApp.sendAction(#selector(AppDelegate.settings(_:)), to: nil, from: nil) }
    Regulator(level: $radio.level)
  }.padding(EdgeInsets(top: 9, leading: 13, bottom: 7, trailing: 11)).background(RoundedRectangle(cornerRadius: 7).fill(LinearGradient(colors: [Color(0xfbfaf6), Color(0xdedbd1)], startPoint: .top, endPoint: .bottom)).shadow(color: .black.opacity(0.5), radius: 7, y: 4)).overlay(RoundedRectangle(cornerRadius: 7).stroke(.white.opacity(0.7), lineWidth: 1)) }
  private func rocker(_ name: String, _ key: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
    Button { desk.speaker.play(.click); act() } label: { VStack(spacing: 4) {
      ZStack { RoundedRectangle(cornerRadius: 3).fill(Color(0xb9b5a8)); VStack(spacing: 0) { Rectangle().fill(LinearGradient(colors: on ? [Color(0xcfccc2), Color(0xefede6)] : [Color(0xffffff), Color(0xf2f0ea)], startPoint: .top, endPoint: .bottom)); Rectangle().fill(LinearGradient(colors: on ? [Color(0xffffff), Color(0xf4f2ec)] : [Color(0xe9e6dd), Color(0xc7c3b7)], startPoint: .top, endPoint: .bottom)) }.clipShape(RoundedRectangle(cornerRadius: 2)).padding(1.5); Rectangle().fill(on ? Color(0xe0281c) : Color(0x9a2a22).opacity(0.35)).frame(width: 9, height: 3).offset(y: -11); Text(key).font(words(10, true)).foregroundStyle(Color(0x4a463c)).offset(y: 8) }.frame(width: 31, height: 40)
      Text(name).font(words(10.5, true)).foregroundStyle(Color(0x2c2a24)).fixedSize() }.frame(minWidth: 52).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
  }
}
/// The fan regulator beside the switches sets how loud the office is.
struct Regulator: View { @Binding var level: Int; private func angle(_ k: Int) -> Double { -135 + Double(k) * 54 }
  var body: some View { VStack(spacing: 4) { ZStack { ForEach(0..<6, id: \.self) { k in Text("\(k)").font(words(8.5, true)).foregroundStyle(Color(0x4a463c)).offset(x: sin(angle(k) * .pi / 180) * 20, y: -cos(angle(k) * .pi / 180) * 18) }
    Circle().fill(LinearGradient(colors: [Color(0xfefefe), Color(0xbfbbae)], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 26, height: 26); Capsule().fill(Color(0x8a867a)).frame(width: 4, height: 22).rotationEffect(.degrees(angle(level))) }.frame(width: 48, height: 40).contentShape(Rectangle()).onTapGesture { level = (level + 1) % 6 }.gesture(DragGesture(minimumDistance: 3).onChanged { v in let a = atan2(v.location.x - 24, 20 - v.location.y) * 180 / .pi; level = min(5, max(0, Int(((a + 135) / 54).rounded()))) }); Text("Sound").font(words(10.5, true)).foregroundStyle(Color(0x2c2a24)) }.accessibilityElement(children: .ignore).accessibilityLabel("Sound").accessibilityValue("\(level) of 5").accessibilityAdjustableAction { level = min(5, max(0, level + ($0 == .increment ? 1 : -1))) } }
}
