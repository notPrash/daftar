import AppKit
import Combine
import IOKit.ps
import simd
import UserNotifications

/// Your desk: what you do here reaches the room, the projects, Claude, the meeting and the radio.
final class Desk: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
  let r: Renderer, office: Office, projects = Projects(), speaker = Speaker(), talker = Talker(), radio: Radio, meeting = Meeting(), helper: Agent
  private(set) var agents: [String: Agent] = [:]; private var store = Store.load(), found: [Projects.Found] = [], asked: [String: Date] = [:], saving: DispatchWorkItem?, bag: [AnyCancellable] = [], told: [String: String] = [:]
  @Published private(set) var list: [Project] = []
  @Published private(set) var facts: [String: Facts] = [:]
  @Published private(set) var spot = Spot.seat
  @Published var finding = false
  @Published var drafts: [String: String] = [:]
  @Published var letterName = ""
  @Published var letterJob = ""
  @Published var letterTrouble = ""
  @Published var stamped = false
  @Published var asking = -1 // whose page of the register is open; -1: everyone
  @Published var enlarged = false // the drawing on the wall, held in front of you
  @Published var whole = false // all the minutes instead of one turn
  @Published private(set) var older: [Store.Talk] = []
  @Published private(set) var model = ""
  @Published private(set) var battery: Int?
  @Published private(set) var plugged = true
  @Published var wish = Wish.load() { didSet { if wish != oldValue { wish.save(); heed() } } }
  var heeded: () -> Void = {} // the window has its own part of the wishes
  var note: (String) -> Void = { _ in }, toRoom: () -> Void = {}, // toRoom: the keyboard goes back to the room
    arriving: String?, back = Spot.seat

  override init() {
    r = try! Renderer(shaders: Renderer.source); office = Office(r, rows: max(5, UserDefaults.standard.integer(forKey: "rows"))); radio = Radio(speaker); let h = store.helper; let room = Store.folder.appendingPathComponent("Assistant").path; try? FileManager.default.createDirectory(atPath: room, withIntermediateDirectories: true)
    helper = Agent(room, helper: true, log: h?.log ?? [], session: h?.session); super.init()
    model = store.model; older = store.older; helper.model = model; meeting.past = store.meetings; for (id, t) in store.talks { let a = agent(id); a.restore(t) }
    helper.about = { [unowned self] in assistantRole() }; helper.folders = { [unowned self] in list.map(\.id).filter { FileManager.default.fileExists(atPath: $0) } }; helper.changed = { [unowned self] _ in keep(); objectWillChange.send() }
    office.sound = { [unowned self] in speaker.play($0) }; office.note = { [unowned self] in note($0) }; office.facts = { [unowned self] in facts[$0] }
    office.seated = { [unowned self] p in if p.data.id == arriving { arriving = nil; if office.spot == .seat || office.spot == .walk { open(.project(p.data.id)) } } }
    projects.committed = { [unowned self] id, words in if let p = office.people[id] { office.life.director.celebrate(p, words) }; asked[id] = nil; pin() }; office.life.director.posted = { [unowned self] in pin() }
    projects.report = { [unowned self] in found = $0; merge() }; office.grown = { [unowned self] in merge() }
    heed(); meeting.changed = { [unowned self] in keep(); paintBoard() }; meeting.offered = { [unowned self] k, t in if aloud { talker.say(k, t) } else { office.say(office.team[k], k == Meeting.chair ? String(t.prefix { !".!?।".contains($0) }) : t, 5.5); speaker.play(.clink) } }
    meeting.hushed = { [unowned self] in talker.stop() }; meeting.words = { [unowned self] k, t, all in if aloud { talker.follow(k, t, end: all) } }; talker.began = { [unowned self] l, s in if meeting.floor == nil && meeting.heard.isEmpty { office.say(office.team[l.who], l.text, s + 0.4) } }; talker.changed = { [unowned self] in radio.quiet = talker.who != nil }
    meeting.spoke = { [unowned self] k, t in if !aloud { office.team[k].talkUntil = office.now + min(10, Double(t.split(separator: " ").count) / 3.4) }; tell("\(Meeting.team[k].name) has finished"); if meeting.sheet != nil { office.lookAtScreen(); speaker.play(.paper) }; if spot != .meeting { speaker.play(.ting); note("\(Meeting.team[k].name) has an answer") } }
    radio.objectWillChange.receive(on: DispatchQueue.main).sink { [unowned self] in office.music = radio.playing; paintRadio(); heed() }.store(in: &bag)
  }
  /// The room is lit before anybody sees it.
  func firstLight() { setHour(); office.relight(atOnce: true, first: true) }
  /// Passes on what you chose in the settings.
  func heed() {
    let l = office.life!; l.mood = wish.mood; l.tongue = wish.tongue; l.still = !wish.walks; l.director.on = wish.surprises; for k in Speaker.Layer.allCases { speaker.layers[k] = wish.sound(k) }; talker.on = wish.talk; talker.volume = wish.sound(.talk) * (radio.level == 0 ? 0 : 0.35 + 0.13 * Float(radio.level)); heeded()
  }
  /// What the room sounds like from where you are, a few times a second.
  func listen(_ front: Bool) {
    if office.now - heard < 0.2 { return }; heard = office.now; if !front { speaker.ambience([:]); return }
    let o = office, eye = o.cam.at, h = o.hour, day = smooth(6.5, 9, h) * (1 - smooth(21, 23.5, h)), window = 0.35 + 0.65 * smooth(4.5, 0.8, Place.side - abs(eye.x)), hall: Float = eye.z < 3 ? 1 : 0.6
    var near: Float = 0, awake: Float = 0; for p in o.everyone where p.isProject { if p.fan > 0.5 { near += 1 / (1 + simd_length(p.home - eye) * 0.25) }; if p.data.status != .asleep { awake += 1 } }
    let rain = o.weather.rain, street: Float = window * (0.25 + 0.75 * day) * (1 - 0.5 * rain), fans: Float = o.power * o.life.director.power * min(1, 0.35 + near * 0.2) * hall, murmur: Float = hall * min(1, awake / 14) * (0.2 + 0.8 * day)
    speaker.ambience([.fans: fans, .street: street, .rain: rain * (0.5 + 0.5 * window), .murmur: murmur])
    if o.weather.rain < 0.3 { if Float.random(in: 0...1) < 0.2 / 26 * day { speaker.play(.horn(street)) }; if h > 6 && h < 18.5, Float.random(in: 0...1) < 0.2 / 17 { speaker.play(.sparrow(window)) } }
  }
  private var heard = 0.0
  /// Starts looking at the real Mac: projects, battery, the hour.
  func begin() { DispatchQueue.global(qos: .userInitiated).async { _ = Claude.path }; setHour(); projects.start(); lookAtPower(first: true); greet(); let t = Timer(timeInterval: 30, repeats: true) { [unowned self] _ in setHour(); lookAtPower(); merge(); if Int(Date().timeIntervalSince1970) / 30 % 10 == 0 { pin() } }; RunLoop.main.add(t, forMode: .common); UNUserNotificationCenter.current().delegate = self }

  private func greet() {
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [unowned self] in
      if !projects.complete { note("Say yes to macOS, so everyone can come in"); greet(); return }
      if !UserDefaults.standard.bool(forKey: "greeted") { UserDefaults.standard.set(true, forKey: "greeted"); note("Click anyone, even far away") } }
  }

  // ---- The staff ----

  func agent(_ id: String) -> Agent {
    if let a = agents[id] { return a }; let a = Agent(id); agents[id] = a
    a.changed = { [unowned self] in tell($0); merge(); keep() }; return a
  }
  private func merge() {
    let now = Date(); if found.isEmpty && list.isEmpty { return }
    let new = found.map { f -> Project in
      let a = agents[f.id], last = max(f.changed, f.asked ?? .distantPast, a?.time ?? .distantPast), quiet = a.map { now.timeIntervalSince($0.time) > 600 } ?? true // an agent says itself when it is done, so its files prove nothing
      let working = a?.busy == true || f.typing || (quiet && !f.newHire && now.timeIntervalSince(f.changed) < 300)
      return Project(id: f.id, name: f.name, last: last, status: working ? .working : now.timeIntervalSince(last) > Projects.asleepAfter ? .asleep : .awake, newHire: f.newHire && a?.log.isEmpty != false, needsYou: a?.asks.isEmpty == false, finished: a?.unread == true, doing: a?.busy == true ? a?.log.last { $0.who == .step }.map { String($0.text.prefix(80)) } : nil, session: f.session, trouble: a?.busy != true && (a?.time ?? .distantPast) > now.addingTimeInterval(-43200) ? a?.log.last.flatMap { $0.who == .problem ? String($0.text.prefix(90)) : nil } : nil)
    }.sorted { ($0.status == .working ? 0 : 1, $1.last, $0.id) < ($1.status == .working ? 0 : 1, $0.last, $1.id) }
    if new == list && !office.repaint && settled == projects.complete { return }; settled = projects.complete
    let first = list.isEmpty, before = list; list = new; office.update(new, arriving: arriving, opening: !projects.complete)
    let n = { (s: Status) in new.filter { $0.status == s }.count }, words = "\(n(.working)) TYPING    \(n(.awake)) AWAKE    \(n(.asleep)) ASLEEP"
    if office.repaint || words != board { board = words; r.pictures.repaintSoon(office.place.board) { dotBoard(words, $0, $1) } }
    if office.repaint { office.repaint = false; paintDay(); paintBoard(); paintRadio(); pin() } else if first { pin() }
    NSApp?.dockTile.badgeLabel = { let k = new.filter(\.needsYou).count; return k > 0 ? "\(k)" : nil }()
    if projects.complete { let rows = Office.rows(for: new.count); if UserDefaults.standard.integer(forKey: "rows") != rows { UserDefaults.standard.set(rows, forKey: "rows") } } // the next start is the right size at once
    if case let .laptop(id) = office.spot, before.first(where: { $0.id == id })?.status != new.first(where: { $0.id == id })?.status { learn(id, again: true) }
  }
  private var board = "", settled = false

  /// Facts take a moment (git, README), so they are fetched when you come near and kept for a minute.
  func learn(_ id: String, again: Bool = false) {
    if !again, let t = asked[id], Date().timeIntervalSince(t) < 60 { return }; asked[id] = Date()
    DispatchQueue.global(qos: .userInitiated).async { let f = self.projects.facts(id); DispatchQueue.main.async { if self.facts[id] != f { self.facts[id] = f } } }
  }
  func project(_ id: String) -> Project? { list.first { $0.id == id } }

  // ---- Going places ----

  func open(_ t: Target) {
    switch t {
    case let .project(id): learn(id); agents[id]?.unread = false; prefill(id); go(.laptop(id)); merge()
    case .helper: speaker.play(.ting); office.life.bell(); go(.helper); case .meeting: go(.meeting); case .letter: letterTrouble = ""; stamped = false; go(.letter); case .radio: if radio.songs.isEmpty { radio.find() }; go(.radio)
    case .kettle: office.chai(); case let .thing(k): office.hold(k) }
  }
  func go(_ s: Spot) {
    finding = false; if s != .seat && s != .walk && (office.spot == .seat || office.spot == .walk) { back = office.spot }
    if case let .laptop(id) = office.spot { agents[id]?.unread = false }; for p in office.team { p.facing = nil }
    office.go(s); spot = s
  }
  func close() { if finding { finding = false; return }; enlarged = false; whole = false; talker.stop(); go(back); merge() }
  private func prefill(_ id: String) { // after a beating the complaint is ready, but you send it yourself
    guard drafts[id, default: ""].isEmpty, let p = office.people[id] else { return }; let a = agents[id]
    if p.beaten { drafts[id] = a?.log.isEmpty == false ? "That isn't working. Go back over what you did last, find what's broken, fix it, and check it works." : "Something here isn't working. Find what's broken, fix it, and check it works." }
    else if p.data.newHire { drafts[id] = "Read README.md and start building what it describes." }
  }
  func say(_ id: String, _ text: String) { let t = text.trimmingCharacters(in: .whitespacesAndNewlines); if t.isEmpty { return }; askForNotes(); drafts[id] = ""; office.people[id]?.beaten = false; agent(id).say(t) }
  /// Someone else, in the Claude app or a terminal, is already busy in this folder.
  func elsewhere(_ id: String) -> Bool { project(id)?.status == .working && agents[id]?.busy != true && found.first { $0.id == id }?.typing == true }

  func hire() {
    if stamped { return }; letterTrouble = ""; stamped = true; let name = letterName, job = letterJob
    DispatchQueue.global(qos: .userInitiated).async { let made = Result { try self.projects.hire(name, job) }; DispatchQueue.main.async { switch made {
      case let .failure(e): self.stamped = false; self.letterTrouble = e.localizedDescription; self.speaker.play(.click)
      case let .success(id): self.speaker.play(.thud(7)); self.arriving = id; self.askForNotes(); let a = self.agent(id)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { a.say("You are new here. Read README.md, then start building what it describes. Begin with the smallest version that works, and tell me in a few sentences what you made and what you need from me."); self.letterName = ""; self.letterJob = ""; self.go(.seat); self.stamped = false } } } }
  }
  func startFromMeeting() { if let p = meeting.plan { letterName = p.name; letterJob = p.brief; open(.letter) } }

  // ---- Your assistant ----

  private func assistantRole() -> String {
    let f = DateFormatter(); f.dateStyle = .full; let staff = list.prefix(60).map { p in "- \(p.name) (\(p.id)): \(p.status == .working ? "being worked on now" : "last worked on \(ago(p.last))")\(facts[p.id].map { $0.about.isEmpty ? "" : ". " + $0.about.prefix(160).replacingOccurrences(of: "\n", with: " ") } ?? "")" }.joined(separator: "\n")
    return """
    You are Claude, the private assistant of the person who runs this office. The office is Daftar, an app on their Mac in which every coding project of theirs is an employee at a desk. Talk with them like in the Claude app: helpful, warm, direct, as short as the question allows. Markdown is fine, tables are not. Reply in the language they write in. You can search the web, open pages, and read files in their project folders.
    Today is \(f.string(from: Date())).
    Their projects:
    \(staff)
    You cannot change files yourself. When they want work done in a project, hand it to that employee by putting one line on its own: GIVE <exact project name>: <the task in one to three sentences>. The app turns it into a button, and nothing starts before they click it. When they want to start something new, put one line on its own: NEW <short name>: <what it should do in two or three sentences>. Only write such a line when they clearly want that work done. Never say the work is already under way or finished.
    """
  }
  func newChat() { if !helper.log.isEmpty { older.insert(.init(log: helper.log, session: helper.session), at: 0); if older.count > 20 { older.removeLast() } }; helper.fresh(); keep() }
  func reopen(_ k: Int) { let t = older.remove(at: k); if !helper.log.isEmpty { older.insert(.init(log: helper.log, session: helper.session), at: 0) }; helper.fresh(); helper.restore(t); keep() }
  func use(_ m: String) { model = m; helper.model = m; helper.reload(); keep() }
  /// Lines of an answer that hand out work: GIVE name: task, NEW name: brief.
  struct Handover: Equatable { var new: Bool, name: String, task: String }
  static func handovers(_ text: String) -> (words: String, work: [Handover]) {
    var words: [String] = [], work: [Handover] = []
    for l in text.components(separatedBy: "\n") { let t = l.trimmingCharacters(in: CharacterSet(charactersIn: " *`-"))
      if t.hasPrefix("GIVE ") || t.hasPrefix("NEW "), let c = t.firstIndex(of: ":") { let head = t[..<c], name = head[head.index(after: head.firstIndex(of: " ")!)...].trimmingCharacters(in: CharacterSet(charactersIn: " *<>")), task = t[t.index(after: c)...].trimmingCharacters(in: CharacterSet(charactersIn: " *<>")); if !name.isEmpty && !task.isEmpty && name.count < 90 { work.append(.init(new: t.hasPrefix("NEW "), name: name, task: task)); continue } }
      words.append(l) }
    return (words.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines), work)
  }
  func hand(_ h: Handover) {
    if h.new { letterName = String(h.name.prefix(50)); letterJob = h.task; open(.letter); return }
    if let p = list.first(where: { $0.name.caseInsensitiveCompare(h.name) == .orderedSame }) ?? list.first(where: { $0.name.localizedCaseInsensitiveContains(h.name) || h.name.localizedCaseInsensitiveContains($0.name) }) { say(p.id, h.task); open(.project(p.id)) } else { note("Nobody here is called \(h.name)") }
  }

  // ---- Meetings ----

  func discuss(_ topic: String, _ id: String?) {
    askForNotes(); asking = -1; whole = false; enlarged = false; toRoom(); guard let id else { meeting.begin(topic, project: nil, about: nil); return }; let name = project(id)?.name
    DispatchQueue.global(qos: .userInitiated).async { let f = self.projects.facts(id), about = "Folder: \(id)\nMade with: \(f.made)\n\(f.about)\nLatest commits: \(f.commits.map(\.message).joined(separator: "; "))"; DispatchQueue.main.async { self.meeting.begin(topic, project: name, about: about) } }
  }
  func openClaude(_ id: String) { DispatchQueue.global(qos: .userInitiated).async { do { try self.projects.openClaude(id) } catch { DispatchQueue.main.async { self.note(error.localizedDescription) } } } }
  /// People in the meeting are heard while you are there and have not switched their voices off.
  var aloud: Bool { wish.talk && spot == .meeting }
  /// The people at the table do what the meeting does.
  func seatMeeting() {
    office.inMeeting = office.spot == .meeting || meeting.busy; if meeting.floor != nil { for p in office.team { p.quiet = 0 } } // the offers are over
    let f = talker.who ?? meeting.floor ?? (meeting.opening ? Meeting.chair : nil), t = office.team, mouth = talker.mouth(), s = f ?? t.indices.first { t[$0].talkUntil > office.now }
    for (k, p) in t.enumerated() where office.inMeeting || p.speaking || p.thinking || p.hasFloor {
      p.hasFloor = k == f; p.speaking = talker.who == k || talker.who == nil && !aloud && k == f && !meeting.live.isEmpty; p.thinking = k == f && !p.speaking; p.mouth = talker.who == k ? mouth : talker.who != nil || aloud ? 0 : nil
      p.facing = office.showing && (k + 1) % 3 != 0 ? Place.screenMid : s != nil && s != k ? t[s!].home + V3(0, 1.1, 0) : nil }
    office.focus = office.showing ? Place.screenMid : s.map { t[$0].home + V3(0, 1.0, 0) }; office.helper.speaking = !helper.partial.isEmpty; office.helper.thinking = helper.busy && helper.partial.isEmpty
    let e = meeting.onScreen, key = "\(e?.id.uuidString ?? "")\(office.place.rows)"; if key != screened { screened = key; paintScreen() }
  }
  private var screened = "\(5)"
  /// One step back inside the meeting. False when there is nothing left to close.
  func stepBack() -> Bool { if enlarged { enlarged = false } else if asking >= 0 && !meeting.minutes.entries.isEmpty { asking = -1 } else if whole { whole = false } else { return false }; return true }
  /// Said to people who use VoiceOver.
  private func tell(_ t: String) { NSAccessibility.post(element: NSApp.mainWindow ?? self, notification: .announcementRequested, userInfo: [.announcement: t, .priority: NSAccessibilityPriorityLevel.medium.rawValue]) }

  // ---- What is painted in the room ----

  private var painted = ""
  private func paintBoard() { r.pictures.repaintSoon(office.place.whiteboard) { markerBoard(self.meeting.minutes.topic, $0, $1) } }
  /// The newest drawing on the screen, and small copies of all of them on the document board.
  private func paintScreen() {
    let s = meeting.onScreen?.sheet, all = meeting.turns.compactMap(\.sheet).suffix(6); r.pictures.repaintSoon(office.place.screen) { if let s { s.draw($0, $1) } else { screenIdle($0, $1) } }
    r.pictures.repaintSoon(office.place.papers) { c, b in c.fill(b, paint(0xa9824f)); for (k, s) in all.enumerated() { let q = CGRect(x: 14 + CGFloat(2 - k % 3) * 166, y: b.height - 26 - 96 - CGFloat(k / 3) * 152, width: 154, height: 96); c.setShadow(offset: CGSize(width: 1, height: -2), blur: 3, color: paint(0, 0.35)); c.fill(q, paint(0xffffff)); c.setShadow(offset: .zero, blur: 0, color: nil); s.draw(c, q); c.setFillColor(paint(0xb3261e)); c.fillEllipse(in: CGRect(x: q.midX - 4, y: q.maxY - 6, width: 8, height: 8)) } }
  }
  private func paintRadio() { let w = radio.playing ? (radio.station == .raga ? radio.title : radio.station.name) : "OFF", key = w + "\(radio.playing)\(office.place.rows)"; if key != painted { painted = key; r.pictures.repaintSoon(office.place.radioFace) { radioFace(w, self.radio.playing, $0, $1) } } }
  private func paintDay() { r.pictures.repaintSoon(office.place.calendar) { calendarPage(Date(), $0, $1) } }
  private func pin() { // the newest commit of everyone who worked lately
    let who = list.prefix(14).map { ($0.id, $0.name) }
    DispatchQueue.global(qos: .utility).async { let all = who.compactMap { w -> (Date, String, String)? in let l = Projects.git(w.0, "log", "-1", "--format=%ct%x09%s").split(separator: "\t", maxSplits: 1); return l.count == 2 ? (Date(timeIntervalSince1970: Double(l[0]) ?? 0), w.1, String(l[1])) : nil }.sorted { $0.0 > $1.0 }.prefix(8).map { (project: $0.1, words: $0.2, when: ago($0.0)) }
      DispatchQueue.main.async { let slips = self.office.life.director.notices.prefix(2).map { (project: "NOTICE", words: $0.text, when: ago($0.when)) } + all; self.r.pictures.repaintSoon(self.office.place.notices) { noticeBoard(Array(slips), $0, $1) } } }
  }
  private var today = -1
  func setHour(_ d: Date = Date()) { let c = Calendar.current.dateComponents([.hour, .minute], from: d); office.hour = Float(c.hour!) + Float(c.minute!) / 60; office.day = Calendar.current.ordinality(of: .day, in: .year, for: d) ?? 1; if today != office.day { if today >= 0 { paintDay() }; today = office.day }; if !list.isEmpty { office.relight() } }

  // ---- The Mac's battery is the office's inverter ----

  private func lookAtPower(first: Bool = false) {
    guard let i = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let l = IOPSCopyPowerSourcesList(i)?.takeRetainedValue() as? [CFTypeRef], let s = l.first.flatMap({ IOPSGetPowerSourceDescription(i, $0)?.takeUnretainedValue() as? [String: Any] }) else { return }
    battery = s[kIOPSCurrentCapacityKey] as? Int; let on = s[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
    if first { plugged = on; let loop = IOPSNotificationCreateRunLoopSource({ c in Unmanaged<Desk>.fromOpaque(c!).takeUnretainedValue().lookAtPower() }, Unmanaged.passUnretained(self).toOpaque()).takeRetainedValue(); CFRunLoopAddSource(CFRunLoopGetMain(), loop, .commonModes); return }
    if on != plugged { plugged = on; dip = office.now; speaker.play(.buzz); note(on ? "Power is back" : "Power cut. The inverter has \(battery ?? 0)%") }
  }
  func testWake() { for k in found.indices.suffix(6) { found[k].changed = Date() }; merge() }
  func testPowerCut() { plugged.toggle(); dip = office.now; note(plugged ? "Power is back" : "Power cut. The inverter has \(battery ?? 0)%") }
  private var dip = -9.0
  /// Tube lights stutter for a second when the charger is pulled out or put in, like when the inverter takes over.
  func flicker() { let t = office.now - dip; office.power = t < 1.1 ? (t < 0.35 ? 0 : sin(t * 60) > 0 ? 1 : 0.15) : 1 }

  // ---- Notifications, saving, leaving ----

  private var allowed = false
  private func askForNotes() { if allowed || Bundle.main.bundleIdentifier == nil { return }; allowed = true; UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in } }
  private func tell(_ a: Agent) { // only when you are looking at something else
    let key = a.asks.first.map { "ask" + $0.id } ?? (a.unread ? "done\(a.log.count)" : ""); if key == told[a.dir] { return }; told[a.dir] = key; if key.isEmpty { return }
    let name = project(a.dir)?.name ?? Projects.tidy((a.dir as NSString).lastPathComponent); if spot != .laptop(a.dir) { speaker.play(.ting) }; if NSApp?.isActive == true || Bundle.main.bundleIdentifier == nil { return }
    let c = UNMutableNotificationContent(); c.title = a.asks.isEmpty ? "\(name) is done" : "\(name) needs a yes or a no"; c.body = String((a.asks.first.map { Agent.describe($0.tool, $0.input, a.dir) } ?? a.log.last { $0.who == .them }?.text ?? "").prefix(180)); c.userInfo = ["id": a.dir]; UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: a.dir, content: c, trigger: nil))
  }
  func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive n: UNNotificationResponse) async { let id = n.notification.request.content.userInfo["id"] as? String; await MainActor.run { NSApp.activate(ignoringOtherApps: true); if let id, project(id) != nil { open(.project(id)) } } }

  private func keep() { saving?.cancel(); let w = DispatchWorkItem { [weak self] in self?.save() }; saving = w; DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: w) }
  func save() {
    var s = Store(); for (id, a) in agents where !a.log.isEmpty { s.talks[id] = .init(log: Array(a.log.suffix(200)), session: a.session) }; if !helper.log.isEmpty { s.helper = .init(log: Array(helper.log.suffix(400)), session: helper.session) }
    s.older = older; s.model = model; s.meetings = (meeting.minutes.entries.isEmpty ? [] : [meeting.minutes]) + meeting.past; store = s; Self.disk.async { s.save() }
  }
  private static let disk = DispatchQueue(label: "saving")
  var busyNames: [String] { agents.filter { $0.value.busy }.map { a in project(a.key)?.name ?? (a.key as NSString).lastPathComponent } }
  /// Closing the office sends everyone home, so nobody keeps using your plan unseen.
  func leave() { save(); Self.disk.sync {}; agents.values.forEach { $0.quit() }; helper.quit(); meeting.stop(); radio.halt() }
}
extension Agent { func restore(_ t: Store.Talk) { restore(t.log, t.session) } }
