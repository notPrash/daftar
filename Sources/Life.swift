import Foundation
import simd

/// The ways through the office: aisles between the desks, doors, the tea corner. People follow these instead of bumping into furniture.
struct Ways {
  private(set) var nodes: [V3] = [], links: [[Int]] = []; private let solids: [Solid]
  static let aisles: [Float] = [-8.5, -5.85, -3.25, 0, 3.25, 5.85, 8.5]
  static let door = V3(9.6, 0, 6.3), stairs = [V3(10.35, 0, 6.35), V3(10.35, 0, 8.6)]

  init(_ p: Place) {
    solids = p.walls.filter { $0.low.y < 1 } + [Solid(low: V3(9.2, 0, p.far), high: V3(9.5, 3, 5.72)), Solid(low: V3(9.2, 0, 6.88), high: V3(9.5, 3, 9.8))]; var levels: [(Float, Bool)] = [(1.75, true)]; for r in 0..<p.rows { let z = -3 * Float(r); levels += [(z - 0.84, false), (z - 1.85, true)] } // beside the chairs, and behind them
    func node(_ x: Float, _ z: Float) -> Int { nodes.append(V3(x, 0, z)); links.append([]); return nodes.count - 1 }
    func link(_ a: Int, _ b: Int) { links[a].append(b); links[b].append(a) }
    func chain(_ a: [Int]) { for (x, y) in zip(a, a.dropFirst()) { link(x, y) } }
    var grid: [[Int]] = []; for x in Self.aisles { grid.append(levels.map { node(x, $0.0) }); chain(grid.last!) }
    for (j, l) in levels.enumerated() where l.1 { chain(grid.map { $0[j] }) }
    // Your cabin, the meeting room, the lobby with its door, the stairs outside
    let cabin = [node(0, 2.7), node(0, 4.2), node(-0.5, 5.3), node(0.75, 5.35), node(2.5, 5.35)]; link(grid[3][0], cabin[0]); chain([cabin[0], cabin[1], cabin[3], cabin[4]]); link(cabin[1], cabin[2])
    let right = [4.1, 5.2, 6.15, 7.1, 8.95].map { node(-4.8, Float($0)) }, left = [4.1, 5.2, 6.15, 7.1, 8.3].map { node(-8.65, Float($0)) }, way = node(-5.3, 2.7); link(grid[1][0], way); link(grid[2][0], way); link(way, right[0]); chain(right); chain(left); link(right[0], left[0])
    let lobby = [node(6.2, 2.8), node(6.2, 4.7), node(6.2, 6.3), node(8.5, 6.3), node(9.6, 6.3), node(10.35, 6.35), node(10.35, 8.6)]; link(grid[5][0], lobby[0]); chain(lobby); let back = [node(5.1, 8.0), node(6.6, 8.2), node(8.1, 8.1)]; chain(back); link(lobby[2], back[0]); link(lobby[2], back[1]); link(lobby[3], back[2])
    let water = node(5.1, 4.1); link(lobby[0], water); link(lobby[1], water)
  }
  /// Nothing solid between two points on the floor, with room for shoulders.
  func clear(_ a: V3, _ b: V3, _ room: Float = 0.16) -> Bool {
    let d = b - a; for s in solids {
      var t0: Float = 0, t1: Float = 1, hit = true
      for k in [0, 2] { let low = s.low[k] - room, high = s.high[k] + room; if abs(d[k]) < 1e-5 { if a[k] < low || a[k] > high { hit = false; break } } else { let u = (low - a[k]) / d[k], v = (high - a[k]) / d[k]; t0 = max(t0, min(u, v)); t1 = min(t1, max(u, v)); if t0 > t1 { hit = false; break } } }
      if hit { return false }
    }
    return true
  }
  /// The shortest way from one place to another, without the starting point.
  func route(_ a: V3, _ b: V3) -> [V3] {
    if simd_length(a - b) < 1.6 && clear(a, b) { return [b] }
    func near(_ p: V3) -> [(Int, Float)] {
      let all = nodes.indices.map { ($0, simd_length(nodes[$0] - p)) }.sorted { $0.1 < $1.1 }, open = all.prefix(14).filter { $0.1 < 0.25 || clear(p, nodes[$0.0], 0.1) }; return open.isEmpty ? [all[0]] : Array(open.prefix(4))
    }
    var cost = [Float](repeating: .infinity, count: nodes.count), from = [Int](repeating: -1, count: nodes.count), done = [Bool](repeating: false, count: nodes.count); for (k, d) in near(a) { cost[k] = d }
    let ends = Dictionary(uniqueKeysWithValues: near(b))
    while let k = cost.indices.filter({ !done[$0] && cost[$0] < .infinity }).min(by: { cost[$0] < cost[$1] }) { done[k] = true; for n in links[k] { let c = cost[k] + simd_length(nodes[n] - nodes[k]); if c < cost[n] { cost[n] = c; from[n] = k } } }
    guard var k = ends.keys.min(by: { cost[$0] + ends[$0]! < cost[$1] + ends[$1]! }), cost[k] < .infinity else { return [b] }
    var out = [b]; while k >= 0 { out.append(nodes[k]); k = from[k] }; return out.reversed()
  }
}

/// One thing after another: everything people do is a list of these.
enum Act {
  case up, down // out of the chair, and back into it
  case go(V3), turn(V3), be(Doing, Double), take(Props.Carry?), say(Say), run((Person) -> Void), wait(Double, (Person) -> Bool), hide(Double)
}

/// What goes on in the office besides the projects: who gets up, where they go, whom they talk to.
/// It decides four times a second; moving happens with every picture. No Claude is asked for any of this.
final class Life {
  enum Mood: Int, CaseIterable, Codable { case calm, normal, chaotic; var name: String { ["Calm", "Normal", "Chaotic"][rawValue] } }
  unowned let o: Office; var mood = Mood.normal, tongue = Tongue.english, still = false // still: only what the projects need
  private(set) var ways: Ways; private var next = 0.0, taken: [String: String] = [:], chats: [Chat] = [], rows = 0
  private(set) var director: Director!
  init(_ o: Office) { self.o = o; ways = Ways(o.place); rows = o.place.rows; director = Director(o, self) }
  private var now: Double { o.now }
  private var hour: Float { o.hour }

  // ---- Places to be ----

  struct Corner { let name: String, at, look: V3 }
  static let tea = [Corner(name: "tea 1", at: V3(4.75, 0, 8.45), look: V3(4.6, 0, 9.2)), Corner(name: "tea 2", at: V3(5.55, 0, 8.2), look: V3(4.8, 0, 8.6)), Corner(name: "tea 3", at: V3(4.75, 0, 7.55), look: V3(5.0, 0, 8.5))]
  static let water = Corner(name: "water", at: V3(4.95, 0, 4.05), look: V3(4.42, 0, 3.75)), copier = Corner(name: "copier", at: V3(6.6, 0, 8.4), look: V3(6.6, 0, 9.2)), notice = [Corner(name: "notice 1", at: V3(8.35, 0, 2.0), look: V3(9.2, 0, 2.1)), Corner(name: "notice 2", at: V3(8.4, 0, 2.7), look: V3(9.2, 0, 2.4))], air = Corner(name: "air", at: V3(-8.2, 0, 1.75), look: V3(-9.2, 0, 1.65))
  func cupboard(_ k: Int) -> Corner { let x: Float = [-8.5, -5.0, 5.05, 7.75][k % 4]; return Corner(name: "cupboard \(k % 4)", at: V3(x, 0, o.place.far + 1.08), look: V3(x, 0, o.place.far)) }
  func window(_ k: Int) -> Corner { let e: Float = k % 2 == 0 ? -1 : 1, r = k / 2 % o.place.rows; return Corner(name: "window \(k % (o.place.rows * 2))", at: V3(8.5 * e, 0, -0.1 - 3 * Float(r)), look: V3(12 * e, 0, -0.1 - 3 * Float(r))) }
  /// Keeps a place for one person, so nobody walks into somebody who is already there.
  func claim(_ p: Person, _ all: [Corner]) -> Corner? { guard let c = all.first(where: { taken[$0.name] == nil }) else { return nil }; free(p); taken[c.name] = p.data.id; return c }
  /// Somebody with a job to do gets the place, and whoever stood there goes back to the desk.
  func give(_ c: Corner, to p: Person) { if let id = taken[c.name], id != p.data.id, let q = o.everyone.first(where: { $0.data.id == id }) { recall(q, hurry: 1) }; free(p); taken[c.name] = p.data.id }
  func free(_ p: Person) { for (k, v) in taken where v == p.data.id { taken[k] = nil } }

  // ---- Doing the list ----

  /// Starts something new. `because` says what it is, for others who might want to join in.
  func start(_ p: Person, _ because: String, _ acts: [Act]) { p.script = acts; p.since = now; p.busyWith = because; p.doing = nil; if p.mode == .sitting { p.carry = nil } }
  /// Drops everything and goes back to the desk.
  func recall(_ p: Person, hurry: Float = 1.5) {
    chats.removeAll { $0.has(p) }; p.facing = nil; p.speaking = false; free(p); p.hurry = hurry
    if p.mode == .foot { start(p, "back to work", (p.carry != nil ? [.take(nil)] : []) + home(p)) } else { p.script = []; p.doing = nil; p.busyWith = nil; p.carry = nil }
  }
  func home(_ p: Person) -> [Act] { [.go(p.stand), .turn(p.home + Q(angle: p.face, axis: V3(0, 1, 0)).act(V3(0, 0, 2))), .down] }
  func leave(_ p: Person) -> [Act] { p.mode == .foot ? [] : [.up] }
  func say(_ p: Person, _ l: Say, _ seconds: Double? = nil) {
    if tongue == .minimal { p.talkUntil = now + 0.8; o.say(p, "…", 1.1); return }
    let s = tongue == .english ? l.en : l.hi; o.say(p, s, seconds ?? 1.5 + Double(s.count) * 0.055); p.talkUntil = now + 0.5 + Double(s.count) * 0.045
  }

  /// Carries out the next bit of somebody's list.
  func act(_ p: Person, _ dt: Float) {
    if p.fall > 0 && p.doing != .startled { getUp(p, dt) ; return }
    guard let a = p.script.first else { if p.busyWith != nil { p.busyWith = nil; p.doing = nil; free(p); p.hurry = 1; p.restless = now + Double.random(in: 25...95) * [2.2, 1, 0.45][mood.rawValue] }; return }
    let t = now - p.since; func done() { if !p.script.isEmpty { p.script.removeFirst() }; p.since = now }
    switch a {
    case .up: // roll back first, then rise over the feet
      if p.mode == .sitting { if t < 0.05 { p.doing = nil; p.off = V3(); p.shove = V3(); o.sound(.creak(0.5 / (1 + simd_length(p.b.at - o.cam.at) * 0.4))) }; p.slide = ease(p.slide, 1, 9, dt); place(p); if t > 0.35 { p.mode = .foot; p.chair = p.root } } // the chair stays here
      else { p.up = min(1, p.up + dt / 0.62); place(p); if p.up >= 1 { p.vel = V3(); p.stride = 0; done() } }
    case .down:
      if p.up > 0 { p.up = max(0, p.up - dt / 0.6); p.heading += bend(p.heading, p.face) * min(1, dt * 12); p.vel = V3(); place(p) }
      else if p.mode == .foot { p.mode = .sitting; p.carry = nil } else { p.slide = ease(p.slide, 0, 8, dt); if p.slide < 0.02 { p.slide = 0; p.heading = p.face; done() } }
    case let .go(to): if p.route.isEmpty { p.route = ways.route(p.floor, to); p.stuck = 0 }; if walk(p, dt) { done() }
    case let .turn(at): let want = atan2(at.x - p.b.at.x, at.z - p.b.at.z); p.heading += bend(p.heading, want) * (1 - exp(-7 * dt)); p.vel = ease(p.vel, V3(), 10, dt); p.b.at += p.vel * dt; if abs(bend(p.heading, want)) < 0.12 || t > 1.2 { done() }
    case let .be(d, s): p.doing = d; p.vel = ease(p.vel, V3(), 10, dt); if t > s { p.doing = nil; done() }
    case let .take(c): p.carry = c; done()
    case let .say(l): say(p, l); done()
    case let .run(f): done(); f(p)
    case let .wait(s, ok): p.vel = ease(p.vel, V3(), 10, dt); if ok(p) || t > s { done() }
    case let .hide(s): p.away = true; if t > s { p.away = false; done() } }
  }
  private func place(_ p: Person) { // in the chair, or between chair and desk while getting up
    let q = Q(angle: p.face, axis: V3(0, 1, 0)), seat = p.home + q.act(V3(0, 0, -0.42 * p.slide)); let at = mix(seat, p.stand, smooth(0, 1, p.up)); p.b.at = V3(at.x, 0.5, at.z); if p.mode == .foot { p.turn = Q(angle: p.heading, axis: V3(0, 1, 0)) }
  }

  // ---- Walking ----

  private func walk(_ p: Person, _ dt: Float) -> Bool {
    guard let goal = p.route.first else { return true }; let last = p.route.count == 1, at = p.floor
    // Keep left, like on the road, except for the last step to the exact place.
    let gap = V3(goal.x - at.x, 0, goal.z - at.z); let dir = simd_length(gap) > 0.001 ? simd_normalize(gap) : V3(0, 0, 1), left = V3(dir.z, 0, -dir.x), aim = goal + left * (last ? 0 : 0.2) + p.step, d = V3(aim.x - at.x, 0, aim.z - at.z), far = simd_length(d)
    if far < (last ? 0.07 : 0.3) { p.route.removeFirst(); p.step *= 0.5; if p.route.isEmpty { p.b.at = V3(goal.x, 0.5, goal.z); p.step = V3(); return true }; return false }
    let way = d / far; var pace = p.nature.pace * p.hurry * (p.carry == .stack ? 0.72 : p.carry == .glass ? 0.85 : 1); if last { pace = min(pace, 0.35 + far * 2.2) }
    // Whoever is in front: go round them, or wait a moment.
    var blocked = false; func mind(_ q: V3, _ r: Float) -> Bool { let e = V3(q.x - at.x, 0, q.z - at.z), ahead = simd_dot(e, way), side = simd_dot(e, left); return ahead > 0.05 && ahead < 0.95 && abs(side) < r }
    for q in o.everyone where q !== p && !q.away && (q.mode == .foot || q.up > 0) && mind(q.floor, q.stuck > 0 || simd_length(q.vel) < 0.2 ? 0.48 : 0.4) { let side = simd_dot(q.floor - at, left); p.step = ease(p.step, left * (side > 0 ? -0.42 : 0.3), 4, dt); if simd_length(q.vel) < 0.25 || simd_dot(q.vel, way) > 0 { blocked = true } }
    if o.spot == .walk && mind(o.me, 0.5) { blocked = true; p.step = ease(p.step, left * 0.5, 4, dt); if p.stuck > 1 && now > p.quiet { say(p, Speech.excuse[Int(p.beat) % 3]) } }
    if simd_length(p.step) > 0.12 && !ways.clear(at, at + p.step, 0.12) { p.step *= 0.4 } // not into the furniture
    if blocked { p.stuck += Double(dt); if p.stuck < 1.6 { pace *= 0.18 } else if p.stuck > 5 { p.stuck = 0 } } else { p.stuck = max(0, p.stuck - Double(dt)); if simd_length(p.step) > 0 { p.step = ease(p.step, V3(), 0.9, dt) } }
    p.vel = ease(p.vel, way * pace, 7, dt); p.b.at += p.vel * dt; let v = simd_length(p.vel); if v > 0.1 { p.heading += bend(p.heading, atan2(p.vel.x, p.vel.z)) * (1 - exp(-9 * dt)) }
    let before = (p.stride / .pi).rounded(.down), long: Float = max(0.24, 2 * clamp(v * 0.33, 0, 0.36)), away: Float = simd_length(p.b.at - o.cam.at)
    p.stride += dt * .pi * v / long; if (p.stride / .pi).rounded(.down) != before { o.sound(.foot(0.5 / (1 + away * 0.55), p.look.body == 0)) }; if p.stride > 2000 * .pi { p.stride -= 2000 * .pi }
    // Things on the floor get kicked. Now and then somebody trips over one.
    for t in o.things where t !== o.held && t.b.at.y < 0.4 && t.kind != .stool && t.kind != .chair { let d = t.b.at - p.b.at; if simd_length(V3(d.x, 0, d.z)) > min(t.b.r, 0.2) + 0.17 || simd_dot(d, p.vel) <= 0 { continue }; o.nudge(t, p.vel * 1.6 + V3(0, 0.9, 0)); if now > p.hurt + 60 && Double.random(in: 0...1) < 0.16 { trip(p) } }
    return false
  }
  /// Down on the floor, and up again with some dignity.
  func trip(_ p: Person) {
    if p.fall > 0 || p.mode != .foot || o.calm { return }; p.fall = 0.02; p.hurt = now; p.carry.map { drop($0, p) }; p.carry = nil; o.sound(.thud(3)); let rest = p.script; p.script = [.say(Speech.stumble.randomElement()!)] + rest
    if let q = near(p.floor, 5, but: p) { start(q, "helping", leave(q) + [.go(beside(p.floor, from: q.floor)), .turn(p.floor), .say(Speech.help[0]), .be(.fix, 1.6)] + home(q)) }
  }
  private func getUp(_ p: Person, _ dt: Float) { let t = now - p.hurt; p.vel = ease(p.vel, V3(), 6, dt); p.b.at += p.vel * dt; p.fall = t < 1.7 ? min(1, p.fall + dt * 3.4) : max(0, p.fall - dt * 0.95); if t > 1.7 && p.fall <= 0 { p.since = now } }
  /// A free spot next to a place, on the side somebody comes from if there is room.
  func beside(_ at: V3, from: V3, _ far: Float = 0.78) -> V3 {
    let a = atan2(from.x - at.x, from.z - at.z); for k in [0, 1, -1, 2, -2, 3, -3, 4] { let b = a + Float(k) * 0.7, s = at + V3(sin(b), 0, cos(b)) * far; if ways.clear(at, s, 0.2) && abs(s.x) < Place.side - 0.3 { return s } }; return at
  }
  /// What somebody was carrying lies on the floor now.
  func drop(_ c: Props.Carry, _ p: Person) {
    let at = p.b.at + Q(angle: p.heading, axis: V3(0, 1, 0)).act(V3(0, 0, 0.55))
    switch c {
    case .glass, .tumbler: o.spill(V3(at.x, 0, at.z), c == .glass ? 0x9a5a2c : 0x9fb8c4); if c == .tumbler { o.adopt(Thing(.tumbler, V3(at.x, 0.3, at.z))) }; o.sound(.clink)
    case .file, .stack, .paper, .parcel: o.papers(V3(at.x, 0, at.z), c == .stack ? 14 : 5); o.sound(.paper)
    default: break }
  }
  /// Somebody free nearby who could help.
  func near(_ at: V3, _ far: Float, but: Person? = nil, desk: Bool = false) -> Person? { o.everyone.filter { $0 !== but && isFree($0) && (!desk || $0.isProject) && simd_length($0.floor - at) < far }.min { simd_length($0.floor - at) < simd_length($1.floor - at) } }

  // ---- Talking ----

  final class Chat { let a, b: Person, lines: [Say]; var k = 0, next: Double, done: () -> Void
    init(_ a: Person, _ b: Person, _ l: [Say], _ now: Double, _ done: @escaping () -> Void) { (self.a, self.b, lines, next, self.done) = (a, b, l, now + 0.4, done) }
    func has(_ p: Person) -> Bool { a === p || b === p } }
  func isTalking(_ p: Person) -> Bool { chats.contains { $0.has(p) } }
  func talk(_ a: Person, _ b: Person, _ l: [Say], done: @escaping () -> Void = {}) { chats.append(Chat(a, b, l, now, done)); a.facing = b.floor + V3(0, 1.3, 0); b.facing = a.floor + V3(0, 1.5, 0) }
  private func converse() {
    for c in chats where now > c.next {
      let (me, you) = c.k % 2 == 0 ? (c.a, c.b) : (c.b, c.a); me.facing = you.top; you.facing = me.top
      if c.k >= c.lines.count { for p in [c.a, c.b] { p.facing = nil; if p.doing == .explain || p.doing == .laugh || p.doing == p.nature.standing { p.doing = nil } }; chats.removeAll { $0 === c }; c.done(); continue }
      say(me, c.lines[c.k]); if me.up > 0.5 || !works(me) { me.doing = c.k == c.lines.count - 1 && me.nature.kind == .cheerful ? .laugh : .explain }; if you.up > 0.5 { you.doing = you.nature.standing }; c.k += 1; c.next = max(me.quiet, now + 1.2) + 0.25
      if c.k == c.lines.count, you.nature.kind != .grumpy, !works(you), Bool.random() { you.doing = .laugh }
    }
  }

  // ---- Deciding ----

  func works(_ p: Person) -> Bool { p.isProject && (p.data.status == .working || p.data.needsYou || p.data.trouble != nil) }
  /// Has nothing to do and may be asked. People whose project is being worked on are left in peace.
  func isFree(_ p: Person) -> Bool { p.script.isEmpty && !works(p) && !isTalking(p) && (p.mode == .sitting || p.mode == .foot) && p.fall == 0 && !p.away && p.data.status != .asleep && !(p.isTeam && o.inMeeting) && !(p === o.helper && (o.spot == .helper || p.thinking || p.speaking)) && o.spot != .laptop(p.data.id) && now - p.hurt > 4 }
  /// How lively this hour is: tea at eleven and four, lunch at one, tired evenings.
  var rhythm: (move: Float, tea: Float, lunch: Float, nap: Float) {
    let h = hour, tea = max(smooth(10.3, 10.9, h) * (1 - smooth(11.5, 12, h)), smooth(15.6, 16.1, h) * (1 - smooth(17.2, 17.8, h))), lunch = smooth(12.8, 13.05, h) * (1 - smooth(13.9, 14.2, h)); let day = smooth(6, 8.5, h) * (1 - smooth(18.5, 21.5, h)); return (0.3 + 0.7 * day, 1 + 2.6 * tea, lunch, 0.5 + 1.8 * (1 - day) + (h > 14 && h < 15.5 ? 1.2 : 0))
  }
  /// How many may be on their feet at once.
  /// How many may be on their feet at once. An office is a place where people sit: one or two walking is alive, seven is a railway station.
  var most: Int { max(1, Int(Float([1, 2, 5][mood.rawValue]) * min(1, rhythm.move) + 0.5)) }
  private var walkAt = 0.0 // the next one may get up

  func think() {
    if now < next { return }; next = now + 0.25; if rows != o.place.rows { rows = o.place.rows; ways = Ways(o.place) }
    converse(); let all = o.everyone, feet = all.filter { $0.mode == .foot || !$0.script.isEmpty && $0.up > 0 }.count
    for p in all { // projects come first: whoever has real work goes to the desk
      if works(p) && (p.mode == .foot || !p.script.isEmpty) && p.busyWith != "back to work" && p.fall == 0 && (p.mode == .foot || p.mode == .sitting) { if p.mode == .foot { say(p, Say("Work! Coming!", "Kaam aa gaya!")) }; recall(p) }
      if p.isTeam && o.inMeeting && p.mode == .foot && p.busyWith != "back to work" && p.fall == 0 { say(p, Say("Sorry, sorry, coming!", "Sorry, sorry, aa gaye!")); recall(p, hurry: 2) }
      if p.isTeam && o.inMeeting && p.mode == .sitting && !p.script.isEmpty { p.script = []; p.doing = nil; p.busyWith = nil; p.carry = nil; p.slide = 0 }
    }
    director.think(); if still { return }
    greetUser(all); tidy()
    func dozing(_ p: Person) -> Bool { p.data.status == .asleep && p.script.isEmpty && p.mode == .sitting && now - p.hurt > 4 && o.spot != .laptop(p.data.id) && !works(p) }
    let waiting = all.filter { $0.restless < now && (isFree($0) || dozing($0)) }
    guard let p = waiting.randomElement() else { return }; if p.data.status == .asleep && Float.random(in: 0...1) > 0.16 * rhythm.move { p.restless = now + Double.random(in: 30...120); return } // sleepers mostly sleep
    if feet >= most || now < walkAt || Float.random(in: 0...1) < 0.38 { settle(p) } else if wander(p) { walkAt = now + Double.random(in: [70...150, 22...55, 4...10][mood.rawValue]) } else { settle(p) }
  }

  /// Small things at the desk.
  private func settle(_ p: Person) {
    if p.data.status == .asleep || !isFree(p) || p.desk == nil && p.isTeam && o.inMeeting { p.restless = now + 20; return }; let n = p.nature
    func some(_ a: Double, _ b: Double) -> Double { Double.random(in: a...b) }
    var list: [(Float, [Act])] = [(1, [.be(.stretch, 2.6)])]
    list.append((0.8, [.be(.phone, some(6, 14)), .take(nil)]))
    list.append((0.7 * n.files, [.take(.file), .be(.read, some(9, 22)), .take(nil)]))
    list.append((0.6, [.be(.lookUp, 1.8), .say(Speech.clock.randomElement()!)]))
    list.append((n.kind == .grumpy ? 1.5 : 0.5, [.take(.paper), .be(.news, some(14, 30)), .take(nil)]))
    list.append((1.2, [.say(Speech.habits[n.kind]!.randomElement()!)]))
    list.append((0.8, [.be(.chin, 8)])); list.append((0.7, [.be(.behindHead, 9)])); list.append((1.5 * n.tea, [.be(.sip, 12)]))
    list.append((1.6 * n.nap * rhythm.nap, [.be(.asleep, Double.random(in: 25...70)), .be(.stretch, 2.4)])); if rhythm.lunch > 0.5 { list.append((6, [.take(.tiffin), .be(.sip, 20), .take(nil)])) }
    var acts = weighted(list); if case let .be(d, s)? = acts.first, d == .phone { acts = [.run { [weak self] in self?.ring($0) }, .be(.chin, 1.3), .take(.phone), .run { [weak self] q in self?.say(q, Speech.phone.randomElement()!, s * 0.6) }, .be(.phone, s), .take(nil)] }
    start(p, "at the desk", acts)
  }
  private func ring(_ p: Person) { o.sound(.ring(1 / (1 + simd_length(p.b.at - o.cam.at) * 0.35))) }
  private func weighted(_ l: [(Float, [Act])]) -> [Act] { var x = Float.random(in: 0..<l.reduce(0) { $0 + $1.0 }); for (w, a) in l { x -= w; if x < 0 { return a } }; return l[0].1 }

  /// Getting up for something. False if there was no place for it.
  private func wander(_ p: Person) -> Bool {
    let n = p.nature, r = rhythm, sleepy = p.data.status == .asleep; if sleepy { p.wake = now + 200 }
    let teaTime: Float = 1.5 * n.tea * r.tea, out: Float = 0.35 + 0.8 * r.lunch, boss: Float = o.spot == .seat ? 0.25 : 0
    let kinds: [(String, Float)] = [("tea", teaTime), ("water", 0.8), ("chat", 1.5 * n.chat), ("window", 0.8 * n.window), ("notice", 0.7), ("files", 0.9 * n.files), ("copier", 0.5 * n.files), ("out", out), ("walk", 0.4), ("boss", boss), ("phone", 0.45)]
    var x = Float.random(in: 0..<kinds.reduce(0) { $0 + $1.1 }), what = "tea"; for (k, w) in kinds { x -= w; if x < 0 { what = k; break } }
    let back = home(p) + (sleepy ? [.run { [weak self] q in q.wake = (self?.now ?? 0) + 6 }] : [])
    switch what {
    case "tea": guard let c = claim(p, Self.tea) else { return false }
      start(p, "tea", leave(p) + [.go(c.at), .turn(V3(4.55, 0, 9.18)), .run { [weak self] _ in self?.o.steam() }, .be(.pour, 2.6), .take(.glass), .turn(c.look), .run { [weak self] q in self?.join(q, "tea") }, .be(.sip, Double.random(in: 8...16)), .wait(25) { [weak self] q in self?.isTalking(q) == false }, .run { [weak self] q in if Bool.random() { self?.say(q, Speech.tea.randomElement()!) } }, .take(.glass)] + home(p) + [.run { [weak self] q in q.chai = (self?.now ?? 0) + 90 }])
    case "water": guard let c = claim(p, [Self.water]) else { return false }; start(p, "water", leave(p) + [.go(c.at), .turn(c.look), .be(.pour, 1.8), .take(.tumbler), .be(.sip, 6), .take(nil)] + back)
    case "chat": let list = o.everyone.filter { $0 !== p && isFree($0) && $0.mode == .sitting && $0.desk != nil && $0.isProject && simd_length($0.floor - p.floor) < 14 }; guard let q = list.randomElement() else { return false }; visit(p, q)
    case "window": let k = Int.random(in: 0..<o.place.rows * 2); guard let c = claim(p, [window(k)]) else { return false }; start(p, "window", leave(p) + [.go(c.at), .turn(c.look), .be(n.standing, 4), .say((o.weather.rain > 0.3 ? [Say("Now it really rains.", "Ab sach mein baarish aa gayi.")] : Speech.window).randomElement()!), .be(n.standing, 6)] + back)
    case "notice": guard let c = claim(p, Self.notice) else { return false }; start(p, "notice", leave(p) + [.go(c.at), .turn(c.look), .be(.behindBack, 7), .be(.point, 1.6), .be(.chin == n.seated ? .crossed : .hipHand, 3)] + back)
    case "files": let c0 = cupboard(Int.random(in: 0..<4)); guard let c = claim(p, [c0]) else { return false }; let many = Float.random(in: 0...1) < 0.55
      start(p, "files", leave(p) + [.go(c.at), .turn(c.look), .run { [weak self] _ in self?.o.sound(.cupboard) }, .be(.fix, 3.4), .take(many ? .stack : .file), .run { [weak self] q in if many, let self, Double.random(in: 0...1) < [0.05, 0.14, 0.3][mood.rawValue] { DispatchQueue.main.asyncAfter(deadline: .now() + Double.random(in: 2...5)) { if q.carry == .stack && q.mode == .foot { self.trip(q) } } } }] + home(p) + [.take(.file), .be(.read, 14), .take(nil)])
    case "copier": guard let c = claim(p, [Self.copier]) else { return false }; start(p, "copier", leave(p) + [.take(.file), .go(c.at), .turn(c.look), .run { [weak self] _ in self?.o.copy() }, .be(.fix, 4), .be(n.standing, 5), .be(.read, 3), .take(.file)] + back)
    case "out": if p.isTeam { return false }; start(p, "outside", leave(p) + [.go(Ways.stairs[1]), .hide(Double.random(in: 40...110))] + home(p))
    case "walk": guard let c = claim(p, [window(Int.random(in: 0..<o.place.rows * 2))]) else { return false }; let k = c.at, x: Float = [-3.25, 0, 3.25][p.seat % 3]; start(p, "a walk", leave(p) + [.go(V3(x, 0, -1.85 - 3 * Float(p.seat % o.place.rows))), .be(.stretch, 2.6), .go(k), .be(n.standing, 3)] + back)
    case "phone": guard let c = claim(p, [0, -3.25, 3.25, -5.85].shuffled().map { (x: Float) in Corner(name: "call \(x)", at: V3(x, 0, 1.75), look: V3()) }) else { return false }; let k = c.at, e = V3(k.x + 2.6, 0, 1.75); start(p, "a call", [.run { [weak self] in self?.ring($0) }, .be(.chin, 1.2)] + leave(p) + [.take(.phone), .run { $0.doing = .phone }, .go(k), .run { [weak self] q in q.doing = .phone; self?.say(q, Speech.phone.randomElement()!) }, .go(e), .run { $0.doing = .phone }, .go(k), .be(.phone, 6), .take(nil)] + back)
    default: guard taken["boss"] == nil else { return false }; taken["boss"] = p.data.id; start(p, "to see you", leave(p) + [.go(V3(-0.5, 0, 5.3)), .turn(V3(0, 0, 8.1)), .be(.wave, 1.4), .say([Say("All well, boss. Carry on.", "Sab theek hai boss."), Say("I only wanted to see the clock.", "Bas ghadi dekhni thi."), Say("Shall I bring you tea?", "Boss, chai laayein?")].randomElement()!), .be(n.standing, 3.4)] + back) }
    return true
  }
  /// Goes over to somebody's desk for a few words.
  func visit(_ p: Person, _ q: Person, _ lines: [Say]? = nil, then: [Act] = []) {
    let side: Float = p.floor.x < q.home.x ? -1 : 1, x = clamp(q.home.x + side * 1.12, -8.6, 8.6), at = V3(x, 0, q.home.z - 0.1)
    var all = Speech.chats; if o.spot == .walk && simd_length(o.me - q.floor) < 5 { all = Speech.boss } else if rhythm.lunch > 0.5 { all += Speech.lunch } else if hour > 21 || hour < 5 { all = Speech.night }
    let l = lines ?? all.randomElement()!
    guard let spot = claim(p, [Corner(name: "beside \(q.seat) \(side)", at: at, look: q.floor), Corner(name: "beside \(q.seat) \(-side)", at: V3(clamp(q.home.x - side * 1.12, -8.6, 8.6), 0, at.z), look: q.floor)]) else { return }
    start(p, "a chat", leave(p) + [.go(spot.at), .turn(q.floor), .run { [weak self] a in guard let self, q.mode == .sitting, !works(q) else { return }; talk(a, q, l) }, .wait(24) { [weak self] a in self?.isTalking(a) == false }, .be(p.nature.standing, 0.6)] + then + home(p))
  }
  /// Two people at the same corner start talking by themselves.
  private func join(_ p: Person, _ what: String) { if let q = o.everyone.first(where: { $0 !== p && $0.busyWith == what && $0.up >= 1 && simd_length($0.vel) < 0.2 && !isTalking($0) && simd_length($0.floor - p.floor) < 2.2 }) { talk(p, q, Speech.chats.randomElement()!) } }

  /// What you threw does not stay on the floor. Somebody looks at it, picks it up and puts it on their desk.
  private func tidy() {
    if o.everyone.filter({ $0.busyWith == "tidying" }).count > 1 { return }
    guard let t = o.things.first(where: { $0.thrown > 0 && $0.still && now - $0.thrown > 3.5 && $0 !== o.held && $0.b.at.y < 0.3 && $0.b.at.z < 2.4 && $0.b.at.z > o.place.far + 0.8 && abs($0.b.at.x) < Place.side - 0.5 }) else { return }
    let at = V3(t.b.at.x, 0, t.b.at.z); guard let p = near(at, 14, desk: true), let desk = p.desk else { return }; t.thrown = 0; let spot = beside(at, from: p.floor, 0.45)
    let words: Say = t.kind == .duck ? Say("A duck. Is it on the payroll?", "Batakh? Iski salary kaun deta hai?") : t.kind == .chappal ? Say("Whose chappal is this?", "Yeh chappal kiski hai?") : Say("Somebody could fall over this.", "Koi gir jaayega isse.")
    start(p, "tidying", [.run { $0.facing = at }, .be(.rest, 1.1), .run { $0.facing = nil }] + leave(p) + [.go(spot), .turn(at), .be(.fix, 0.9), .run { [weak self] q in if let self, t !== o.held, simd_length(t.b.at - q.b.at) < 1.6 { q.holds = t; self.say(q, words) } }, .be(.rest, 0.8), .go(p.stand), .turn(p.home + V3(0, 0, 2)), .run { [weak self] q in if q.holds === t { q.holds = nil; t.b.at = desk.point(V3(0.52, 0.775 + t.b.r, 0.02)); t.still = true; if t.kind == .duck { self?.o.sound(.squeak) } } }, .down])
  }
  /// Woken by a flying chappal, somebody has always been busy.
  func caught(_ p: Person) { if works(p) || !p.isProject { return }; p.wake = now + 30; start(p, "caught", [.be(.startled, 0.9), .take(.file), .say([Say("I was thinking with closed eyes!", "Aankh band karke soch rahe the!"), Say("Reading. Obviously reading.", "Padh rahe the. Bilkul padh rahe the."), Say("Who? Me? Working!", "Kaun? Hum? Kaam kar rahe hain!")].randomElement()!), .be(.read, 13), .take(nil)]) }

  /// People notice you: sleepers jump when you come close, others nod.
  private func greetUser(_ all: [Person]) {
    guard o.spot == .walk else { return }
    for p in all where p.mode == .sitting && simd_length(p.floor - o.me) < 2.1 && now - p.late > 90 { let napping = p.doing == .asleep, asleep = p.data.status == .asleep && now > p.wake; if !(napping || asleep) || works(p) || !p.isProject { continue }
      p.late = now; p.wake = now + 14; start(p, "caught", [.be(.startled, 1), .say(Speech.caught.randomElement()!), .be(.rest, 4)]); o.sound(.squeak) }
  }
  /// The bell on your desk: a few heads come up, and one stands.
  func bell() { for (k, p) in o.everyone.filter({ isFree($0) && $0.mode == .sitting }).shuffled().prefix(5).enumerated() { p.facing = V3(0, 1.3, 8); let q = p; DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { q.facing = nil }; if k < 2 { say(p, Speech.bell[k]) } } }

  /// When the office opens, life is already going on: some are at the tea, one at a window, one on the way with files.
  func begin() {
    let free = o.everyone.filter { $0.isProject && $0.data.status == .awake && !$0.data.newHire && $0.mode == .sitting }.shuffled(); for p in o.everyone { p.restless = now + Double.random(in: 3...70) }; if still || free.count < 3 { return }
    func put(_ p: Person, _ at: V3, _ look: V3) { p.chair = .move(p.home + Q(angle: p.face, axis: V3(0, 1, 0)).act(V3(0, 0, -0.42))) * .turn(y: p.face); (p.mode, p.up, p.slide) = (.foot, 1, 1); p.b.at = at + V3(0, 0.5, 0); p.heading = atan2(look.x - at.x, look.z - at.z) }
    if hour > 8 && hour < 10.5 { // the morning: they come in one after another
      let hello = [Say("Good morning, boss.", "Good morning boss."), Say("The traffic. You know.", "Traffic. Aap toh jaante ho."), Say("Is there tea already?", "Chai bani kya?"), Say("Not late. The clock is early.", "Late nahi. Ghadi aage hai.")]
      for (k, p) in free.prefix(max(2, most)).enumerated() { put(p, Ways.stairs[1] - V3(0, 0, Float(k) * 0.6), Ways.stairs[0]); p.away = k > 0; p.carry = [.tiffin, .paper, nil, .file][k]; start(p, "arriving", (k > 0 ? [.hide(Double(k) * 7)] : []) + [.say(hello[k])] + home(p) + [.take(nil)]) }
    }
    for (k, p) in free.dropFirst(hour > 8 && hour < 10.5 ? max(2, most) : 0).prefix(hour > 8 && hour < 10.5 ? 0 : most).enumerated() {
      switch k {
      case 0, 1: if let c = claim(p, Self.tea) { put(p, c.at, c.look); p.carry = .glass; start(p, "tea", [.run { [weak self] q in self?.join(q, "tea") }, .be(.sip, 12 + Double(k) * 5), .wait(25) { [weak self] q in self?.isTalking(q) == false }] + home(p)) }
      case 2: if let c = claim(p, [window(Int.random(in: 0..<4))]) { put(p, c.at, c.look); start(p, "window", [.be(p.nature.standing, 9), .say(Speech.window.randomElement()!), .be(p.nature.standing, 5)] + home(p)) }
      case 3: put(p, V3(0.2, 0, o.place.far + 4), V3(0, 0, 0)); p.carry = .stack; start(p, "files", home(p))
      default: _ = wander(p) } }
  }
}
