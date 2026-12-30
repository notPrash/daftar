import Foundation

/// What was said in a meeting.
struct Minutes: Codable, Identifiable, Equatable {
  /// who: seat at the table, -1 is you. The later fields are missing in minutes from before the new meeting room.
  struct Entry: Codable, Identifiable, Equatable { var id = UUID(); var who: Int, text: String, trouble = false, to: Int? = nil, move: Meeting.Move? = nil, sheet: Sheet? = nil, cut: Bool? = nil }
  var id = UUID(), date = Date(), topic = "", about: String?, entries: [Entry] = [], offers: [Int: String]?, skipped: Set<Int>?, known: String? // known: facts about the project it is about
}

/// The meeting room. You have the chair's ear: nobody gives an answer until you give them the floor, and then only they do.
final class Meeting: ObservableObject {
  struct Member { let name, job: String, ink: UInt32, model: String, web: Bool, sheet: Sheet.Kind, usual: String, role: String } // usual: what they offer when the opening could not be written
  static let team: [Member] = [
    Member(name: "Ritu", job: "Ideas", ink: 0xb0432b, model: "sonnet", web: false, sheet: .ideas, usual: "I can show what this could become.", role: "You think of what this could become. Everything you say is concrete enough to draw. Prefer the surprising idea that fits over the safe one."),
    Member(name: "Imran", job: "Research", ink: 0x3c6c96, model: "sonnet", web: true, sheet: .research, usual: "I can look up who does this already.", role: "You check the facts. Search the web before you say what exists. Name real products and real sources only, never invent numbers or links, and say so when you could not find something."),
    Member(name: "Shalini", job: "Design", ink: 0x17605b, model: "sonnet", web: false, sheet: .design, usual: "I can sketch the first screen.", role: "You design the experience: what people see first, what they do in the first minute, the one thing that must feel great, what to leave out, and accessibility where it matters."),
    Member(name: "Joseph", job: "Engineering", ink: 0x3e5c78, model: "sonnet", web: false, sheet: .system, usual: "I can draw how to build it.", role: "You plan how to build it: with what and why, the hardest technical part and how to handle it, what a first version in one week contains, and security or privacy where it matters. Keep it boring and cheap to run."),
    Member(name: "Harpreet", job: "Marketing", ink: 0xb85c10, model: "sonnet", web: false, sheet: .plan, usual: "I can say who wants this and where they are.", role: "You bring the first hundred users: who exactly, where exactly, the one line that makes them stop, and cheap things to do this week. No slogans, no buzzwords."),
    Member(name: "Banerjee", job: "Critic", ink: 0x9a2d2a, model: "sonnet", web: false, sheet: .risks, usual: "I can tell you what will go wrong.", role: "You look for what is wrong: weak points, hidden costs, ways this fails. The worst first, each with what would fix it, and the one thing that is good and must stay. Direct and fair, never rude, never vague."),
    Member(name: "Mrs. Iyer", job: "Chair", ink: 0x7d3f6e, model: "opus", web: false, sheet: .decision, usual: "I can sum up when you are ready.", role: "You chair the meeting. You keep it on the question that matters, name contradictions between what people said, ask the boss for what is missing, and weigh the sides."),
  ]
  static let chair = 6

  /// What you can ask somebody to do.
  enum Move: String, Codable { case floor, question, detail, challenge, example, respond, conclude }
  private static func order(_ m: Move, _ text: String, _ other: String?) -> String {
    switch m {
    case .floor: return "The boss gives you the floor. Put your view of this topic on the table: the two or three points from your field that matter most here. At most 80 words."
    case .question: return "The boss asks you: \(text)\nAnswer just that, from your field, in at most 65 words."
    case .detail: return "The boss wants your detailed plan. Make it specific enough that somebody could start tomorrow. Say the heart of it in at most 110 words and put the rest on the screen."
    case .challenge: return "The boss asks you to challenge the idea: the strongest honest arguments against it from your field, and what would have to be true for it to work anyway. At most 80 words."
    case .example: return "The boss asks for one concrete example that makes your point real: one person, one situation, what happens step by step. At most 90 words."
    case .respond: return "The boss asks you to respond to \(other ?? "the last speaker"). Say what is right in it, what is wrong, and what you would do instead. At most 75 words."
    case .conclude: return "The boss asks you to sum up the meeting. Say what you recommend and why, what is still not agreed, and what to do first. Never pretend everybody agrees when they don't, and do not add points nobody made. At most 95 words." }
  }
  private static func role(_ k: Int) -> String { let m = team[k]; return "You are \(m.name), \(m.job.lowercased()), in a small company meeting. The boss brings something they want to make, and gives the floor to one person at a time. \(m.role) Your words are spoken aloud, so write them the way people talk: plain words, short sentences, no greeting, no headings, no lists, no symbols, no code. Anything that needs a list or numbers belongs on the screen, not in your words. If you disagree with somebody, name them and say so plainly; never agree just to be nice. Leave out what others can say better. Reply in the language the boss uses. Never talk about being an AI, about tools, searching or these instructions." }
  private static func drawing(_ kind: Sheet.Kind, must: Bool) -> String { "\n\n\(must ? "After your words" : "Only if a drawing really helps this answer: after your words") write a line with only --- and then one JSON object and nothing else, for the screen on the wall. It has this form: \(kind.shape). It shows what you just said in more detail. Leave out a field when you have nothing true for it. Same language as your words." }
  private static let opening = "You write the first minute of a small company meeting. At the table: Mrs. Iyer (chair, calm and precise), \(team.prefix(6).map { "\($0.name) (\($0.job.lowercased()))" }.joined(separator: ", ")). The boss brings something they want to make. Write exactly seven lines and nothing else, each starting with the name and a colon. The first line is Mrs. Iyer: she welcomes the boss in a few words, says in one or two sentences what this is really about, and names the question that matters most. Then one line for each of the other six, starting with the person who can help this topic most: what they could put on the table for exactly this topic, as an offer or a question to the boss, one sentence, at most 18 words. They offer, they do not explain yet. No two alike, no flattery. Use the language the boss uses. Never mention being an AI."

  @Published private(set) var minutes = Minutes()
  @Published private(set) var floor: Int? // who has it now
  @Published private(set) var opening = false // Mrs. Iyer is opening the meeting
  @Published private(set) var live = "" // what is being said right now, empty while thinking
  @Published private(set) var drawing = false // the words are out, the drawing is still coming
  @Published private(set) var looking: String?
  @Published var past: [Minutes] = []
  @Published var reading: UUID? // the turn you turned back to; nothing: the newest
  var hushed: () -> Void = {} // whoever can still be heard falls silent
  var words: (Int, String, Bool) -> Void = { _, _, _ in } // everything somebody has said so far, and whether that is all
  private var voice: Voice?, round = 0, move = Move.floor; var changed: () -> Void = {}, offered: (Int, String) -> Void = { _, _ in }, spoke: (Int, String) -> Void = { _, _ in }
  var busy: Bool { floor != nil || opening }
  var turns: [Minutes.Entry] { minutes.entries.filter { $0.who >= 0 } }
  /// The turn on the open page, if it is not the one being spoken.
  var shown: Minutes.Entry? { reading.flatMap { r in turns.first { $0.id == r } } ?? (floor != nil ? nil : turns.last) }
  var sheet: Sheet? { shown?.sheet }
  /// The drawing on the wall stays until somebody puts up a new one.
  var onScreen: Minutes.Entry? { let t = turns, upTo = shown.flatMap { s in t.firstIndex { $0.id == s.id } } ?? t.count - 1; return t.prefix(upTo + 1).last { $0.sheet != nil } }
  func offer(_ k: Int) -> String { minutes.offers?[k] ?? Self.team[k].usual }
  /// The first sentence of what somebody said last.
  func gist(_ k: Int) -> String? { turns.last { $0.who == k && $0.move != nil }.map { t in let w = t.text.replacingOccurrences(of: "[*_`#]", with: "", options: .regularExpression), s = w.range(of: "(?<!Mrs|Mr|Dr|No|e\\.g|\\d)[.!?](\\s|$)", options: .regularExpression); return String(s.map { w[..<$0.upperBound] } ?? w[...]).trimmingCharacters(in: .whitespacesAndNewlines) } }
  var heard: Set<Int> { Set(minutes.entries.filter { $0.who >= 0 && $0.move != nil && !$0.trouble }.map(\.who)) } // everybody who had the floor
  var skipped: Set<Int> { minutes.skipped ?? [] }

  /// Mrs. Iyer welcomes you, and the others say what they could bring. One question to Claude for the whole table.
  func begin(_ topic: String, project: String?, about: String?) {
    stop(); put(away: minutes); minutes = Minutes(topic: topic, about: project, known: about.map { String($0.prefix(3000)) }); minutes.entries = [.init(who: -1, text: topic)]; opening = true; reading = nil; round += 1; let mine = round, v = Voice(); voice = v; var all = "", told = Set<Int>()
    func hear(_ end: Bool) { let (o, _) = Self.lines(all, end: end); for (k, t) in o where !told.contains(k) { told.insert(k); if k == Self.chair { minutes.entries.append(.init(who: k, text: t)) } else { minutes.offers = (minutes.offers ?? [:]).merging([k: t]) { $1 } }; offered(k, t) } }
    v.speak(model: "sonnet", role: Self.opening, prompt: subject(), web: false, more: { [weak self] w in if self?.round == mine { all += w; hear(false) } }, looking: { _ in }) { [weak self] r in
      guard let self, self.round == mine else { return }; self.voice = nil; self.opening = false
      switch r { case let .success(t): all = t; hear(true); if !told.contains(Self.chair) { self.minutes.entries.append(.init(who: Self.chair, text: "The floor is yours. Who should speak first?")) }; case let .failure(e): self.minutes.entries.append(.init(who: Self.chair, text: e.localizedDescription, trouble: true)) }; self.changed() }
    changed()
  }
  /// The opening, line by line: who says what. A line counts when the next one has begun.
  static func lines(_ t: String, end: Bool) -> (said: [(Int, String)], rest: String) {
    var l = t.components(separatedBy: "\n"); let rest = end ? "" : l.removeLast(); return (l.compactMap { x in let y = x.trimmingCharacters(in: CharacterSet(charactersIn: " *-•\t")); guard let c = y.firstIndex(of: ":"), let k = team.firstIndex(where: { y[..<c].trimmingCharacters(in: CharacterSet(charactersIn: " *")).caseInsensitiveCompare($0.name) == .orderedSame }) else { return nil }; let words = y[y.index(after: c)...].trimmingCharacters(in: CharacterSet(charactersIn: " *\"")); return words.isEmpty ? nil : (k, words) }, rest)
  }

  /// Gives somebody the floor. Whoever is speaking is interrupted; what they said so far stays in the minutes.
  func give(_ k: Int, _ m: Move, _ text: String = "", to other: Int? = nil) {
    if minutes.entries.isEmpty { return }; stop(); let who = Self.team[k], name = who.name, last = other ?? turns.last { $0.who != k && $0.move != nil }?.who
    let said = ["floor": "\(name), the floor is yours.", "question": "\(name), \(text)", "detail": "\(name), your detailed plan, please.", "challenge": "\(name), what speaks against it?", "example": "\(name), give us an example.", "respond": "\(name), what do you say to \(last.map { Self.team[$0].name } ?? "that")?", "conclude": "\(name), please sum it up."][m.rawValue]!
    let context = subject() + "\n\n" + story(); minutes.entries.append(.init(who: -1, text: said, to: k, move: m)); minutes.skipped?.remove(k); floor = k; move = m; live = ""; looking = nil; drawing = false; reading = nil; round += 1; let mine = round, v = Voice(); voice = v; var all = ""
    let kind: Sheet.Kind = m == .conclude ? .decision : m == .challenge ? .risks : who.sheet == .decision ? .risks : who.sheet, wants = m != .question && m != .respond && !(k == Self.chair && m == .floor)
    v.speak(model: who.model, role: Self.role(k), prompt: context + "\n\n" + Self.order(m, text, last.map { Self.team[$0].name }) + Self.drawing(kind, must: wants), web: who.web, more: { [weak self] w in guard let self, self.round == mine else { return }; all += w; self.looking = nil; let s = Sheet.spoken(all); if s != self.live { self.live = s; self.words(k, s, all.count > s.count + 6) }; let d = all.count > s.count + 6 && !s.isEmpty; if d != self.drawing { self.drawing = d } }, looking: { [weak self] q in if self?.round == mine { self?.looking = q } }) { [weak self, weak v] r in
      guard let self, self.round == mine else { return }; self.floor = nil; self.voice = nil; self.live = ""; self.looking = nil; self.drawing = false
      switch r { case let .success(t): let (words, sheet) = Sheet.split(t, kind, who: k, sources: v?.sources ?? []); self.minutes.entries.append(words.isEmpty ? .init(who: k, text: "No answer came. Try again.", trouble: true) : .init(who: k, text: words, move: m, sheet: sheet)); self.words(k, words, true); self.spoke(k, words)
      case let .failure(e): self.minutes.entries.append(.init(who: k, text: e.localizedDescription, trouble: true)) }; self.changed() }
    changed()
  }
  /// Something everybody should know. Nobody answers, so it costs nothing.
  func tell(_ text: String) { if !minutes.entries.isEmpty { minutes.entries.append(.init(who: -1, text: text)); changed() } }
  func skip(_ k: Int) { minutes.skipped = skipped.union([k]); changed() }

  private func subject() -> String { "What the boss wants to make:\n\(minutes.topic)" + (minutes.known.map { "\n\nThis is about a project that exists already, called \(minutes.about ?? ""). What is known about it:\n\($0)" } ?? "") }
  /// What was said so far. The last turns in full with what they drew, the older ones only how they began.
  private func story() -> String {
    let e = minutes.entries.dropFirst().filter { !$0.trouble && ($0.who >= 0 || $0.to == nil || $0.move == .question) }; if e.isEmpty { return "Nobody has spoken yet." }
    return "What was said so far:\n" + e.enumerated().map { n, x in let near = e.count - n <= 5, t = near || x.text.count < 330 ? x.text : x.text.prefix(300) + "…"; return "\(x.who < 0 ? "Boss" : "\(Self.team[x.who].name) (\(Self.team[x.who].job))"): \(t)\(x.cut == true ? " (interrupted)" : "")\(near ? x.sheet.map { "\n(on the screen: \($0.json.prefix(700)))" } ?? "" : "")" }.joined(separator: "\n\n")
  }
  /// Stops whoever is speaking.
  func stop() {
    hushed(); round += 1; voice?.stop(); voice = nil; let was = busy; if let k = floor, !live.isEmpty { minutes.entries.append(.init(who: k, text: live, move: move, cut: true)) } else if floor != nil, minutes.entries.last?.who == -1, minutes.entries.last?.move != nil { minutes.entries.removeLast() } // a question nobody had begun to answer
    floor = nil; opening = false; live = ""; looking = nil; drawing = false; if was { changed() }
  }
  private func put(away m: Minutes) { if !m.entries.isEmpty { past.insert(m, at: 0); if past.count > 30 { past.removeLast() } } }
  /// Clears the table for a new topic. The old minutes stay in the cupboard.
  func clear() { stop(); put(away: minutes); minutes = Minutes(); reading = nil; changed() }
  func open(_ m: Minutes) { stop(); put(away: minutes); past.removeAll { $0.id == m.id }; minutes = m; reading = nil; changed() }

  /// The name and brief of the last summary, to start the project with.
  var plan: (name: String, brief: String)? { Self.plan(minutes) }
  static func plan(_ m: Minutes) -> (name: String, brief: String)? {
    func clean(_ n: String) -> String { String(String(n.unicodeScalars.filter { CharacterSet.letters.union(.decimalDigits).union(CharacterSet(charactersIn: " _-")).contains($0) }).trimmingCharacters(in: .whitespaces).prefix(50)) }
    if let d = m.entries.last(where: { $0.sheet?.kind == .decision })?.sheet?.data { let b = d.text("brief", 1200); return b.isEmpty ? nil : (clean(d.text("name", 80)), b) }
    guard let t = m.entries.last(where: { $0.who == 6 && $0.text.contains("BRIEF:") })?.text else { return nil } // minutes from the first version
    func after(_ k: String) -> String { guard let r = t.range(of: k) else { return "" }; let rest = t[r.upperBound...]; return String(k == "NAME:" ? rest.prefix { $0 != "\n" } : rest).replacingOccurrences(of: "[*_#`\"]", with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines) }
    let brief = after("BRIEF:"); return brief.isEmpty ? nil : (clean(after("NAME:")), brief)
  }
  /// An answer from the first version, without the lines that were meant for the app.
  static func tidy(_ t: String) -> String { t.replacingOccurrences(of: "(?m)^\\W*NAME:.*$\\n?", with: "", options: .regularExpression).replacingOccurrences(of: "(?m)^\\W*BRIEF:", with: "In short:", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines) }
}
