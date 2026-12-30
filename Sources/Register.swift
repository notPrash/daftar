import SwiftUI

/// The minutes register lies open in front of you. On the left page is what is being said, on the right who could speak next.
struct Register: View {
  @ObservedObject var desk: Desk; @ObservedObject var meeting: Meeting; @ObservedObject var talker: Talker; @State private var topic = ""; @State private var project = ""; @State private var ask = ""; @State private var fact = ""; @State private var height: CGFloat = 60
  private let ink = Color(0x1d2433), rule = Color(0x8fb1d9), red = Color(0xd2433a), paper = Color(0xfaf7ee), step: CGFloat = 25, margin: CGFloat = 92
  private static let now = UUID() // the page being written
  private func colour(_ k: Int) -> Color { Color(Meeting.team[k].ink) }
  private var on: Bool { !meeting.minutes.entries.isEmpty }

  var body: some View { VStack(alignment: .leading, spacing: 0) {
    tabs.frame(height: 28)
    GeometryReader { g in HStack(spacing: 0) {
      Group { if !on { start } else if desk.whole { everything } else { turn } }.frame(width: g.size.width * 0.56, height: g.size.height).background(paper)
      LinearGradient(colors: [.black.opacity(0.16), .black.opacity(0.02), .black.opacity(0.1)], startPoint: .leading, endPoint: .trailing).frame(width: 16).background(paper)
      let high = min(53, max(33, (g.size.height - 104) / 4)); VStack(alignment: .leading, spacing: 8) { head; if !on { people(high) } else if desk.asking >= 0 { person(desk.asking, high) } else { table(high) } }.padding(EdgeInsets(top: 9, leading: 12, bottom: 9, trailing: 18)).frame(maxWidth: .infinity, alignment: .topLeading).frame(height: g.size.height, alignment: .topLeading).background(paper).clipped()
    } }.padding(EdgeInsets(top: 5, leading: 7, bottom: 7, trailing: 7)).background(Rectangle().fill(Color(0x2c473b)).shadow(color: .black.opacity(0.4), radius: 12, y: 5)) // bound in green cloth
  }.foregroundStyle(ink).environment(\.colorScheme, .light) }

  // ---- Index tabs: one for every turn, in the speaker's colour ----

  private var tabs: some View { ScrollViewReader { r in ScrollView(.horizontal, showsIndicators: false) { HStack(alignment: .bottom, spacing: 3) {
    ForEach(Array(meeting.turns.enumerated()), id: \.element.id) { n, t in let open = meeting.shown?.id == t.id
      Button { meeting.reading = t.id; desk.whole = false } label: { HStack(spacing: 5) { Text(Meeting.team[t.who].name).font(words(11.5, true)); if t.sheet != nil { Rectangle().stroke(lineWidth: 1.4).frame(width: 10, height: 7) } }.foregroundStyle(.white).padding(.horizontal, 10).frame(height: open ? 27 : 22).background(UnevenRoundedRectangle(topLeadingRadius: 5, topTrailingRadius: 5).fill(t.trouble ? Color(0x77716a) : colour(t.who))).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Turn \(n + 1), \(Meeting.team[t.who].name)").accessibilityAddTraits(open ? .isSelected : []).id(t.id) }
    if let k = meeting.floor ?? (meeting.opening && meeting.turns.isEmpty ? Meeting.chair : nil) { Button { meeting.reading = nil; desk.whole = false } label: { Text(Meeting.team[k].name + "…").font(words(11.5, true)).foregroundStyle(.white).padding(.horizontal, 10).frame(height: meeting.shown == nil ? 27 : 22).background(UnevenRoundedRectangle(topLeadingRadius: 5, topTrailingRadius: 5).fill(colour(k))) }.buttonStyle(.plain).id("now") }
  }.padding(.leading, 16).frame(height: 28, alignment: .bottom) }.onChange(of: meeting.turns.count) { if let l = meeting.turns.last { r.scrollTo(l.id, anchor: .trailing) } }.onChange(of: meeting.busy) { if meeting.busy { r.scrollTo("now", anchor: .trailing) } } } }

  // ---- The left page ----

  private var lines: some View { Canvas { c, s in var y = step + 5; while y < s.height { c.fill(Path(CGRect(x: 0, y: y, width: s.width, height: 0.8)), with: .color(rule.opacity(0.6))); y += step }; c.fill(Path(CGRect(x: margin, y: 0, width: 1.2, height: s.height)), with: .color(red.opacity(0.6))) }.allowsHitTesting(false).accessibilityHidden(true) }
  private var start: some View { VStack(alignment: .leading, spacing: 9) {
    Text("What do you want to make?").font(words(21, true)); Text("Tell it like you would tell a friend. Then you decide who speaks, and what about.").font(words(13.5)).opacity(0.75).fixedSize(horizontal: false, vertical: true)
    Writing(text: $topic, hint: "An app that…", size: 16, ink: NSColor(ink), height: $height, send: go).frame(minHeight: 60, maxHeight: .infinity).background(.white).overlay(Rectangle().stroke(rule))
    HStack(spacing: 12) { Picker("About", selection: $project) { Text("Something new").tag(""); ForEach(desk.list) { Text($0.name).tag($0.id) } }.font(words(13)).fixedSize(); Spacer(); Button("Start the meeting", action: go).buttonStyle(Slab(ground: ink, ink: .white, size: 14)).disabled(topic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).opacity(topic.isEmpty ? 0.45 : 1) }
  }.padding(EdgeInsets(top: 13, leading: 20, bottom: 13, trailing: 16)) }
  private func go() { let t = topic.trimmingCharacters(in: .whitespacesAndNewlines); if !t.isEmpty { desk.discuss(t, project.isEmpty ? nil : project); topic = "" } }

  /// One turn: what you asked, and what they said.
  private var turn: some View { let e = meeting.minutes.entries, t = meeting.shown, k = t?.who ?? meeting.floor ?? Meeting.chair, i = t.flatMap { x in e.firstIndex { $0.id == x.id } } ?? e.count, asked = i > 0 && e[i - 1].who < 0 ? e[i - 1].text : ""
    return VStack(spacing: 0) {
      Following(yours: 0, ink: ink, paper: .white, reads: t?.id ?? Self.now) { VStack(alignment: .leading, spacing: 0) {
        if !asked.isEmpty { line(-1, asked) }
        if let t { line(k, Meeting.tidy(t.text) + (t.cut == true ? " …" : ""), trouble: t.trouble, mark: talker.who == k ? talker.sentence : "") } else if !meeting.live.isEmpty { line(k, meeting.live, mark: talker.who == k ? talker.sentence : "") }
        if t == nil { HStack(spacing: 0) { Color.clear.frame(width: margin + 12, height: step); Waiting(text: now(k)).opacity(0.6) } }
        Color.clear.frame(height: step)
      }.padding(.top, 6).frame(maxWidth: .infinity, alignment: .leading).background(alignment: .topLeading) { GeometryReader { g in lines.frame(height: max(g.size.height, 900)) } } }
      if let t, !t.trouble { HStack(spacing: 9) { if let s = t.sheet { Button("Look at the \(s.kind.name)") { desk.enlarged = true }.buttonStyle(Slab(ground: colour(k), ink: .white)) }; if t.sheet?.kind == .decision || t.text.contains("BRIEF:"), meeting.plan != nil { Button("Start this project") { desk.startFromMeeting() }.buttonStyle(Slab(ground: Color(0x5b2d9c), ink: .white)) }; Spacer(); if desk.wish.talk && !meeting.busy && talker.who == nil { Button("Say it again") { talker.say(k, Meeting.tidy(t.text)) }.buttonStyle(Plain(ink: ink)) }; CopyButton(text: Meeting.tidy(t.text)) }.padding(EdgeInsets(top: 7, leading: margin + 12, bottom: 8, trailing: 12)).background(paper) }
      else if t?.trouble == true { HStack { Button("Ask \(Meeting.team[k].name) again") { again(i) }.buttonStyle(Slab(ground: ink, ink: .white)); Spacer() }.padding(EdgeInsets(top: 7, leading: margin + 12, bottom: 8, trailing: 12)).background(paper) } } }
  private func now(_ k: Int) -> String { let n = Meeting.team[k].name; return meeting.opening ? "\(n) is opening the meeting" : meeting.looking.map { "Looking up “\($0)”" } ?? (meeting.drawing ? "\(n) is drawing it for the screen" : meeting.live.isEmpty ? "\(n) is thinking" : "") }
  private func again(_ i: Int) { let e = meeting.minutes.entries; if i > 1, let k = e[i - 1].to, let m = e[i - 1].move { meeting.give(k, m, m == .question ? String(e[i - 1].text.dropFirst(Meeting.team[k].name.count + 2)) : "") } else { let t = meeting.minutes.topic, p = desk.list.first { $0.name == meeting.minutes.about }?.id; desk.discuss(t, p) } }
  private var everything: some View { VStack(spacing: 0) { Following(yours: meeting.minutes.entries.filter { $0.who < 0 }.count, ink: ink, paper: .white) { VStack(alignment: .leading, spacing: 0) {
    ForEach(meeting.minutes.entries) { e in line(e.who, Meeting.tidy(e.text) + (e.cut == true ? " …" : ""), trouble: e.trouble, tight: e.sheet != nil); if let s = e.sheet { Button("Look at the \(s.kind.name)") { meeting.reading = e.id; desk.enlarged = true }.buttonStyle(Slab(ground: colour(e.who), ink: .white, size: 12)).padding(.leading, margin + 12).frame(height: step * 2, alignment: .center).padding(.bottom, step) } }; if let k = meeting.floor, !meeting.live.isEmpty { line(k, meeting.live) }; Color.clear.frame(height: step)
  }.padding(.top, 6).frame(maxWidth: .infinity, alignment: .leading).background(alignment: .topLeading) { GeometryReader { g in lines.frame(height: max(g.size.height, 1500)) } } }
    HStack { Text(meeting.minutes.date, format: .dateTime.day().month(.wide).year()).font(words(12)).opacity(0.7); Spacer(); CopyButton(text: meeting.minutes.entries.map { "\($0.who < 0 ? "You" : Meeting.team[$0.who].name): \(Meeting.tidy($0.text))" }.joined(separator: "\n\n")) }.padding(.horizontal, 16).padding(.vertical, 5).background(paper) } }
  private func line(_ who: Int, _ text: String, trouble: Bool = false, tight: Bool = false, mark: String = "") -> some View { HStack(alignment: .top, spacing: 24) {
    VStack(alignment: .trailing, spacing: 0) { Text(who < 0 ? "You" : Meeting.team[who].name).font(words(13.5, true)).frame(height: step); if who >= 0 { Text(Meeting.team[who].job).font(words(11)).opacity(0.75).frame(height: step * 0.6, alignment: .top) } }.lineLimit(1).foregroundStyle(who < 0 ? ink : colour(who)).frame(width: margin - 12, alignment: .trailing)
    Ruled(text: text, step: step, ink: trouble ? red : ink, bold: who < 0, mark: mark) }.padding(.trailing, 16).padding(.bottom, who < 0 || tight ? 0 : step) }

  // ---- The right page ----

  private var head: some View { HStack(spacing: 11) {
    Text(!on ? "At the table" : talker.who.map { "\(Meeting.team[$0].name) is speaking" } ?? (meeting.opening ? "The meeting is opening" : meeting.floor.map { "\(Meeting.team[$0].name) has the floor" }) ?? (meeting.heard.isEmpty ? "Who should speak first?" : "Who should speak next?")).font(words(14.5, true)).lineLimit(1).minimumScaleFactor(0.75)
    if meeting.busy || talker.who != nil { Button("Stop") { meeting.stop() }.buttonStyle(Slab(ground: red, ink: .white, size: 11.5)) }; Spacer(minLength: 0)
    Button { desk.wish.talk.toggle() } label: { Image(systemName: desk.wish.talk ? "speaker.wave.2.fill" : "speaker.slash.fill").font(.system(size: 12)).frame(width: 20, height: 18).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel("Voices").accessibilityValue(desk.wish.talk ? "on" : "off").help(desk.wish.talk ? "Switch the voices off" : "Let them speak aloud")
    if on || !meeting.past.isEmpty { Menu("Minutes") { if on { Button(desk.whole ? "Show one turn" : "Read all of it") { desk.whole.toggle() }; Button("New topic") { desk.whole = false; desk.asking = -1; meeting.clear() } }; if !meeting.past.isEmpty { Section("Earlier meetings") { ForEach(meeting.past.prefix(20)) { m in Button(String(m.topic.prefix(60))) { desk.asking = -1; meeting.open(m) } } } } }.menuStyle(.button).buttonStyle(Plain(ink: ink)).fixedSize() }
    Button("Leave  esc") { desk.close() }.buttonStyle(Plain(ink: ink)) } }
  private func grid<C: View>(@ViewBuilder _ cell: @escaping (Int) -> C) -> some View { LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 5) { ForEach(0..<7, id: \.self) { cell($0) } } }
  private func card(_ k: Int, _ text: String, _ state: String, _ high: CGFloat, dim: Bool = false) -> some View { let m = Meeting.team[k], has = meeting.floor == k || meeting.opening && k == Meeting.chair
    return HStack(alignment: .top, spacing: 8) { Rectangle().fill(colour(k)).frame(width: has ? 7 : 3); VStack(alignment: .leading, spacing: 0) { HStack(spacing: 5) { Text(m.name).font(words(13, true)).foregroundStyle(colour(k)); Text(m.job).font(words(11)).opacity(0.6); Spacer(minLength: 0); Text(state).font(words(10.5, true)).opacity(0.6) }.lineLimit(1); Text(text).font(words(12.5)).lineLimit(high < 49 ? 1 : 2).multilineTextAlignment(.leading).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) } }.frame(height: high).background(has ? colour(k).opacity(0.13) : .clear).opacity(dim ? 0.45 : 1).contentShape(Rectangle()) }
  private func people(_ high: CGFloat) -> some View { VStack(alignment: .leading, spacing: 8) { grid { card($0, Meeting.team[$0].usual, "", high) }; Spacer(minLength: 0); Text("Only the person you give the floor to answers. That is quicker, and lighter on your Claude plan.").font(words(12)).opacity(0.65).fixedSize(horizontal: false, vertical: true) } }
  private func table(_ high: CGFloat) -> some View { VStack(alignment: .leading, spacing: 7) {
    grid { k in Button { desk.asking = k } label: { card(k, k == Meeting.chair && meeting.heard.count > 1 ? "Shall I sum up what we have?" : meeting.gist(k) ?? meeting.offer(k), meeting.floor == k ? "speaking" : meeting.skipped.contains(k) ? "waits" : meeting.heard.contains(k) ? "spoke" : "", high, dim: meeting.skipped.contains(k)) }.buttonStyle(.plain).accessibilityLabel("\(Meeting.team[k].name), \(Meeting.team[k].job). \(meeting.offer(k))").help("Press \(k + 1)") }
    Spacer(minLength: 0); HStack(spacing: 8) { Line(text: $fact, hint: "Tell everyone something. Nobody answers.", size: 12.5, ink: NSColor(ink), focus: false, done: { let t = fact.trimmingCharacters(in: .whitespacesAndNewlines); if !t.isEmpty { meeting.tell(t); fact = ""; desk.toRoom(); desk.note("Everyone knows") } }).frame(height: 20).padding(.horizontal, 8).padding(.vertical, 4).background(.white).overlay(Rectangle().stroke(rule)) } } }

  /// One person, and what you can ask of them.
  private func person(_ k: Int, _ high: CGFloat) -> some View { let m = Meeting.team[k], c = colour(k), others = meeting.heard.subtracting([k]).sorted(), last = meeting.turns.last { $0.who != k && $0.move != nil }?.who, sums = k == Meeting.chair && !meeting.heard.isEmpty
    func act(_ t: String, main: Bool = false, _ v: Meeting.Move, to: Int? = nil) -> some View { Button(t) { desk.asking = -1; meeting.give(k, v, to: to) }.buttonStyle(Slab(ground: main ? c : c.opacity(0.16), ink: main ? .white : ink, size: 12.5)) }
    return VStack(alignment: .leading, spacing: 9) {
      HStack(alignment: .firstTextBaseline, spacing: 8) { Text(m.name).font(sign(27)).foregroundStyle(c); Text(m.job).font(words(12.5)).opacity(0.65); Spacer(); Button("Everyone") { desk.asking = -1 }.buttonStyle(Plain(ink: ink)) }
      Text(meeting.offer(k)).font(words(high < 49 ? 13 : 14)).lineLimit(high < 49 ? 2 : 4).fixedSize(horizontal: false, vertical: true)
      Flow { if sums { act("Sum it up", main: true, .conclude); act("Your view", .floor) } else { act("Give the floor", main: true, .floor) }; act("Detailed plan", .detail); if !sums { act("An example", .example) }; act("What speaks against it?", .challenge); if let last { if others.count > 1 { Menu("Answer…") { ForEach(others, id: \.self) { o in Button("Answer \(Meeting.team[o].name)") { desk.asking = -1; meeting.give(k, .respond, to: o) } } }.menuStyle(.button).buttonStyle(Slab(ground: c.opacity(0.16), ink: ink, size: 12.5)).fixedSize() } else { act("Answer \(Meeting.team[last].name)", .respond, to: last) } }; if k != Meeting.chair && !meeting.skipped.contains(k) { Button("Not now") { meeting.skip(k); desk.asking = -1 }.buttonStyle(Plain(ink: ink)).padding(7) } }
      Spacer(minLength: 0); Composer(text: $ask, hint: "Ask \(m.name) something", button: "Ask", ink: ink, on: c, off: .white, nsInk: NSColor(ink), focus: false, send: { let t = ask.trimmingCharacters(in: .whitespacesAndNewlines); ask = ""; desk.asking = -1; desk.toRoom(); meeting.give(k, .question, t) }).background(.white).overlay(Rectangle().stroke(rule))
    }.lineLimit(4) }
}

/// Buttons next to each other, on as many lines as they need.
struct Flow: Layout { var gap: CGFloat = 7
  private func lay(_ all: Subviews, _ wide: CGFloat) -> (spots: [CGPoint], size: CGSize) { var x: CGFloat = 0, y: CGFloat = 0, tall: CGFloat = 0, most: CGFloat = 0, spots: [CGPoint] = []; for v in all { let s = v.sizeThatFits(.unspecified); if x > 0 && x + s.width > wide { x = 0; y += tall + gap; tall = 0 }; spots.append(CGPoint(x: x, y: y)); x += s.width + gap; tall = max(tall, s.height); most = max(most, x - gap) }; return (spots, CGSize(width: most, height: y + tall)) }
  func sizeThatFits(proposal p: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { lay(subviews, p.width ?? 1000).size }
  func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) { for (v, q) in zip(subviews, lay(subviews, b.width).spots) { v.place(at: CGPoint(x: b.minX + q.x, y: b.minY + q.y), proposal: .unspecified) } }
}

/// Text that sits on the lines of the register.
struct Ruled: View { let text: String, step: CGFloat, ink: Color, bold: Bool; var mark = "" // mark: the sentence that can be heard right now
  var body: some View { let lines = text.replacingOccurrences(of: "\n\n+", with: "\n", options: .regularExpression).components(separatedBy: "\n").map { $0.replacingOccurrences(of: "^\\s*#+ *", with: "", options: .regularExpression).replacingOccurrences(of: "^\\s*[*-] +", with: "• ", options: .regularExpression) }
    var all = lines.enumerated().reduce(into: AttributedString()) { $0 += Marked.inline($1.element) + AttributedString($1.offset < lines.count - 1 ? "\n" : "") }
    if !mark.isEmpty, let r = all.range(of: String(Marked.inline(mark.replacingOccurrences(of: "^\\s*[-*•] +", with: "", options: .regularExpression)).characters)) { all[r].backgroundColor = Color(0xf7dc7a) }
    return RuledText(text: all, step: step, ink: ink, bold: bold).frame(maxWidth: .infinity, alignment: .leading) } }
struct RuledText: View { let text: AttributedString, step: CGFloat, ink: Color, bold: Bool
  var body: some View { let f = NSFont(name: bold ? bookFont : "KohinoorDevanagari-Regular", size: 14.5) ?? .systemFont(ofSize: 14.5), high = f.ascender - f.descender; Text(text).font(words(14.5, bold)).foregroundStyle(ink).lineSpacing(max(0, step - high)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).padding(.top, (step - high) / 2 + 2) } }

/// What hangs on the wall, held in front of you.
struct SheetView: View {
  let sheet: Sheet, close: () -> Void; @State private var picture: CGImage?; private let brass = Color(0xe6c27a)
  var body: some View { GeometryReader { g in let w = min(g.size.width - 60, (g.size.height - 100) * 1.6); ZStack { Button(action: close) { Color.black.opacity(0.5) }.buttonStyle(.plain).accessibilityHidden(true); paper.frame(width: w, height: w / 1.6 + 40) }.frame(width: g.size.width, height: g.size.height) } }
  private var paper: some View { VStack(spacing: 0) {
    ZStack { Color(0xfaf5e8); if let picture { Image(decorative: picture, scale: 1).resizable().interpolation(.high) } }.aspectRatio(1.6, contentMode: .fit).accessibilityElement(children: .ignore).accessibilityLabel(sheet.aloud)
    HStack(spacing: 14) { if !sheet.links.isEmpty { Text("Sources").font(words(12)).opacity(0.7); ForEach(sheet.links, id: \.name) { l in Button(l.name) { NSWorkspace.shared.open(l.url) }.buttonStyle(Plain(ink: brass)).help(l.url.absoluteString) } }; Spacer(minLength: 0); Button("Copy picture") { if let p = sheet.picture(2048) { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([NSImage(cgImage: p, size: NSSize(width: 1024, height: 640))]) } }.buttonStyle(Plain(ink: brass)); Button("Close  esc", action: close).buttonStyle(Plain(ink: brass)) }.lineLimit(1).foregroundStyle(brass).padding(.horizontal, 16).frame(height: 40)
  }.background(Rectangle().fill(Color(0x2b170b)).shadow(color: .black.opacity(0.5), radius: 22, y: 10)).task(id: sheet.json) { let s = sheet; picture = await Task.detached { s.picture(2048) }.value } }
}
