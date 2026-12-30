import AppKit
import simd

enum Status { case working, awake, asleep }

/// One project, as the office sees it.
struct Project: Identifiable, Equatable {
  var id = "", name = "" // the folder, and what it is called
  var last = Date.distantPast, status = Status.awake
  var newHire = false, needsYou = false, finished = false
  var doing: String?, session: String?, trouble: String? // trouble: Claude could not go on, in its own words
}

/// Something that can fly through the room.
struct Body { var at: V3, vel = V3(), r: Float, slip: Float = 2.6, heavy = false }

final class Thing {
  let kind: Props.Kind; var b: Body, turn: Q, spin = V3(), still = true, again = 0.0, thrown = 0.0 // thrown: when you threw it, until somebody has tidied it up
  init(_ k: Props.Kind, _ at: V3, _ angle: Float = 0) { kind = k; b = Body(at: at, r: Props.size[k.rawValue], slip: k == .ball ? 0.7 : 2.6, heavy: Props.heavy[k.rawValue]); turn = Q(angle: angle, axis: V3(0, 1, 0)) }
  var name: String { Props.names[kind.rawValue] }
}

struct Pose { var at = V3(), yaw: Float = 0, pitch: Float = 0, fov: Float = 1, shift: Float = 0
  var aim: Q { Q(angle: yaw, axis: V3(0, 1, 0)) * Q(angle: pitch, axis: V3(1, 0, 0)) } }

/// Where you are looking from.
enum Spot: Equatable { case seat, walk, laptop(String), helper, meeting, letter, radio }
enum Target: Equatable { case project(String), helper, meeting, letter, radio, kettle, thing(Int) }
enum Noise { case thud(Float), key(Float), clap, step, foot(Float, Bool), squeak, whoosh, splash(Float), ting, crack, click, buzz, creak(Float), cupboard, clink, paper, ring(Float), bird(Float), motor(Float), fanDying(Float), jam, thunder, horn(Float), sparrow(Float), announce(String) }
struct Weather { var rain: Float = 0, wind: Float = 0.25 }

/// The office as a place: who sits where, how they move, and what you do to them.
final class Office {
  let r: Renderer, kit: Kit, props: Props
  var place: Place { r.stage.place }
  private(set) var people: [String: Person] = [:], things: [Thing] = [], team: [Person] = [], helper: Person
  var now = 0.0, calm = false // calm: the Mac is set to reduce motion
  var sound: (Noise) -> Void = { _ in }, note: (String) -> Void = { _ in }, facts: (String) -> Facts? = { _ in nil }, seated: (Person) -> Void = { _ in }, grown: () -> Void = {}, music = false
  private(set) var everyone: [Person] = [], life: Life!, step: Float = 1 / 60; var weather = Weather(), inMeeting = false

  init(_ r: Renderer, rows: Int = 5) {
    self.r = r; r.stage = Stage(r, rows: rows); kit = Kit(r, r.stage.code, r.stage.badge); props = Props(r, kit, r.stage.surfaces); r.ready(); picture = Scene(parts: r.parts.count)
    let h = Place.assistantSeat; helper = Person(Project(id: "assistant", name: "Assistant"), Look(helper: ()), Nature.team[7], seat: 1000, home: h - V3(0.11, 0, 0), face: -.pi / 2, desk: .move(h.x - 0.78, 0, h.z) * .turn(y: -.pi / 2))
    for (k, s) in Place.meetingSeats.enumerated() { team.append(Person(Project(id: "team\(k)", name: ""), Look(team: k), Nature.team[k], seat: 1001 + k, home: s.0, face: s.1, desk: nil)) }
    furnish(); everyone = team + [helper]; life = Life(self)
  }

  // ---- Who sits where ----

  static let doorSeats = [5, 3] // kept free for new people, nearest the way in
  private var started = false, signNames: [Int: String] = [:]
  static func home(_ seat: Int) -> V3 { Place.seat(seat) + V3(0, 0, 0.11) }
  static func desk(_ seat: Int) -> M4 { let s = Place.seat(seat); return .move(s.x, 0, s.z + 0.78) }

  /// The newest staff list. Whoever is new gets a desk; whoever left gives theirs up.
  func update(_ list: [Project], arriving: String? = nil, opening: Bool = false) {
    let here = Set(list.map(\.id)); for id in people.keys where !here.contains(id) { signNames[people[id]!.seat] = nil; paint(sign: people[id]!.seat, ""); people[id] = nil }
    var taken = Set(people.values.map(\.seat)), full = false
    for d in list {
      if let p = people[d.id] { p.data = d; continue }
      var seat = (started ? Self.doorSeats.first { !taken.contains($0) } : nil) ?? 0
      if taken.contains(seat) || seat == 0 { while taken.contains(seat) || (Self.doorSeats.contains(seat) && !started) { seat += 1 } }
      if seat >= place.rows * 6 { full = true; continue } // comes in as soon as the hall is bigger
      taken.insert(seat)
      let p = Person(d, Look(d.id), Nature(d.id), seat: seat, home: Self.home(seat), face: 0, desk: Self.desk(seat)); people[d.id] = p
      p.lid = d.status == .asleep ? -1.56 : 0.3; p.lamp = d.status == .asleep ? 0 : 1; p.fan = d.status == .asleep ? 0 : 1; if d.status == .asleep { p.held.lean = 0.93 }; p.restless = now + Double.random(in: 5...60)
      if d.id == arriving { arrive(p) }
      var dice = Dice(d.id + "desk"), z = p.home.z + 0.62; if dice.next() < 0.75 { things.append(Thing(.tumbler, V3(p.home.x + dice.pick([-0.33, 0.3]), 0.8175, z - 0.1))) }; if dice.next() < 0.12 { z += 0.1; things.append(Thing(.duck, V3(p.home.x - 0.62, 0.845, z), dice.next() * 6)) }
    }
    for p in people.values where signNames[p.seat] != p.data.name { signNames[p.seat] = p.data.name; paint(sign: p.seat, p.data.name) }
    everyone = Array(people.values).sorted { $0.seat < $1.seat } + team + [helper] + guests; if !opening && !full && !started { started = true; life.begin() }; relight(); if full { grow(Self.rows(for: list.count)) }
  }
  static func rows(for people: Int) -> Int { max(5, (people + doorSeats.count + 5) / 6 + 1) } // one row to spare, so growing stays rare
  private var growing = false
  /// Builds a longer hall aside, with its signs and its light, and moves in when it is ready.
  private func grow(_ rows: Int) {
    if growing { return }; growing = true; let names = signNames, r = r, light = Light(hour: hour, day: day), on = lit ?? []
    DispatchQueue.global(qos: .userInitiated).async {
      let s = Stage(r, rows: rows); for (k, n) in names { s.pictures.repaint(s.place.signs[k]) { shopBoard(n, $0, $1) } }
      let own = r.stage.place.rows * 6; s.bake(light, Self.lamps(s.place) { $0 < s.place.rows * 6 ? $0 < own && on.indices.contains($0) && on[$0] : true }, atOnce: true)
      DispatchQueue.main.async { r.stage = s; self.growing = false; self.repaint = true; self.lit = nil; self.litHour = -9; self.grown() }
    }
  }
  private func paint(sign k: Int, _ name: String) { signNames[k] = name.isEmpty ? nil : name; if k < place.signs.count { r.pictures.repaintSoon(place.signs[k]) { if name.isEmpty { $0.fill($1, CGColor(srgbRed: 0.553, green: 0.341, blue: 0.188, alpha: 1)) } else { shopBoard(name, $0, $1) } } } }
  /// Spilled tea and paper on the floor. Gone after a while: somebody always cleans up.
  struct Mess { let at: V3, colour: UInt32, size: Float, paper: Bool, turn: Float, until: Double, since: Double }
  private(set) var messes: [Mess] = []
  func spill(_ at: V3, _ colour: UInt32) { messes.append(Mess(at: at, colour: colour, size: rnd(0.16, 0.26), paper: false, turn: rnd(0, 6), until: now + 70, since: now)) }
  func papers(_ at: V3, _ n: Int) { for _ in 0..<n { let a = rnd(0, 6.28), r = rnd(0.05, 0.75); messes.append(Mess(at: at + V3(cos(a) * r, rnd(0.003, 0.012), sin(a) * r), colour: 0xffffff, size: 1, paper: true, turn: rnd(0, 6), until: now + Double.random(in: 14...20), since: now)) } }
  func clean(_ at: V3, _ far: Float) { messes.removeAll { simd_length($0.at - at) < far } }
  /// Something on the floor gets pushed along.
  func nudge(_ t: Thing, _ v: V3) { t.still = false; t.b.vel = v; t.spin = rnd3(5); if t.kind == .duck { sound(.squeak) } }
  func steam() { kettleOn = true; kettle = max(kettle, now + 5) }
  func copy() { sound(.jam) }

  /// People who only come by: somebody with a parcel, somebody with a stern face.
  private var guests: [Person] = []
  func guest(_ k: Int) -> Person {
    let l = k == 0 ? Look(0xa36a46, 0xc22f22, 0x1b1411, 0x23262e, body: 0, style: 0, beard: 1) : Look(0xc98f66, 0xdfe8f2, 0x6d6a68, 0x2b303b, body: 0, style: 7, beard: 1, glasses: true, long: true), n = k == 0 ? Nature(.cheerful, pace: 1.45, bounce: 0.6, standing: .hipHand) : Nature(.proud, pace: 0.8, bounce: 0.05, stoop: -0.03, swing: 0.5, standing: .behindBack)
    let p = Person(Project(id: "guest\(k)", name: ""), l, n, seat: 2000 + k, home: Ways.stairs[1], face: .pi, desk: nil); p.mode = .foot; p.up = 1; p.restless = .infinity; guests.append(p); everyone.append(p); return p
  }
  func dismiss(_ p: Person) { guests.removeAll { $0 === p }; everyone.removeAll { $0 === p } }
  var flickering = 7, rainUntil = 0.0 // one tube in the hall has been flickering for years

  /// Set when the calendar, the red counter and the notice board have to be painted again.
  var repaint = true

  private func arrive(_ p: Person) {
    p.mode = .arriving; p.b.at = V3(8.7, 0.5, 6.3); let h = p.home, x: Float = abs(h.x) > 6 ? copysign(8.45, h.x) : h.x + (h.x > 0 ? 1.3 : -1.3)
    p.path = [V3(6.6, 0, 4.4), V3(6.6, 0, 1.9), V3(x, 0, 1.9), V3(x, 0, h.z - 0.95), V3(h.x, 0, h.z - 0.95), h]
  }

  // ---- Light: a desk's fan and tube are on while its project is awake ----

  private var lit: [Bool]?, litHour: Float = -9
  var hour: Float = 12, day = 100, power: Float = 1 // power dips for a moment when the charger is pulled out
  /// `first`: before anybody is here, with every tube on.
  func relight(atOnce: Bool = false, first: Bool = false) {
    let own = place.rows * 6; var on = [Bool](repeating: true, count: place.tubes.count); for k in 0..<own { on[k] = false }; for p in people.values where p.data.status != .asleep { on[p.seat] = true }; if first { on = on.map { _ in true } }
    let light = Light(hour: hour, day: day), dark = light.sun.y < -0.15 && Light(hour: litHour, day: day).sun.y < -0.15; if on == lit && (abs(hour - litHour) < 0.2 || dark) && !atOnce { return } // at night nothing changes
    lit = on; litHour = hour; r.stage.bake(light, Self.lamps(place) { on[$0] }, atOnce: atOnce)
  }
  private static func lamps(_ p: Place, _ on: (Int) -> Bool) -> [Lamp] { p.room.lamps + p.tubes.indices.filter(on).map { Lamp(p.tubes[$0].0, p.tubes[$0].1, 0xfbf7ee, $0 < p.rows * 6 ? 1.85 : 2.6) } }

  // ---- Where you look from ----

  private(set) var spot = Spot.seat, cam = Pose(at: V3(0, 1.27, 8.1), fov: 0.84)
  private var start = Pose(), since = -9.0, seatYaw: Float = 0, seatPitch: Float = -0.045
  var aspect: Float = 1.6, zoom: Float = 1, aside: Float = 0, sideways: Float = 0, me = V3(0, 0, 7.2), yaw: Float = 0, pitch: Float = -0.1, speed = V3(), pace: Float = 0
  var flying: Bool { now - since < 0.95 } // the camera is on its way
  /// How far the flight has come, 0 to 1.
  var arrived: Float { calm ? 1 : Float(min(1, (now - since) / 0.95)) }

  func go(_ s: Spot) {
    if s == spot { return }
    if s == .walk, spot != .walk { if case .laptop = spot { me = V3(cam.at.x, 0, cam.at.z) } else if spot == .meeting { me = V3(cam.at.x, 0, cam.at.z) } else { me = V3(0, 0, 4.6) }; yaw = cam.yaw; pitch = clamp(cam.pitch, -0.3, 0.2); speed = V3() }
    start = cam; start.shift -= sideways; since = now; spot = s; zoom = 1; if s == .seat { seatYaw = 0; seatPitch = -0.045 }
  }
  func pose(_ s: Spot) -> Pose {
    let wide = max(0.84, 2 * atan(tan(0.55) / aspect)) // a narrow window still shows the width of the room
    switch s {
    case .seat: return Pose(at: V3(0, 1.27, 8.1), yaw: seatYaw, pitch: seatPitch, fov: 2 * atan(tan(wide / 2) / zoom))
    case .walk: return Pose(at: V3(me.x, 1.62 + (calm ? 0 : abs(sin(pace * .pi)) * 0.028 * min(1, simd_length(speed) / 3)), me.z), yaw: yaw, pitch: pitch, fov: 2 * atan(tan(max(1.12, 2 * atan(tan(0.62) / aspect)) / 2) / zoom))
    case let .laptop(id): guard let p = people[id], let d = p.desk else { return pose(.seat) }; return pose(screen: d)
    case .helper: return Pose(at: V3(0.3, 1.3, 6.6), yaw: atan2(-(helper.home.x - 0.3), -(helper.home.z - 6.6)), pitch: -0.1, fov: max(0.66, 0.72 / aspect), shift: aspect > 1.15 ? 0.44 : 0)
    case .meeting: // the register covers the lower part of the window, so what matters is held in the middle of the rest
      let eye = V3(-6.7, 1.98, 3.3), low = min(0.46, covered), base: Float = aspect > 1.15 ? 1.13 : 1.3, fov = base * (1 - 0.24 * look); func tilt(_ p: V3) -> Float { let d = p - eye; return atan2(d.y, sqrt(d.x * d.x + d.z * d.z)) - atan(low * 1.02 * tan(fov / 2)) }
      let d = lookAt - eye; return Pose(at: eye + V3(0, 0, 0.25 * look), yaw: .pi + bend(.pi, atan2(-d.x, -d.z)) * 0.62 * look, pitch: mix(tilt(V3(-6.7, 1.3, 7.1)), tilt(lookAt), 0.75 * look), fov: fov)
    case .letter: return Pose(at: V3(0.03, 1.44, 6.9), yaw: 0, pitch: -1.08, fov: 0.74)
    case .radio: return Pose(at: V3(2.72, 1.42, 8.3), yaw: -.pi / 2, pitch: -0.03, fov: max(0.55, 0.7 / aspect))
    }
  }
  static let screenTilt: Float = 0.3
  static func lid(_ desk: M4, _ open: Float) -> M4 { desk * .move(0, 0.7865, -0.0545) * .turn(x: open) }
  /// Right in front of a laptop, straight on, so that its screen fills the window.
  private func pose(screen desk: M4) -> Pose {
    let lid = Self.lid(desk, Self.screenTilt), out = simd_normalize(lid.way(V3(0, 0, -1))), mid = lid.point(V3(0, 0.1085, -0.0008)), fov: Float = 0.62, t = tan(fov / 2)
    let far = max(0.2 / (2 * t * 0.865), 0.32 / (2 * t * aspect * 0.95)), a = -out
    return Pose(at: mid + out * far - V3(0, 0.004, 0), yaw: atan2(-a.x, -a.z), pitch: asin(a.y), fov: fov)
  }
  /// The corners of that screen in the window, from 0 to 1, measured from the bottom left.
  func screenBox(_ id: String) -> (low: V2, high: V2)? {
    guard let d = people[id]?.desk else { return nil }; let lid = Self.lid(d, Self.screenTilt), v = view(pose(.laptop(id)))
    let q = [V3(0.16, 0.0085, -0.0008), V3(-0.16, 0.2085, -0.0008)].map { p -> V2 in let c = v * V4(lid.point(p), 1); return V2(c.x, c.y) / c.w * 0.5 + 0.5 }
    return (q[0], q[1])
  }
  func view(_ p: Pose) -> M4 { Scene.view(p, p.aim, aspect) }
  /// A point in the window, -1 to 1. Nothing if it is behind you.
  func seen(_ p: V3) -> V2? { let c = view(cam) * V4(p, 1); return c.w > 0.05 ? V2(c.x, c.y) / c.w : nil }

  /// Looking round: by hand while seated, with the mouse while walking.
  func turn(_ dx: Float, _ dy: Float) {
    if spot == .walk { yaw -= clamp(dx, -200, 200) * 0.0023; pitch = clamp(pitch - clamp(dy, -200, 200) * 0.0023, -1.35, 1.35) }
    else if spot == .seat { seatYaw = clamp(seatYaw - dx * 0.0016, -2.2, 2.2); seatPitch = clamp(seatPitch - dy * 0.0016, -0.9, 0.7) }
  }
  var pressed = Set<String>() // of forward, back, left, right, run
  private func walk(_ dt: Float) {
    func on(_ k: String) -> Float { pressed.contains(k) ? 1 : 0 }
    let f = on("forward") - on("back"), s = on("right") - on("left"), v = (pressed.contains("run") ? 6.4 : 3.5) / max(1, sqrt(f * f + s * s)), (sn, cs) = (sin(yaw), cos(yaw))
    speed = ease(speed, V3((cs * s - sn * f) * v, 0, (-sn * s - cs * f) * v), 11, dt)
    for _ in 0..<3 {
      me += speed * dt / 3
      for w in place.walls where w.low.y < 1.4 { keepOff(V3(clamp(me.x, w.low.x, w.high.x), 0, clamp(me.z, w.low.z, w.high.z)), 0.27) }
      for p in everyone where !p.away { if p.mode == .sitting { keepOff(p.floor, 0.55) } else if p.mode == .foot { keepOff(p.floor, 0.36); if p.isProject { keepOff(p.chair.spot, 0.4) } } }
      me.x = clamp(me.x, -Place.side + 0.3, Place.side - 0.3); me.z = clamp(me.z, place.far + 0.3, Place.back - 0.3)
    }
    let l = simd_length(speed), before = pace.rounded(.down); pace += l * dt / 1.5; if l > 1 && pace.rounded(.down) != before { sound(.step) }
  }
  private func keepOff(_ q: V3, _ r: Float) { let d = me - q, l = simd_length(d); if l > 0.0001 && l < r { me = q + d / l * r } }

  // In the meeting the camera leans a little towards whoever speaks, or towards the screen.
  var focus: V3?, covered: Float = 0.42; private var look: Float = 0, lookAt = V3(-6.7, 1.3, 7.1), screenUntil = -9.0
  var showing: Bool { now < screenUntil }
  func lookAtScreen() { screenUntil = now + 11 }
  /// True when a point of the window is on the meeting room's screen.
  func onScreen(_ at: V2) -> Bool { let d = ray(at), m = Place.screenMid; if d.z < 0.01 { return false }; let p = cam.at + d * ((m.z - cam.at.z) / d.z) - m; return abs(p.x) < Place.screenSize.x / 2 && abs(p.y) < Place.screenSize.y / 2 }

  var testCam: Pose? // for the checks
  private func moveCamera(_ dt: Float) {
    if let t = testCam { cam = t; return }
    let f = calm ? nil : focus; look = ease(look, f == nil ? 0 : 1, 1.5, dt); if let f { lookAt = ease(lookAt, f, look < 0.1 ? 9 : 2.2, dt) }
    if spot == .walk { walk(dt) }; sideways = ease(sideways, aside, 9, dt); defer { cam.shift += sideways }
    let to = pose(spot), u = smooth(0, 1, arrived); if u >= 1 { cam = to; return }
    var p = Pose(); let up = sin(u * .pi) * min(0.5, simd_length(to.at - start.at) * 0.06) // a small arc over the desks
    p.at = mix(start.at, to.at, u) + V3(0, up, 0); var d = bend(start.yaw, to.yaw); if abs(d) > 3.0 { d = abs(d) * (to.at.x > 0 ? 1 : -1) }
    (p.yaw, p.pitch, p.fov, p.shift) = (start.yaw + d * smooth(0.15, 1, u), mix(start.pitch, to.pitch, u), mix(start.fov, to.fov, u), mix(start.shift, to.shift, u)); cam = p
  }

  // ---- Pointing: works from any distance ----

  func ray(_ at: V2) -> V3 { let t = tan(cam.fov / 2); return simd_normalize(cam.aim.act(V3((at.x + cam.shift) * t * aspect, at.y * t, -1))) }
  /// What is under a point of the window. People win over things, and far away a near miss still counts.
  func pick(_ at: V2) -> Target? {
    let d = ray(at), eye = cam.at; var best: Target?, score: Float = 1
    func test(_ t: Target, _ pts: [V3], _ r: Float, reach: Float = 99, slack: Float = 0.013) {
      for p in pts { let q = p - eye, along = simd_dot(q, d); if along < 0.1 || along > reach { continue }; let miss = simd_length(q - d * along) / along, big = r / along, v = miss < big ? miss / big * 0.5 + along * 0.004 : miss < max(big, slack) ? 0.5 + miss / max(big, slack) * 0.5 : 9; if v < score { score = v; best = t } }
    }
    for p in people.values { let h = p.home; if !p.away { test(.project(p.data.id), p.mode == .foot ? [p.b.at + V3(0, 1.05, 0), p.b.at + V3(0, 0.65, 0), p.b.at + V3(0, 0.2, 0)] : [p.b.at + V3(0, 0.6, 0), p.b.at + V3(0, 0.25, 0)], 0.27) }; test(.project(p.data.id), (-3...3).map { h + V3(Float($0) * 0.22, 0.5, 1.02) }, 0.2, slack: 0) }
    test(.helper, [helper.b.at + V3(0, 0.6, 0), helper.b.at + V3(0, 0.25, 0)], 0.26, reach: 12); test(.helper, [bellAt], 0.08, reach: 5)
    for p in team { test(.meeting, [p.b.at + V3(0, 0.6, 0)], 0.3) }; test(.meeting, [Place.meetingTable + V3(0, 0.8, 0)], 0.6)
    test(.letter, [padAt], 0.2, reach: 4); test(.radio, [V3(3.8, 1.34, 8.3)], 0.24, reach: 9); test(.kettle, [V3(4.55, 0.95, 9.18)], 0.2, reach: 9)
    if spot == .walk { for (k, t) in things.enumerated() where t !== held { test(.thing(k), [t.b.at], max(t.b.r, 0.07) + 0.04, reach: 2.6) } }
    return best
  }
  /// Which person at the meeting table is under a point of the window.
  func member(_ at: V2) -> Int? { let d = ray(at); return team.indices.map { k -> (Int, Float) in let q = team[k].b.at + V3(0, 0.55, 0) - cam.at, a = simd_dot(q, d); return (k, a > 0 ? simd_length(q - d * a) : 9) }.filter { $0.1 < 0.34 }.min { $0.1 < $1.1 }?.0 }
  let bellAt = V3(0.42, 0.785, 6.66), padAt = V3(0.03, 0.79, 6.55)

  // ---- Flying and falling ----

  /// One ball against the room and everything solid in it. True while it lies on something.
  private func fly(_ b: inout Body, _ dt: Float, _ bounce: Float) -> Bool {
    var resting = false, hard: Float = 0
    func push(_ d: V3) { let into = simd_dot(b.vel, d); if d.y > 0.6 { resting = true }; if into < 0 { b.vel -= d * into * (1 + (into < -0.8 ? bounce : 0)); hard = max(hard, -into) } }
    b.vel.y -= 13 * dt; let low = V3(-Place.side, 0, place.far) + b.r, high = V3(Place.side, Place.high, Place.back) - b.r
    for _ in 0..<3 { // in three small steps, so nothing fast passes through a wall
      b.at += b.vel * dt / 3
      for k in 0..<3 { var n = V3(); if b.at[k] < low[k] { b.at[k] = low[k]; n[k] = 1; push(n) } else if b.at[k] > high[k] { b.at[k] = high[k]; n[k] = -1; push(n) } }
      for w in place.walls { let q = simd_clamp(b.at, w.low, w.high), d = b.at - q, gap = simd_length(d); if gap >= b.r { continue }; let n = gap > 0 ? d / gap : V3(0, 1, 0); b.at = (gap > 0 ? q : V3(q.x, w.high.y, q.z)) + n * b.r; push(n) }
    }
    if resting { let drag = exp(-b.slip * dt); b.vel.x *= drag; b.vel.z *= drag }
    if hard > 1.5 { sound(.thud(min(8, hard * (b.heavy ? 1 : 0.35)) / (1 + simd_length(b.at - cam.at) * 0.3))) }
    return resting
  }
  private func spun(_ q: Q, _ way: V3, _ dt: Float) -> Q { let l = simd_length(way); return l < 1e-4 ? q : simd_normalize(Q(angle: l * dt, axis: way / l) * q) }

  private func move(_ t: Thing, _ dt: Float) {
    if t.still || t === held { return }
    let v = simd_length(t.b.vel), resting = fly(&t.b, dt, t.kind == .duck || t.kind == .ball ? 0.68 : 0.34)
    if resting {
      t.spin = V3(t.b.vel.z, 0, -t.b.vel.x) / max(t.b.r, 0.05) // rolls, and comes to rest on a flat side
      var up = V3(0, -9, 0); for a in [V3(1, 0, 0), V3(-1, 0, 0), V3(0, 1, 0), V3(0, -1, 0), V3(0, 0, 1), V3(0, 0, -1)] { let s = t.turn.act(a); if s.y > up.y { up = s } }
      if v < 1.2 { t.turn = simd_normalize(simd_slerp(Q(angle: 0, axis: V3(0, 1, 0)), Q(from: up, to: V3(0, 1, 0)), 1 - exp(-9 * dt)) * t.turn) }
      if v < 0.1 && (up.y > 0.995 || t.kind == .ball) { t.still = true }
    }
    t.turn = spun(t.turn, t.spin, dt)
    if v < 3 || now < t.again { return }
    for p in people.values where p.mode != .back && simd_length(V3(t.b.at.x - p.b.at.x, t.b.at.y - clamp(t.b.at.y, p.b.at.y, p.b.at.y + 0.75), t.b.at.z - p.b.at.z)) < max(t.b.r, 0.06) + 0.25 {
      hit(p, simd_normalize(V3(t.b.vel.x, 0, t.b.vel.z) + 1e-4), t.b.heavy ? v * 0.8 : 2.2, t.b.heavy ? 3.2 : 0); if t.kind == .duck { sound(.squeak) }
      t.b.vel *= -0.3; t.b.vel.y = 2.4; t.again = now + 0.5; return
    }
  }

  // ---- People ----

  func say(_ p: Person, _ words: String, _ seconds: Double = 3.6) { p.words = words; p.quiet = now + seconds }
  private func ouch(_ p: Person) -> String {
    var l: [String] = []; let d = p.data, f = facts(d.id)
    if d.needsYou { l.append("I asked you something! Say yes or no!") }
    if let x = d.doing { l.append("I'm busy! \(x)!") }
    if d.status == .asleep { l.append("I was asleep! Nobody opened me since \(ago(d.last))!") }
    if d.newHire { l.append("It's my first day!") }
    if let n = f?.unsaved, n > 0 { l.append("I'm holding \(n) file\(n == 1 ? "" : "s") you never committed!") }
    if let c = f?.commits.first { l.append("My last commit was \"\(c.message)\"!") }
    if let x = f?.file { l.append("Careful! I'm carrying \((x as NSString).lastPathComponent)!") }
    return l.isEmpty ? "Arre! What did I do?" : l[p.hits % l.count]
  }
  func hit(_ p: Person, _ way: V3, _ force: Float, _ lift: Float) {
    if p.mode == .back || p.mode == .arriving || !p.isProject || p.away { return }
    if now - p.hurt > 0.5 { say(p, ouch(p)) }
    let napped = p.doing == .asleep || p.data.status == .asleep && now > p.wake; p.hits += 1; p.beaten = true; p.hurt = now; p.wake = now + 25; p.sore = min(1.6, p.sore + 0.3 + lift * 0.04); sound(.thud(force)); burst(p.b.at + V3(0, 0.9, 0), [0xffc53d, 0xfff0d0], 5 + Int(lift) * 2, 1.4)
    if let c = p.carry { life.drop(c, p); p.carry = nil }; p.doing = nil
    if lift == 0 { if p.mode == .foot { p.vel += way * force * 0.5 } else { p.shove += way * force; if napped { life.caught(p) } }; return }
    if p.mode != .flying { p.from = p.b.at; p.script = []; p.route = []; p.fall = 0; life.free(p) }
    p.mode = .flying; p.until = now + 3.4; p.b.vel = way * force + V3(0, lift, 0); p.spin = V3(way.z * force, rnd(-6, 6), -way.x * force)
  }

  /// One moment of somebody's life. Whoever is out of sight is moved less often, in bigger steps.
  private func live(_ p: Person, _ dt0: Float) {
    p.owed += dt0; if !p.seen && p.owed < 0.09 && p.mode != .flying { return }; let dt = p.owed; p.owed = 0; step = dt
    let d = p.data, t = Float(now.truncatingRemainder(dividingBy: 3600)), looked = p.isProject && spot == .laptop(d.id), awake = isAwake(p), hurt = now - p.hurt < 1.4, works = d.status == .working && !d.needsYou && !hurt && p.mode == .sitting && p.desk != nil && p.up == 0

    switch p.mode {
    case .flying:
      if fly(&p.b, dt, 0.5) { p.spin *= exp(-2.5 * dt) }; p.turn = spun(p.turn, p.spin, dt); let v = simd_length(p.b.vel)
      if v > 3 { for q in people.values where q !== p && (q.mode == .sitting || q.mode == .foot) && simd_length(q.b.at - p.b.at) < 0.95 { hit(q, simd_normalize(V3(p.b.vel.x, 0, p.b.vel.z) + 1e-4), v * 0.7, 2.6) } }
      if now > p.until || (v < 0.5 && now > p.until - 2) {
        let far = simd_length(V3(p.b.at.x - p.from.x, 0, p.b.at.z - p.from.z)), away = String(format: "%.1f", far); note(far > 9 ? "\(d.name) went \(away) m. Six!" : far > 5 ? "\(d.name) went \(away) m. Four!" : "\(d.name) went \(away) m")
        if p.up > 0.5 { // was on foot: gets up from the floor and walks back
          p.mode = .foot; p.heading = p.yawNow; p.b.at.y = 0.5; p.vel = V3(); p.fall = 1; p.hurt = now - 1; life.start(p, "getting up", [.say(Say("OK, OK! What should I fix?", "Theek hai! Kya theek karna hai?"))] + life.home(p))
        } else { (p.mode, p.began, p.tilt) = (.back, now, p.turn); p.from = p.b.at } }
    case .back: // hops home over the desks, chair and all
      let u = Float(min(1, (now - p.began) / 0.85)), h = p.home + V3(0, 0.5, 0); p.b.at = mix(p.from, h, u) + V3(0, sin(u * .pi) * 1.4, 0); p.turn = simd_slerp(p.tilt, Q(angle: p.face, axis: V3(0, 1, 0)), u)
      if u >= 1 { p.mode = .sitting; p.off = V3(); p.shove = V3(0, 0, -2); p.slide = 0; sound(.thud(3)); say(p, "OK, OK! What should I fix?", 6) }
    case .arriving:
      let q = p.path[0], gap = V3(q.x - p.b.at.x, 0, q.z - p.b.at.z), left = simd_length(gap), step = min(left, 4.2 * dt); if left > 0.001 { p.b.at += gap * step / left }
      let want = p.path.count > 1 ? atan2(gap.x, gap.z) : p.face, a = p.turn.act(V3(0, 0, 1)); p.turn = Q(angle: atan2(a.x, a.z) + bend(atan2(a.x, a.z), want) * (1 - exp(-9 * dt)), axis: V3(0, 1, 0))
      if left <= step { p.path.removeFirst() }; if p.path.isEmpty { p.mode = .sitting; p.off = V3(); if d.status != .working { say(p, "Namaste boss. What should I do first?", 12) }; seated(p) }
    case .sitting: // the chair rocks on a spring; when you come to look, they roll aside
      p.shove = (p.shove - p.off * 75 * dt) * exp(-5.5 * dt); p.off += p.shove * dt; p.aside = ease(p.aside, looked ? 1 : 0, 5, dt); let side: Float = p.home.x > 0 ? 1 : -1, out = p.aside * 0.8 * side, back = Q(angle: p.face, axis: V3(0, 1, 0)).act(V3(0, 0, -0.42 * p.slide))
      p.b.at = p.home + p.off + back + V3(out, 0.5, -0.1 * p.aside); var a = p.face - 0.75 * side * p.aside
      if let f = p.facing { a += clamp(bend(p.face, atan2(f.x - p.b.at.x, f.z - p.b.at.z)), -0.6, 0.6) }; p.sway = ease(p.sway, bend(p.face, a), 6, dt)
      p.turn = Q(angle: p.face + p.sway, axis: V3(0, 1, 0)) * Q(angle: p.off.z * 1.8, axis: V3(1, 0, 0)) * Q(angle: -p.off.x * 1.8, axis: V3(0, 0, 1))
      if !looked { life.act(p, dt) }
    case .foot: life.act(p, dt); if p.mode == .foot { p.turn = Q(angle: p.heading, axis: V3(0, 1, 0)); p.b.at.x = clamp(p.b.at.x, -Place.side + 0.2, Place.side + 1.7); p.b.at.y = 0.5 }
    }

    // The body goes from wherever it is to the pose of the moment.
    var s: Stance; let loose = p.mode == .flying || p.mode == .back || p.mode == .arriving
    if loose { s = Stance(); s.lean = 0; s.fast = 30; for i in 0..<2 { let e: Float = i == 0 ? -1 : 1; s.wrist[i] = V3(e * (0.42 + 0.1 * sin(t * 19 + Float(i))), p.waist.y + 0.67 + 0.22 * sin(t * 21 + Float(i) * 2.6), 0.12 + 0.2 * cos(t * 17 + Float(i))); s.point[i] = V3(e, 1.2, 0); s.palm[i] = V3(0, 0, 1) } }
    else {
      let calmly: Doing = p.up > 0.5 ? .rest : p.isTeam ? (p.speaking || now < p.talkUntil ? .explain : p.thinking ? .chin : p.seat % 3 == 0 ? .rest : .chin) : p === helper ? (p.speaking ? .explain : p.thinking ? .type : .rest) : looked ? .rest : p.chai > now ? .sip : p.nature.seated
      let doing: Doing = !awake ? .asleep : now < p.cheer ? .cheer : works ? .type : hurt ? .startled : d.needsYou && p.mode == .sitting ? .wave : d.trouble != nil && p.mode == .sitting && !looked ? .despair : p.speaking && !p.isProject ? .explain : p.doing ?? calmly
      if doing != .sip { p.sipping = ease(p.sipping, 0, 8, dt) }; s = stance(p, doing, t); if p.fall > 0 { s.both(V3(0.2, p.waist.y + 0.62, 0.25), V3(0, 1, 0.2), V3(0, 0, 1)); s.neck.x = -0.4; s.fast = 14 }
      s.lean += sin(p.up * .pi) * 0.5 // getting up is done with the back
      // Whoever you are close to, or talking to, looks at you; the others look at what they talk to.
      let eyes = p.top - V3(0, 0.16, 0), to = p.facing ?? cam.at, near = simd_length(cam.at - eyes) < 4.5 && simd_length(p.vel) < 0.3
      if awake && doing != .type && doing != .asleep && doing != .despair && doing != .read && doing != .lookUp && doing != .fix && !p.thinking && (p.facing != nil || (near && !p.isTeam)) || looked && awake {
        let g = p.turn.inverse.act(to - eyes); s.neck = V3(clamp(-atan2(g.y, sqrt(g.x * g.x + g.z * g.z)) - s.lean, -0.6, 0.5), clamp(atan2(g.x, g.z), -1.2, 1.2), 0); p.gaze = V2(clamp(s.neck.y - p.held.neck.y, -0.36, 0.36), clamp(s.neck.x - p.held.neck.x, -0.2, 0.2)) }
      else if now > p.glance { p.glance = now + Double.random(in: 0.5...2.8); p.gaze = doing == .type || doing == .read || doing == .fix ? V2(rnd(-0.16, 0.16), rnd(0.04, 0.2)) : Bool.random() ? V2() : V2(rnd(-0.34, 0.34), rnd(-0.1, 0.12)) } // eyes go first, the head follows
      if music && awake && !works && !calm && p.up < 0.5 { s.neck.x += sin(t * 3.9 + p.beat * 0.3) * 0.045; s.neck.z += sin(t * 1.95 + p.beat * 0.3) * 0.05 } // heads go with the radio
    }
    p.eyes = ease(p.eyes, p.gaze, 26, dt); p.held.lean = ease(p.held.lean, s.lean, 5, dt); p.held.neck = ease(p.held.neck, s.neck, 5, dt)
    for i in 0..<2 { p.held.wrist[i] = ease(p.held.wrist[i], s.wrist[i], s.fast, dt); p.held.point[i] = ease(p.held.point[i], s.point[i], s.fast, dt); p.held.palm[i] = ease(p.held.palm[i], s.palm[i], s.fast, dt) }

    if awake && p.sore > 0.5 && Float.random(in: 0...1) < dt * 7 { let a = t * 6; bits.append(Bit(at: p.top + V3(cos(a) * 0.17, 0.06, sin(a) * 0.17), vel: V3(-sin(a), 0.3, cos(a)), size: 0.016, life: 0.5, colour: 0xffc53d, weight: 0)) }
    p.sore = max(0, p.sore - dt * 0.06); p.holi = max(0, p.holi - dt * 0.008)
    // The light, the fan and the laptop belong to the project, wherever its person is.
    let on = d.status != .asleep; p.lid = ease(p.lid, on || looked ? Self.screenTilt : -1.56, 5, dt); p.fan = ease(p.fan, on && !p.fanBroken ? 1 : 0, p.fanBroken ? 0.35 : 0.7, dt); p.blades += p.fan * 13 * dt * power; if p.blades > 2 * .pi { p.blades -= 2 * .pi }
    p.lamp = ease(p.lamp, on && !p.lightOff ? 1 : 0, 6, dt); if works && Float.random(in: 0...1) < dt * 9 { sound(.key(1 / (1 + simd_length(p.b.at - cam.at) * 0.8))) }
  }

  /// Tea for the whole office. Even the sleepers look up for it.
  func chai() {
    kettleOn = true; served = true; kettle = now + 14; sound(.ting); let thanks = ["Thank you boss!", "Cutting, not full!", "Extra ginger today?", "Best boss.", "I was awake, I promise.", "Any biscuits?"]
    for (k, p) in people.values.shuffled().enumerated() where p.mode == .sitting || p.mode == .foot { p.chai = now + 200; if p.data.status == .asleep { p.wake = now + 25 }; if k < 6 { say(p, thanks[k], 4 + Double(k) * 0.6) } }
    for p in team { p.chai = now + 200 }
  }

  // ---- Small flying bits: stars, wood chips, colour ----

  struct Bit { var at, vel: V3, size, life: Float, colour: UInt32, weight: Float = 9, grow: Float = 0, round = false }
  var bits: [Bit] = []
  func burst(_ at: V3, _ colours: [UInt32], _ n: Int, _ force: Float) { for k in 0..<n { bits.append(Bit(at: at, vel: V3(rnd(-1, 1), rnd(0.2, 1.4), rnd(-1, 1)) * force, size: rnd(0.009, 0.018), life: rnd(0.9, 2), colour: colours[k % colours.count])) } }
  private func moveBits(_ dt: Float) {
    for i in bits.indices { bits[i].life -= dt; bits[i].size += bits[i].grow * dt; bits[i].vel.y -= bits[i].weight * dt; bits[i].at += bits[i].vel * dt; if bits[i].at.y < bits[i].size { bits[i].at.y = bits[i].size; bits[i].vel *= V3(0.6, -0.35, 0.6) } }
    bits.removeAll { $0.life <= 0 }; if bits.count > most { bits.removeFirst(bits.count - most) }
  }

  // ---- What you hold ----

  enum Tool: Int, CaseIterable { case hands, bat, chappal, pichkari, keyboard, duck
    var name: String { ["Hands", "Cricket bat", "Chappal", "Pichkari", "Keyboard", "Rubber ducks"][rawValue] }
    var time: Float { [0, 0.62, 0.42, 0, 0.42, 0.34][rawValue] }
    var contact: Float { [0, 0.46, 0.42, 0, 0.42, 0.36][rawValue] } }
  private(set) var tool = Tool.hands, held: Thing?; var using = false
  private var swing = -9.0, landed = true, ready = 0.0, spray = 0, splashAt = 0.0
  func choose(_ t: Tool) { drop(2); tool = t; using = false; landed = true; swing = -9; if t != .hands { sound(.click) } }
  func hold(_ k: Int) { if things.indices.contains(k) { held = things[k]; held!.still = false; held!.thrown = 0; for p in everyone where p.holds === held { p.holds = nil }; sound(.click) } }
  func adopt(_ t: Thing) { things.append(t) }
  func drop(_ force: Float) { if let t = held { held = nil; toss(t, force) } }
  func toss(_ t: Thing, _ force: Float) {
    let a = cam.aim.act(V3(0, 0, -1)); t.b.at = cam.at + a * 0.35 - V3(0, 0.12, 0); t.b.vel = a * force + V3(0, force > 5 ? 1.7 : 0, 0); t.spin = rnd3(9); t.still = false; t.thrown = force > 5 && !t.b.heavy ? now : 0; for p in everyone where p.holds === t { p.holds = nil }; sound(.whoosh)
  }
  private func handle(_ dt: Float) {
    if using && spot == .walk && held == nil && tool != .hands && !flying {
      if tool == .pichkari { squirt(dt) } else if now >= ready { ready = now + Double(tool.time) * 1.1; swing = now; landed = false; sound(.whoosh) }
    }
    if !landed && Float(now - swing) / tool.time >= tool.contact {
      landed = true
      switch tool { case .bat: strike(9.4, 5.0); case .keyboard: strike(3.4, 0)
      case .chappal, .duck: let t = Thing(tool == .duck ? .duck : .chappal, cam.at); things.append(t); toss(t, 15); let mine = things.filter { $0.kind == t.kind }; if mine.count > 30 { things.removeAll { $0 === mine[0] } }
      default: break }
    }
  }
  private func strike(_ force: Float, _ lift: Float) { // what you point at wins, not what is closest
    let a = cam.aim.act(V3(0, 0, -1)), way = simd_normalize(V3(a.x, 0, a.z)); var aimed: Float = 0.72, who: Person?, what: Thing?
    for p in people.values where p.mode != .back { let q = p.b.at + V3(0, 0.5, 0) - cam.at, d = simd_length(q), s = simd_dot(q, a) / d; if d < 2.4 && s > aimed { (aimed, who, what) = (s, p, nil) } }
    for t in things where t !== held { let q = t.b.at - cam.at, d = simd_length(q), s = simd_dot(q, a) / d; if d < 2.4 && s > max(aimed, 0.86) { (aimed, who, what) = (s, nil, t) } }
    if tool == .keyboard && (who != nil || what != nil) { burst(cam.at + a * 0.9, [0xfff6e2, 0xd6cdb8, 0xc4472d], 12, 2.2); sound(.crack) } else if who != nil { burst(cam.at + a * 0.9, [0xd9b27a, 0xb98d5a], 6, 1.8); sound(.crack) }
    if let p = who { hit(p, way, force, lift) } else if let t = what { t.still = false; t.b.vel = way * force * (t.b.heavy ? 0.7 : 1.15) + V3(0, lift * 0.75 + 1.4, 0); t.spin = rnd3(9); sound(t.kind == .ball ? .crack : .thud(5)) }
  }
  static let powders: [UInt32] = [0xe8318a, 0x23a455, 0xf5b301, 0x2a6fdb, 0xe8501e, 0x8a3fd1]
  private func squirt(_ dt: Float) {
    let a = cam.aim.act(V3(0, 0, -1)), from = (M4.move(cam.at) * M4(cam.aim)).point(V3(0.16, -0.15, -0.62)), colour = Self.powders[Int(now * 0.7) % 6]; if now > splashAt { splashAt = now + 0.09; sound(.splash(1)) }
    for _ in 0..<2 { bits.append(Bit(at: from, vel: a * 8.5 + rnd3(0.7) + V3(0, 0.6, 0), size: rnd(0.006, 0.014), life: rnd(0.5, 0.95), colour: colour, weight: 5, grow: 0.045, round: true)) }
    for p in people.values { let q = p.b.at + V3(0, 0.5, 0) - cam.at, d = simd_length(q); if d > 5 || simd_dot(q, a) / d < 0.95 { continue }
      if p.holi < 0.05 { say(p, ["Happy Holi!", "Arre, my shirt!", "Not on the laptop!"][p.seat % 3]) }; p.colour = colour; p.holi = min(1, p.holi + dt * 0.9); p.wake = now + 25; if p.mode == .sitting { p.shove += V3(a.x, 0, a.z) * 6 * dt } }
  }

  private func furnish() {
    func put(_ k: Props.Kind, _ x: Float, _ y: Float, _ z: Float, _ a: Float = 0) { things.append(Thing(k, V3(x, y, z), a)) }
    put(.chair, 0, 0.42, 8.35, .pi); put(.stool, -1.1, 0.36, 4.7, 0.2); put(.stool, -2.2, 0.36, 4.85, 0.5); put(.stool, 4.55, 0.36, 6.5, .pi / 2); put(.stool, 4.55, 0.36, 7.15, .pi / 2 + 0.1); put(.stool, 5.75, 0.36, 9.1, 3.0)
    for (x, z) in [(-3.55, 3.75), (3.6, 3.75), (8.85, 3.05), (-8.85, 2.85), (4.45, 5.6)] as [(Float, Float)] { put(.plant, x, 0.15, z, x) }
    for (x, z) in [(0.9, 2.85), (-2.5, -0.62), (5.1, -3.62), (-5.1, -6.62), (7.7, -9.62), (1.35, 8.85), (-8.9, 9.2)] as [(Float, Float)] { put(.bin, x, 0.17, z) }
    for (x, y, z, a) in [(7.45, 0.17, 9.2, 0.1), (8.05, 0.17, 3.55, -0.3), (7.7, 0.17, 3.6, 0.2), (7.85, 0.49, 3.58, 0.5)] as [(Float, Float, Float, Float)] { put(.carton, x, y, z, a) }
    put(.ball, 0.5, 0.033, 2.4); put(.ball, -0.35, 0.033, -4.2); put(.tumbler, 4.42, 0.8, 9.35); put(.tumbler, 4.95, 0.825, 9.2); put(.tumbler, 5.08, 0.825, 9.12); put(.tumbler, -0.72, 0.822, 6.55)
  }

  // ---- One step, one picture ----

  func step(_ dt: Float) { now += Double(dt); if now > kettle && kettleOn { kettleOn = false; if served { served = false; sound(.announce("Tea is ready.")) } }; moveCamera(dt); handle(dt); for t in things { move(t, dt) }; life.think(); let rain: Float = now < rainUntil ? 1 : 0; weather.rain = ease(weather.rain, rain, 0.25, dt); weather.wind = ease(weather.wind, rain > 0 ? 1 : 0.25 + 0.15 * Float(sin(now * 0.13)), 0.3, dt); life.director.air = ease(life.director.air, life.director.airOn ? 1 : 0, 1.4, dt); for p in everyone { live(p, dt); if let t = p.holds { if p.mode == .foot || p.mode == .sitting { t.turn = Q(angle: p.yawNow, axis: V3(0, 1, 0)); t.b.at = p.floor + t.turn.act(V3(0, 0, 0.33)) + V3(0, p.waist.y + 0.12 + t.b.r, 0); t.b.vel = V3(); t.still = true } else { p.holds = nil; t.still = false } } }; moveBits(dt); messes.removeAll { now > $0.until }; if spin3 > 1000 { spin3 = 0 }; spin3 += dt * power }
  private var spin3: Float = 0; private(set) var sight = Sight(view: .one)
  var fine: Float = 6, most = 300 // how far bodies are drawn finely, how many small bits may fly: set by Speed
  var moving: Bool { things.contains { !$0.still && $0 !== held } } // something is still rolling
  var inSight = 0, onFoot = 0
  var hover: Target?, clock = (Float(10), Float(10), Float(0)), kettleOn = false, kettle = 0.0, served = false

  private var street: Street!, streetOf: Stage?; var streetOff = false // for the checks
  private let picture: Scene // filled in again and again, so its memory stays
  func scene() -> Scene {
    let s = picture; s.empty(); inSight = 0; onFoot = 0; (s.eye, s.aim, s.fov, s.shift, s.seconds) = (cam.at, cam.aim, cam.fov, cam.shift, Float(now.truncatingRemainder(dividingBy: 3600)))
    let white = SIMD4<UInt32>(repeating: 0xffff_ffff)
    func add(_ part: Int, _ m: M4, _ t: SIMD4<UInt32>? = nil, lamp: V4 = V4()) { let i = Instance(m, tint: t ?? white, lamp: lamp); s.things[part].append(i); s.rough[part].append(i) }
    let flicker = Float(sin(now * 31) + sin(now * 47.3) + sin(now * 3.1) * 1.4), d = life.director!, power = min(power, d.power)
    sight = Sight(view: view(cam)); var on = [Int: Float](), turning = [Int: Float](); for p in people.values { turning[p.seat] = p.blades }; for p in everyone { p.seen = p.away ? false : sight.ball(p.b.at + V3(0, 0.3, 0), 1.2); if p.isProject { on[p.seat] = p.lamp }; draw(p, s, rim: hover == (p.isProject ? .project(p.data.id) : p.isTeam ? .meeting : .helper)) }
    for (k, t) in place.tubes.enumerated() { // the ceiling
      let own = k < place.rows * 6 ? on[k] ?? 0 : 1, l = own * power * (k == flickering && flicker > (k == 7 ? 1.5 : 0.2) ? 0.2 : 1), mid = (t.0 + t.1) / 2; add(kit.tube, .move(mid + V3(0, 0.025, 0)), SIMD4(white.x, white.x, white.x, 0x00ff_ffff | UInt32(clamp(l, 0, 1) * 255) << 24)) }
    for (k, f) in place.fans.enumerated() { let a = k < place.rows * 6 ? turning[k] ?? Float(k) : spin3 * 11 + Float(k); add(kit.fan, .move(f)); add(kit.blades, .move(f) * .turn(y: a)) }
    for k in 0..<place.rows * 6 where on[k] == nil { add(kit.lid, Self.lid(Self.desk(k), -1.56), SIMD4(white.x, white.x, white.x, 0)) } // empty desks: laptop shut
    for (k, t) in things.enumerated() where t !== held { let m = M4.move(t.b.at) * M4(t.turn) * (t.kind == .chair ? .move(0, -0.42, 0) : .one); add(props.part[t.kind.rawValue], m); if hover == .thing(k) { s.rims.append((props.part[t.kind.rawValue], Instance(m))) }
      if t.b.r > 0.1 && t.b.at.y - t.b.r < 0.5 { s.shades.append(Glow(V3(t.b.at.x, 0.004, t.b.at.z), t.b.r * 1.9, V3(), 0.42 * (1 - (t.b.at.y - t.b.r) * 2))) } }
    for m in messes { let grow = Float(min(1, (now - m.since) * 2.2)), white = white.x; if m.paper { add(props.blank, .move(m.at) * .turn(y: m.turn)) } else { s.things[props.puddle].append(Instance(.move(m.at) * .turn(y: m.turn) * .scale(V3(m.size * grow, 1, m.size * grow * 0.8)), tint: SIMD4(hue(m.colour), white, white, white))) } }
    for b in bits { add(b.round ? props.drop : props.crumb, .move(b.at) * .turn(x: b.life * 7, y: b.life * 9) * .scale(V3(repeating: b.size * min(1, b.life * 4))), SIMD4(hue(b.colour), white.x, white.x, white.x)) }
    let (h, m, c) = clock; for f in place.clocks { add(props.hour, f * .turn(z: -(h + m / 60) / 6 * .pi)); add(props.minute, f * .turn(z: -(m + c / 60) / 30 * .pi)); add(props.second, f * .turn(z: -c / 30 * .pi)) }
    add(props.bell, .move(bellAt)); if hover == .helper { s.rims.append((props.bell, Instance(.move(bellAt)))) }
    if kettleOn { for k in 0..<3 { let u = Float((now * 0.5 + Double(k) / 3).truncatingRemainder(dividingBy: 1)); s.glows.append(Glow(V3(4.74, 1.0 + u * 0.45, 9.18 + sin(u * 5) * 0.03), 0.05 + u * 0.12, V3(0.5, 0.5, 0.5), (1 - u) * 0.35)) } }
    // The ribbons at the air conditioner show whether it blows; and visitors with wings or a tail.
    let t = Float(now.truncatingRemainder(dividingBy: 600)); for k in 0..<2 { add(props.ribbon, .move(-8.93, 2.6, 1.42 + Float(k) * 0.45) * .turn(y: .pi / 2) * .turn(x: -d.air * (0.9 + sin(t * 9 + Float(k)) * 0.16))) }
    if let b = d.bird { let (at, yaw, flap) = b.at(now); if b.gone { d.bird = nil } else { let m = M4.move(at + V3(0, 0.082, 0)) * .turn(x: flap > 0 ? 0.1 : sin(t * 3.4) * 0.06, y: yaw), a = flap > 0 ? sin(t * 38) * 0.95 : -1.35; add(props.pigeon, m); for e: Float in [-1, 1] { add(props.wing, m * .move(0.035 * e, 0.03, 0) * .turn(z: a * e) * .scale(V3(e, 1, 1) * (flap > 0 ? 1 : 0.62))) } } }
    add(props.led, .move(7.53, 1.84, Place.back - 0.15), SIMD4(white.x, hue(d.power < 1 ? 0xff3020 : 0x40e070), white.x, hue(0xffffff, d.power < 1 && sin(now * 14) < 0 ? 0.1 : 1))) // the office's own supply, not your battery
    if let m = d.mouse { let (at, yaw) = m.at(now); add(props.mouse, .move(at) * .turn(y: yaw)) }
    if streetOf !== r.stage { streetOf = r.stage; street = Street(place) }; let seen = (inSight, onFoot); if !streetOff { street.draw(self, s, much: fine < 4 ? 0 : 1) }; (inSight, onFoot) = seen
    for (k, p) in team.enumerated() where p.speaking || p.hasFloor { let m = Place.microphones[k], (_, a) = Place.meetingSeats[k], turn = Q(angle: a, axis: V3(0, 1, 0)), f = turn.act(V3(0, 0, 1)), side = turn.act(V3(1, 0, 0)); add(props.ringLight, .move(m + side * 0.2 - f * 0.088 + V3(0, 0.228, 0)) * .turn(y: a) * .turn(x: 0.68), SIMD4(white.x, white.x, white.x, 0xffff_ffff)) }
    s.rain = weather.rain; s.wind = weather.wind
    holding(s); return s
  }

  /// The tool in your hand, in front of your eyes.
  private func holding(_ s: Scene) {
    if spot != .walk || arrived < 0.6 { return }
    let eye = M4.move(cam.at) * M4(cam.aim) * .move(0, sin(pace * 2 * .pi) * 0.006 - (1 - smooth(0.6, 1, arrived)) * 0.3, 0)
    if let t = held { t.b.at = eye.point(V3(0, -0.28 - t.b.r, -0.72 - t.b.r)); t.turn = cam.aim; s.things[props.part[t.kind.rawValue]].append(Instance(.move(t.b.at) * M4(t.turn) * (t.kind == .chair ? .move(0, -0.42, 0) : .one))); return }
    typealias Key = (Float, V3, V3); let u = clamp(Float(now - swing) / max(tool.time, 0.01), 0, 1), part: Int, keys: [Key]
    switch tool {
    case .hands: return
    case .bat: part = props.bat; keys = [(0, V3(0.42, -0.5, -0.74), V3(-0.5, 0.4, 0.3)), (0.28, V3(0.55, -0.2, -0.5), V3(0.5, -0.4, -0.7)), (0.48, V3(0.1, -0.36, -0.72), V3(-1.5, 0.25, 0.3)), (0.66, V3(-0.4, -0.2, -0.6), V3(-1.1, 0.9, 1.25)), (1, V3(0.42, -0.5, -0.74), V3(-0.5, 0.4, 0.3))]
    case .keyboard: part = props.board; keys = [(0, V3(0.27, -0.19, -0.55), V3(0.7, 0.35, 0.3)), (0.25, V3(0.4, 0.02, -0.4), V3(0.9, 0.9, 0.5)), (0.5, V3(-0.2, -0.14, -0.62), V3(1.1, -0.6, -0.4)), (1, V3(0.27, -0.19, -0.55), V3(0.7, 0.35, 0.3))]
    case .chappal, .duck: part = tool == .duck ? props.duck : props.slipper; let r = tool == .duck ? V3(0, -0.75, 0) : V3(0.5, 0.35, 0.2); keys = [(0, V3(0.29, -0.25, -0.68), r), (0.3, V3(0.36, -0.04, -0.42), r + V3(0.9, 0, 0)), (0.4, V3(0.1, -0.08, -1.0), r), (0.41, V3(0.29, -0.7, -0.6), r), (1, V3(0.29, -0.25, -0.68), r)]
    case .pichkari: part = props.pump; let shake = using ? sin(Float(now.truncatingRemainder(dividingBy: 9)) * 70) * 0.003 : 0; keys = [(0, V3(0.2 + shake, -0.19, -0.42), V3(0.06, 0.09, 0)), (1, V3(0.2 + shake, -0.19, -0.42), V3(0.06, 0.09, 0))]
    }
    var i = 1; while i < keys.count - 1 && keys[i].0 < u { i += 1 }; let a = keys[i - 1], b = keys[i], k = u >= 1 ? 1 : smooth(a.0, b.0, u), at = mix(a.1, b.1, k), t = mix(a.2, b.2, k)
    s.things[part].append(Instance(eye * .move(at) * .turn(x: t.x, y: t.y, z: t.z)))
  }
}

func blend(_ a: UInt32, _ b: UInt32, _ t: Float) -> UInt32 { var o: UInt32 = 0; for s: UInt32 in [0, 8, 16] { o |= UInt32(mix(Float(a >> s & 255), Float(b >> s & 255), t)) << s }; return o }

/// How long ago, in words.
func ago(_ t: Date, _ now: Date = Date()) -> String {
  let min = now.timeIntervalSince(t) / 60, day = min / 1440
  if min < 60 { return "\(Int(max(1, min.rounded()))) min ago" }
  if day < 1 { return "\(Int((min / 60).rounded())) h ago" }
  if day < 60 { let n = Int(day.rounded()); return "\(n) day\(n == 1 ? "" : "s") ago" }
  let f = DateFormatter(); f.dateFormat = "MMM yyyy"; return f.string(from: t)
}
