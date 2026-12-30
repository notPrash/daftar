import AppKit
import simd

struct Solid { var low, high: V3, glass = false } // what you bump into; you can look through glass

/// The building and everything in it that never moves. Metres. You sit at the back (z 8), rows of desks go away from you (towards minus z).
struct Place {
  static let side: Float = 9.2, back: Float = 9.5, front: Float = 3.2, high: Float = 3.3
  static let columns: [Float] = [-1.95, 1.95, -4.55, 4.55, -7.15, 7.15]
  static func seat(_ i: Int) -> V3 { V3(columns[i % 6], 0, -0.78 - 3 * Float(i / 6)) }
  static let meetingTable = V3(-6.7, 0, 6.6), assistantSeat = V3(2.5, 0, 4.25), door = V3(9.2, 0, 6.3), bossDesk = V3(0, 0, 6.3), radio = V3(3.78, 1.3, 8.3)
  /// Three on each side of the meeting table, then the one at its head, by the whiteboard.
  static let meetingSeats: [(V3, Float)] = {
    var s: [(V3, Float)] = []; let quarter = Float.pi / 2 - 0.12; for z: Float in [5.65, 6.62, 7.59] { s.append((V3(-7.68, 0, z), quarter)); s.append((V3(-5.72, 0, z), -quarter)) }; s.append((V3(-6.7, 0, 8.56), .pi)); return s
  }()

  let rows: Int
  var room = Room(), walls: [Solid] = []
  var far: Float { -3 * Float(rows) - 0.75 }
  /// Whether a wall stands between two points.
  func hidden(_ a: V3, _ b: V3) -> Bool {
    let d = b - a; return walls.contains { w in if w.glass || w.high.y < 2.2 { return false }; var t0: Float = 0, t1: Float = 1
      for k in 0..<3 { if abs(d[k]) < 1e-5 { if a[k] < w.low[k] || a[k] > w.high[k] { return false } } else { let u = (w.low[k] - a[k]) / d[k], v = (w.high[k] - a[k]) / d[k]; t0 = max(t0, min(u, v)); t1 = min(t1, max(u, v)); if t0 > t1 { return false } } }; return true }
  }
  private let s: Surfaces, p: Pictures
  var fans: [V3] = [], tubes: [(V3, V3)] = [] // one of each per desk, then those of the other rooms
  var board: Pictures.Spot, calendar: Pictures.Spot, whiteboard: Pictures.Spot, notices: Pictures.Spot, radioFace: Pictures.Spot, screen: Pictures.Spot, papers: Pictures.Spot // screen and papers belong to the meeting room

  init(rows: Int, _ p: Pictures, _ s: Surfaces) {
    (self.rows, self.p, self.s) = (rows, p, s)
    board = p.spot(1024, 160) { _, _ in }; calendar = p.spot(256, 320) { _, _ in }; whiteboard = p.spot(640, 320) { c, r in c.fill(r, paint(0xf6f8f7)) }; notices = p.spot(512, 340) { c, r in c.fill(r, paint(0xb98a52)) }; radioFace = p.spot(256, 96) { c, r in c.fill(r, paint(0x2b1a10)) }; screen = p.spot(1024, 640) { screenIdle($0, $1) }; papers = p.spot(512, 340) { c, r in c.fill(r, paint(0xa9824f)) }
    room.low = V3(-Self.side, 0, far); room.high = V3(Self.side, Self.high, Self.back)
    shell(); hall(); room.cut(); cabin(); room.cut(); details(); room.cut(); meetingRoom(); room.cut(); lobby(); room.cut(); city()
  }

  // Colours of the house
  private var green: Ink { Ink(0x5f8574, gloss: 0.5, layer: s.lime) }
  private var cream: Ink { Ink(0xf0e6d0, layer: s.lime) }
  private var white: Ink { Ink(0xf3f0e6, layer: s.lime) }
  private let wine = Ink(0x6e3327, gloss: 0.4)
  private var teak: Ink { Ink(0x8d5730, gloss: 0.4, layer: s.teak, map: V4(1, 1, 0, 0)) }
  private let steel = Ink(0xc6cbd0, gloss: 0.8), iron = Ink(0x2f3a3a, gloss: 0.3), almirah = Ink(0x7f9088, gloss: 0.4), brass = Ink(0xc79a3f, gloss: 0.8), black: Ink = 0x1c1a1a, plastic = Ink(0xf0ede4, gloss: 0.4)

  private mutating func put(_ q: Shape, _ i: Ink, _ x: Float, _ y: Float, _ z: Float, rx: Float = 0, ry: Float = 0, rz: Float = 0) { room.solid.add(q, i, x, y, z, rx: rx, ry: ry, rz: rz) }
  private mutating func stop(_ w: Float, _ h: Float, _ d: Float, _ x: Float, _ y: Float, _ z: Float, glass: Bool = false) { walls.append(Solid(low: V3(x - w / 2, y - h / 2, z - d / 2), high: V3(x + w / 2, y + h / 2, z + d / 2), glass: glass)) }

  // ---- Walls, windows, ceiling ----

  /// A wall from `a` along `way`, seen from the side `inn` points to. Holes are (middle, width, bottom, top).
  private mutating func wall(_ a: V3, _ way: V3, _ length: Float, _ inn: V3, holes: [(Float, Float, Float, Float)] = [], thick: Float = 0.24) {
    let flip = simd_dot(simd_cross(way, V3(0, 1, 0)), inn) < 0, cell: Float = 0.3
    func face(_ mesh: inout Mesh, _ t0: Float, _ t1: Float, _ y0: Float, _ y1: Float, _ ink: Ink) {
      if t1 - t0 < 0.01 || y1 - y0 < 0.01 { return }
      let o = a + way * (flip ? t1 : t0) + V3(0, y0, 0); mesh.add(flat(o, way * (t1 - t0) * (flip ? -1 : 1), V3(0, y1 - y0, 0), cell: cell), ink)
    }
    func piece(_ t0: Float, _ t1: Float, _ y0: Float, _ y1: Float) { // green oil paint below, lime wash above, a wine line between
      if t1 - t0 < 0.01 || y1 - y0 < 0.01 { return }
      face(&room.solid, t0, t1, max(y0, 0), min(y1, 0.1), wine); face(&room.solid, t0, t1, max(y0, 0.1), min(y1, 1.24), green); face(&room.solid, t0, t1, max(y0, 1.24), min(y1, 1.28), wine); face(&room.solid, t0, t1, max(y0, 1.28), y1, cream)
      let o = a - inn * thick + way * (flip ? t0 : t1) + V3(0, y0, 0); room.solid.add(flat(o, way * (t1 - t0) * (flip ? 1 : -1), V3(0, y1 - y0, 0)), cream) // outside
    }
    var t: Float = 0
    for h in holes.sorted(by: { $0.0 < $1.0 }) {
      let (l, r) = (h.0 - h.1 / 2, h.0 + h.1 / 2); piece(t, l, 0, Self.high); piece(l, r, 0, h.2); piece(l, r, h.3, Self.high); t = r
      for (o, u, v) in [(a + way * l + V3(0, h.2, 0), -inn * thick, V3(0, h.3 - h.2, 0)), (a + way * r + V3(0, h.2, 0) - inn * thick, inn * thick, V3(0, h.3 - h.2, 0)), (a + way * l + V3(0, h.3, 0), -inn * thick, way * h.1), (a + way * l + V3(0, h.2, 0), way * h.1, -inn * thick)] {
        let q = simd_cross(u, v), mid = a + way * h.0 + V3(0, (h.2 + h.3) / 2, 0) - inn * thick / 2, good = simd_dot(q, mid - o) > 0
        room.solid.add(good ? flat(o, u, v, cell: 0.4) : flat(o, v, u, cell: 0.4), cream)
      }
    }
    piece(t, length, 0, Self.high)
  }
  /// An iron grille with the diamond every ironsmith makes, a stone sill, and shutters that stay open.
  private mutating func window(_ m: V3, _ way: V3, _ inn: V3, _ w: Float, _ y0: Float, _ y1: Float, plant: Bool) {
    let outside = m - inn * 0.62, along = simd_dot(simd_cross(way, V3(0, 1, 0)), inn) > 0 ? way : -way; room.wet.add(flat(outside - along * (w * 0.75) + V3(0, y0 - 0.7, 0), along * (w * 1.5), V3(0, y1 - y0 + 1.2, 0)), 0xffffff)
    let h = y1 - y0, c = m - inn * 0.17, paintI = Ink(0x3d5a66, gloss: 0.35), frame = Ink(0x7a4c2b, gloss: 0.3, layer: s.teak)
    func at(_ t: Float, _ y: Float) -> V3 { c + way * t + V3(0, y0 + y, 0) }
    for t in stride(from: -w / 2 + 0.14, to: w / 2 - 0.05, by: 0.14) { room.solid.add(bar([at(t, 0), at(t, h)], 0.0065, 4), paintI) }
    for y in [h * 0.12, h * 0.5, h * 0.88] { room.solid.add(bar([at(-w / 2, y), at(w / 2, y)], 0.009, 4), paintI) }
    for t in [-w / 4, w / 4] { room.solid.add(bar([at(t, h * 0.5 - 0.24), at(t + 0.2, h * 0.5), at(t, h * 0.5 + 0.24), at(t - 0.2, h * 0.5)], 0.011, 4, closed: true), paintI); room.solid.add(bar((0..<10).map { let a = Float($0) / 10 * 2 * .pi; return at(t + cos(a) * 0.075, h * 0.5 + sin(a) * 0.075) }, 0.009, 4, closed: true), paintI) }
    let turn = M4(V4(way, 0), V4(0, 1, 0, 0), V4(inn, 0), V4(0, 0, 0, 1)) // x along the wall, z into the room
    func add(_ q: Shape, _ i: Ink, _ t: Float, _ y: Float, _ out: Float, ry: Float = 0) { room.solid.add(q, i, .move(m + way * t + V3(0, y, 0) + inn * out) * turn * .turn(y: ry)) }
    add(soft(w + 0.16, 0.05, 0.34, 0.012), Ink(0xb9b2a4, gloss: 0.5), 0, y0 - 0.01, -0.07)
    for t in [-w / 2 + 0.025, w / 2 - 0.025] { add(box(0.05, h, 0.06), frame, t, y0 + h / 2, -0.09) }
    add(box(w, 0.05, 0.06), frame, 0, y1 - 0.025, -0.09)
    for e: Float in [-1, 1] { // shutters folded back outside
      add(box(0.03, h - 0.06, 0.42), frame, e * (w / 2 - 0.01), y0 + h / 2, -0.44, ry: e * 0.35) }
    if plant { // money plant in an old bottle
      add(lathe([V2(0, 0), V2(0.035, 0), V2(0.037, 0.13), V2(0.014, 0.18), V2(0.014, 0.22)], 10), Ink(0x3f6b46, gloss: 0.9), w * 0.3, y0 + 0.015, -0.04)
      var d = Dice("\(m)"); for k in 0..<9 { let a = Float(k) * 2.4, l = 0.06 + d.next() * 0.13; add(leaf(0.05), Ink(d.pick([0x4d8f3c, 0x6aa84a, 0x3d7a36]), gloss: 0.3), w * 0.3 + cos(a) * l, y0 + 0.2 + d.next() * 0.16 - l * 0.4, -0.04 + sin(a) * l * 0.5, ry: a) }
    }
  }
  private func leaf(_ r: Float) -> Shape { var q = ball(r, 8); for i in q.p.indices { q.p[i].y *= 0.16; q.p[i].x *= 1.25 }; return q }

  private mutating func shell() {
    let w = Self.side, long = Self.back - far, holes = (0..<rows).map { -0.1 - 3 * Float($0) }
    room.floor.add(flat(V3(-w, 0, Self.back), V3(2 * w, 0, 0), V3(0, 0, -long), cell: 6), 0xffffff)
    // Side walls: a window for every row, two in the meeting room, the entrance on the right.
    let left = holes.map { (z: Float) -> (Float, Float, Float, Float) in (Self.back - z, 1.75, 0.92, 2.5) } + [(Self.back - 5.0, 1.6, 0.92, 2.5), (Self.back - 7.7, 1.6, 0.92, 2.5)]
    wall(V3(-w, 0, Self.back), V3(0, 0, -1), long, V3(1, 0, 0), holes: left)
    for h in left { window(V3(-w, 0, Self.back - h.0), V3(0, 0, -1), V3(1, 0, 0), h.1, h.2, h.3, plant: Int(h.0) % 2 == 0) }
    room.cut(); let right = holes.map { (z: Float) -> (Float, Float, Float, Float) in (Self.back - z, 1.75, 0.92, 2.5) }
    wall(V3(w, 0, Self.back), V3(0, 0, -1), long, V3(-1, 0, 0), holes: right + [(Self.back - Self.door.z, 1.15, 0, 2.15)])
    for h in right { window(V3(w, 0, Self.back - h.0), V3(0, 0, -1), V3(-1, 0, 0), h.1, h.2, h.3, plant: Int(h.0) % 3 == 0) }
    room.cut(); wall(V3(-w, 0, far), V3(1, 0, 0), 2 * w, V3(0, 0, 1)); room.cut()
    wall(V3(-w, 0, Self.back), V3(1, 0, 0), 2 * w, V3(0, 0, -1), holes: [(w, 2.0, 1.0, 2.45)])
    window(V3(0, 0, Self.back), V3(1, 0, 0), V3(0, 0, -1), 2.0, 1.0, 2.45, plant: true)
    // The hall's air conditioner, with ribbons so everyone can see that it blows
    put(soft(0.21, 0.29, 0.98, 0.05), Ink(0xf2f0e8, gloss: 0.5), -w + 0.11, 2.78, 1.65); put(box(0.012, 0.045, 0.86), 0x3a3d40, -w + 0.2, 2.665, 1.65); put(box(0.006, 0.03, 0.12), Ink(0x9aa0a8, gloss: 0.6), -w + 0.216, 2.86, 1.95)
    room.cut() // Ceiling with concrete beams, and the pipes the wires run in.
    room.solid.add(flat(V3(-w, Self.high, far), V3(2 * w, 0, 0), V3(0, 0, long), cell: 0.45), white)
    for k in -2...rows { let z = 1.4 - 3 * Float(k); if z > far + 0.3 && z < Self.back { put(box(2 * w, 0.3, 0.26, cell: 0.45), white, 0, Self.high - 0.15, z); for x in Self.columns { put(box(0.022, 0.014, 1.75), plastic, x + 0.05, Self.high - 0.008, z - 1.0) } }; if z < 0 && z > far + 0.5 { for e: Float in [-1, 1] { let x = e * (w - 0.06); put(box(0.13, 1.14, 0.36, cell: 0.4), green, x, 0.67, z); put(box(0.134, 0.1, 0.364), wine, x, 0.05, z); put(box(0.134, 0.04, 0.364), wine, x, 1.26, z); put(box(0.13, Self.high - 1.58, 0.36, cell: 0.4), cream, x, 1.28 + (Self.high - 1.58) / 2, z); stop(0.14, 3.2, 0.36, x, 1.6, z) } } }
    for sx: Float in [-1, 1] { for z in holes where z > far + 2 { // switches on every pier
      let x = sx * (w - 0.137), q = z - 1.5
      put(soft(0.02, 0.17, 0.3, 0.006), plastic, x, 1.42, q); for k in 0..<5 { put(box(0.014, 0.045, 0.026), 0xffffff, x - sx * 0.012, 1.42, q - 0.1 + Float(k) * 0.036, rz: 0.12) }; put(rod(0.028, 0.03, 0.02), 0x2a2a2a, x - sx * 0.018, 1.42, q + 0.105, rz: .pi / 2); put(box(0.008, 0.014, 0.004), 0xe8e4d8, x - sx * 0.03, 1.432, q + 0.105)
      put(box(0.016, Self.high - 1.5, 0.024), plastic, x, 1.5 + (Self.high - 1.5) / 2, q)
    } }
  }

  // ---- The hall ----

  private mutating func desk(_ at: M4, sign: Pictures.Spot?, wide: Float = 1.6) {
    var m = Mesh(); let top = Ink(0xb98a5a, gloss: 0.5, layer: s.teak, map: V4(0.6, 1, 0, 0)), leg = Ink(0x8d5730, gloss: 0.3, layer: s.teak)
    m.add(soft(wide, 0.035, 0.76, 0.012, cell: 0.2), top, 0, 0.755, 0); m.add(box(wide + 0.004, 0.02, 0.764), Ink(0x4a2b18), 0, 0.748, 0)
    for e: Float in [-1, 1] { m.add(box(0.035, 0.735, 0.68, cell: 0.35), leg, e * (wide / 2 - 0.03), 0.3675, 0) }
    m.add(box(wide - 0.08, 0.5, 0.025, cell: 0.3), leg, 0, 0.48, 0.32)
    m.add(box(0.4, 0.5, 0.6, cell: 0.35), leg, wide / 2 - 0.25, 0.48, -0.02); for k in 0..<3 { m.add(box(0.36, 0.14, 0.012), Ink(0x9c6438, gloss: 0.3, layer: s.teak), wide / 2 - 0.25, 0.32 + Float(k) * 0.16, -0.326); m.add(bar([V3(-0.05, 0, 0), V3(-0.04, 0, -0.025), V3(0.04, 0, -0.025), V3(0.05, 0, 0)], 0.005, 5), steel, wide / 2 - 0.25, 0.32 + Float(k) * 0.16, -0.332) }
    if let sign { m.add(flat(V3(-0.74, 0.235, 0.336), V3(1.48, 0, 0), V3(0, 0.49, 0), cell: 0.3), sign.ink(1.48, 0.49, gloss: 0.35)) }
    m.add(soft(0.335, 0.014, 0.235, 0.006), Ink(0x9aa0a8, gloss: 0.7), 0, 0.779, -0.17); m.add(flat(V3(0.15, 0.7865, -0.262), V3(-0.3, 0, 0), V3(0, 0, 0.11)), Ink(0x22252b)) // laptop, keys
    for r in 0..<4 { for k in 0..<11 { m.add(flat(V3(0.146 - Float(k) * 0.0268, 0.7885, -0.258 + Float(r) * 0.0262), V3(-0.023, 0, 0), V3(0, 0, 0.022)), Ink(0x43474f, gloss: 0.3)) } }
    m.add(flat(V3(0.05, 0.7868, -0.283), V3(-0.1, 0, 0), V3(0, 0, 0.0001)), 0x8a9098)
    room.solid.add(m, at)
  }
  private mutating func clutter(_ at: M4, _ d: inout Dice) { // what piles up on a desk
    var m = Mesh()
    let x0 = d.pick([-0.55, -0.5]) as Float
    for k in 0..<Int(d.between(1, 5.9)) { m.add(soft(0.23, 0.022, 0.32, 0.004), Ink(d.pick([0xc9b48c, 0xb3483a, 0x3f6f9e, 0xd8c9a4, 0x5a8a5c])), x0, 0.784 + Float(k) * 0.023, 0.1, ry: d.between(-0.12, 0.12)) }
    if d.next() < 0.6 { m.add(lathe([V2(0, 0), V2(0.034, 0), V2(0.036, 0.09), V2(0.031, 0.09), V2(0.031, 0.01)], 12), Ink(d.pick([0x2f5d8a, 0x8a2f2f, 0x222222]), gloss: 0.4), 0.42, 0.773, 0.2); for k in 0..<4 { m.add(rod(0.004, 0.004, 0.15, 6), Ink(d.pick([0x1c4fa0, 0xc02020, 0xe0b020, 0x202020])), 0.42 + Float(k % 2) * 0.02 - 0.01, 0.86, 0.19 + Float(k / 2) * 0.02, rx: d.between(-0.2, 0.2), rz: d.between(-0.2, 0.2)) } }
    if d.next() < 0.45 { m.add(soft(0.16, 0.12, 0.012, 0.004), brass, 0.5, 0.835, 0.02, rx: -0.25, ry: 2.6); m.add(flat(V3(-0.066, -0.046, 0.007), V3(0.132, 0, 0), V3(0, 0.092, 0)), Ink(d.pick([0x7fb0c8, 0xd9a066, 0x9dbb7d])), .move(0.5, 0.835, 0.02) * .turn(x: -0.25, y: 2.6)) }
    if d.next() < 0.3 { m.add(lathe([V2(0, 0), V2(0.04, 0), V2(0.052, 0.075), V2(0, 0.07)], 12), Ink(0xb8603c), -0.3, 0.773, 0.24); for k in 0..<7 { let a = Float(k) * 0.9; m.add(leaf(0.034), Ink(0x4d8f3c, gloss: 0.2), -0.3 + cos(a) * 0.03, 0.87 + Float(k % 3) * 0.02, 0.24 + sin(a) * 0.03, ry: a, rz: 0.7) } }
    room.solid.add(m, at)
  }
  var clocks: [M4] = [], shops: [(V3, Float)] = [] // where the hands go; shutters across the street: top edge and width
  /// The painted names. Filled in by the office, one per desk.
  var signs: [Pictures.Spot] = []
  private mutating func hall() {
    var d = Dice("clutter")
    for i in 0..<rows * 6 {
      if i % 6 == 0 { room.cut() }
      let q = Self.seat(i), z = q.z + 0.78, at = M4.move(q.x, 0, z)
      let small = rows > 16 ? 243 : rows > 7 ? 324 : 486; let sign = p.spot(small, small * 80 / 243) { c, r in c.fill(r, paint(0x8d5730)) }; signs.append(sign)
      desk(at, sign: sign); clutter(at, &d); stop(1.6, 0.77, 0.74, q.x, 0.385, z)
      fans.append(V3(q.x, 2.78, q.z + 0.28))
      tubes.append((V3(q.x - 0.56, Self.high - 0.075, z + 0.72), V3(q.x + 0.56, Self.high - 0.075, z + 0.72)))
    }
    room.cut() // The far wall: the count in red lights, cupboards with files on top, and an old computer nobody dares to throw out.
    let f = far
    room.solid.add(flat(V3(-2.56, 1.95, f + 0.09), V3(5.12, 0, 0), V3(0, 0.8, 0)), board.ink(5.12, 0.8, glow: 0.55)); put(soft(5.3, 0.96, 0.08, 0.02), black, 0, 2.35, f + 0.04)
    for x: Float in [-8.6, -7.6, -4.9, 5.0, 7.7, 8.65] { cupboard(x, f + 0.3, 0, &d) }
    put(soft(0.42, 0.36, 0.4, 0.05), Ink(0xcfc6ae, gloss: 0.2), 3.6, 0.95, f + 0.32); put(soft(0.34, 0.27, 0.02, 0.03), Ink(0x2b3a38, gloss: 0.9), 3.6, 0.96, f + 0.52); put(box(0.7, 0.04, 0.5), teak, 3.6, 0.75, f + 0.32); for e: Float in [-1, 1] { put(box(0.04, 0.75, 0.44), teak, 3.6 + e * 0.32, 0.375, f + 0.32) }; stop(0.7, 1.1, 0.5, 3.6, 0.55, f + 0.32)
    for k in 0..<6 { put(soft(0.36, 0.13, 0.27, 0.03), Ink(d.pick([0xa8352c, 0xb8402f, 0x9c2f28])), -3.5 + Float(k % 2) * 0.42, 0.07 + Float(k / 2) * 0.135, f + 0.3, ry: d.between(-0.15, 0.15)) } // files tied up in red cloth
    let dial = p.spot(256, 256) { c, r in
      c.setFillColor(paint(0xfbf8ee)); c.fillEllipse(in: r.insetBy(dx: 2, dy: 2)); for k in 1...12 { let a = CGFloat(k) / 12 * 2 * .pi, q = CGPoint(x: r.midX + sin(a) * 98, y: r.midY + cos(a) * 98); c.text("\(k)", font(signFont, 42), paint(0x1c1a1a), x: q.x, y: q.y - 15, middle: true) }
      for k in 0..<60 { let a = CGFloat(k) / 60 * 2 * .pi; c.setStrokeColor(paint(0x1c1a1a)); c.setLineWidth(k % 5 == 0 ? 4 : 1.5); c.move(to: CGPoint(x: r.midX + sin(a) * 121, y: r.midY + cos(a) * 121)); c.addLine(to: CGPoint(x: r.midX + sin(a) * 114, y: r.midY + cos(a) * 114)); c.strokePath() }; c.text("AJANTHA ST.", font(bookFont, 13), paint(0x8a2a22), x: r.midX, y: r.midY + 34, middle: true) }
    for m in [M4.move(-4.05, 2.42, f + 0.05), .move(0, 2.86, Self.front + 0.07)] { // real time
      var c = Mesh(); let round = (0..<32).map { k -> V2 in let a = Float(k) / 32 * 2 * .pi; return V2(cos(a), sin(a)) }; c.add(slab(round.map { $0 * 0.29 }, 0.06), Ink(0x3a2418, gloss: 0.5), 0, 0, -0.012)
      var face = flat(V3(-0.262, -0.262, 0), V3(0.524, 0, 0), V3(0, 0.524, 0)); face.p = round.map { V3($0.x * 0.262, $0.y * 0.262, 0.019) }; face.n = Array(repeating: V3(0, 0, 1), count: 32); face.uv = round.map { V2(($0.x + 1) * 0.262, ($0.y + 1) * 0.262) }; face.i = (1..<31).flatMap { [0, UInt32($0), UInt32($0 + 1)] }
      c.add(face, dial.ink(0.524, 0.524, gloss: 0.5)); room.solid.add(c, m); clocks.append(m * .move(0, 0, 0.026)) }
    let rule = p.spot(300, 150) { c, r in c.fill(r, paint(0xf4efdf)); c.setStrokeColor(paint(0xb3261e)); c.setLineWidth(5); c.stroke(r.insetBy(dx: 7, dy: 7)); c.text("PLEASE SWITCH OFF", font(signFont, 34), paint(0xb3261e), x: r.midX, y: 94, middle: true); c.text("FAN AND LIGHT", font(signFont, 34), paint(0xb3261e), x: r.midX, y: 60, middle: true); c.text("BEFORE LEAVING", font(signFont, 26), paint(0x1c1a1a), x: r.midX, y: 28, middle: true) }
    room.solid.add(flat(V3(Self.side - 0.012, 1.78, 5.0), V3(0, 0, 0.6), V3(0, 0.3, 0)), rule.ink(0.6, 0.3, gloss: 0.3)); room.solid.add(flat(V3(-Self.side + 0.012, 1.62, 2.75), V3(0, 0, -0.6), V3(0, 0.3, 0)), rule.ink(0.6, 0.3, gloss: 0.3))
    // The notice board, fire buckets with sand.
    room.solid.add(flat(V3(Self.side - 0.05, 1.32, 1.55), V3(0, 0, 1.3), V3(0, 0.86, 0)), notices.ink(1.3, 0.86)); put(soft(0.05, 0.96, 1.4, 0.01), teak, Self.side - 0.03, 1.75, 2.2)
  }
  private mutating func cupboard(_ x: Float, _ z: Float, _ ry: Float, _ d: inout Dice) {
    var m = Mesh(); m.add(soft(0.9, 1.92, 0.46, 0.015, cell: 0.4), almirah, 0, 0.98, 0); m.add(box(0.006, 1.8, 0.004), 0x4d5a54, 0, 0.98, 0.231)
    m.add(rod(0.012, 0.012, 0.12, 8), steel, 0.07, 1.02, 0.25, rx: .pi / 2); m.add(box(0.02, 0.13, 0.02), steel, 0.07, 1.02, 0.28); for y: Float in [0.05] { m.add(box(0.86, 0.06, 0.44), black, 0, y, 0) }
    for k in 0..<Int(d.between(2, 6)) { m.add(soft(0.34, 0.09, 0.26, 0.02), Ink(d.pick([0xc9b48c, 0xa8352c, 0xd8c9a4, 0x6d7f8c])), d.between(-0.22, 0.22), 1.99 + Float(k / 2) * 0.09, d.between(-0.05, 0.05), ry: d.between(-0.3, 0.3)) }
    room.solid.add(m, .move(x, 0, z) * .turn(y: ry)); if abs(ry) < 0.1 { stop(0.9, 1.95, 0.5, x, 0.98, z) } else { stop(0.5, 1.95, 0.9, x, 0.98, z) }
  }

  // ---- Your cabin ----

  /// Teak below, glass above, from x0 to x1 at the front line, with a gap for the door.
  private mutating func partition(_ x0: Float, _ x1: Float, gap: ClosedRange<Float>) {
    let z = Self.front, t = Ink(0x7d4a28, gloss: 0.45, layer: s.teak)
    for (a, b) in [(x0, gap.lowerBound), (gap.upperBound, x1)] where b - a > 0.05 {
      put(box(b - a, 0.82, 0.05, cell: 0.35), t, (a + b) / 2, 0.41, z); put(box(b - a, 0.06, 0.09), t, (a + b) / 2, 0.85, z); put(box(b - a, 0.08, 0.09), t, (a + b) / 2, 2.52, z)
      let n = max(1, Int(((b - a) / 1.15).rounded())); for k in 0...n { put(box(0.07, 2.56, 0.09), t, mix(a, b, Float(k) / Float(n)), 1.28, z) }
      room.glass.add(flat(V3(a, 0.88, z), V3(b - a, 0, 0), V3(0, 1.6, 0)), 0xbfd8d0); stop(b - a, Self.high, 0.14, (a + b) / 2, Self.high / 2, z, glass: true)
    }
    put(box(x1 - x0, 0.74, 0.07, cell: 0.4), cream, (x0 + x1) / 2, 2.93, z); put(box(gap.upperBound - gap.lowerBound, 0.08, 0.09), t, (gap.lowerBound + gap.upperBound) / 2, 2.52, z)
  }
  private mutating func inner(_ x: Float, _ z0: Float, _ z1: Float) { // a plastered wall with two sides
    for sx: Float in [-1, 1] { wall(V3(x + sx * 0.06, 0, z0), V3(0, 0, 1), z1 - z0, V3(sx, 0, 0), thick: 0) }
    put(box(0.12, Self.high, 0.02), cream, x, Self.high / 2, z0); put(box(0.12, Self.high, 0.02), cream, x, Self.high / 2, z1); stop(0.12, Self.high, z1 - z0, x, Self.high / 2, (z0 + z1) / 2)
  }
  private mutating func cabin() {
    partition(-4, 4, gap: -0.72...0.72)
    inner(-4.03, 3.2, 3.9); inner(-4.03, 5.1, 9.5); inner(4.03, 3.2, 9.5); put(box(0.12, Self.high - 2.2, 1.2), cream, -4.03, 2.2 + (Self.high - 2.2) / 2, 4.5)
    var q = Dice("diwali"); for k in 0...96 { let u = Float(k) / 96, part = u * 6, s = part - part.rounded(.down), x = -3.9 + 7.8 * u, y = 2.5 - sin(s * .pi) * 0.13; put(ball(0.026, 7), Ink(q.pick([0xc97a16, 0xb8620e, 0xa9701f, 0xd08a1c])), x, y, Self.front + 0.08); if k % 16 == 0 { for i in 0..<6 { put(ball(0.027 - Float(i) * 0.001, 7), Ink(q.pick([0xc97a16, 0xb8620e, 0xc98f2a])), x, 2.47 - Float(i) * 0.045, Self.front + 0.085) } } } // marigolds nobody took down
    let boss = p.spot(420, 120) { c, r in c.fill(r, paint(0x14110f)); c.setStrokeColor(paint(0xd9b45b)); c.setLineWidth(4); c.stroke(r.insetBy(dx: 9, dy: 9)); c.text("BOSS", font(signFont, 92), paint(0xe9c873), x: r.midX, y: 28, middle: true) }
    // The big desk: papers and photos under a sheet of glass.
    let z = Self.bossDesk.z, t = Ink(0x6e3f22, gloss: 0.5, layer: s.teak)
    put(soft(2.2, 0.06, 1.0, 0.015, cell: 0.2), t, 0, 0.745, z); put(box(2.0, 0.6, 0.03, cell: 0.35), t, 0, 0.43, z - 0.42); for e: Float in [-1, 1] { put(box(0.46, 0.7, 0.84, cell: 0.35), t, e * 0.82, 0.36, z) }; stop(2.2, 0.78, 1.0, 0, 0.39, z)
    let under = p.spot(512, 232) { c, r in // calendars, cards, a bus pass from 2019
      var d = Dice("under"); c.fill(r, paint(0x35503f)); for _ in 0..<15 { c.saveGState(); c.translateBy(x: CGFloat(d.next()) * r.width, y: CGFloat(d.next()) * r.height); c.rotate(by: CGFloat(d.between(-0.5, 0.5))); let w = CGFloat(d.between(40, 84)), h = w * CGFloat(d.pick([0.6, 0.7, 1.3]) as Float); c.fill(CGRect(x: -w / 2, y: -h / 2, width: w, height: h), paint(d.pick([0xf5efe0, 0xe8dcc0, 0xf2d7a0, 0xd8e4ea, 0xf0c8b8]))); c.fill(CGRect(x: -w * 0.4, y: h * 0.18, width: w * 0.5, height: h * 0.1), paint(d.pick([0xb3261e, 0x1d4f9c, 0x333333]))); for k in 0..<3 { c.fill(CGRect(x: -w * 0.4, y: -h * 0.02 - CGFloat(k) * h * 0.13, width: w * CGFloat(d.between(0.4, 0.8)), height: h * 0.045), paint(0x555555, 0.7)) }; c.restoreGState() } }
    room.solid.add(flat(V3(-1.04, 0.7765, z + 0.44), V3(2.08, 0, 0), V3(0, 0, -0.88), cell: 0.2), under.ink(2.08, 0.88, gloss: 0.95))
    put(slab([V2(-0.16, 0), V2(0.16, 0), V2(0.16, 0.075), V2(-0.16, 0.075)], 0.018), teak, -0.5, 0.778, z - 0.37, rx: 0.28, ry: .pi); room.solid.add(flat(V3(-0.152, 0.005, 0.0095), V3(0.304, 0, 0), V3(0, 0.066, 0)), boss.ink(0.304, 0.066, gloss: 0.7), .move(-0.5, 0.778, z - 0.37) * .turn(x: 0.28, y: .pi))
    let letter = p.spot(300, 420) { c, r in c.fill(r, paint(0xfdfaf1)); c.text("DAFTAR", font(signFont, 56), paint(0xb3261e), x: r.midX, y: 358, middle: true); c.fill(CGRect(x: 24, y: 344, width: 252, height: 3), paint(0xb3261e)); c.text("APPOINTMENT LETTER", font(signFont, 27), paint(0x1c2a52), x: r.midX, y: 304, middle: true)
      for k in 0..<7 { c.fill(CGRect(x: 32, y: 262 - CGFloat(k) * 28, width: k == 6 ? 110 : 236, height: 2), paint(0x9aa2b8)) }; c.setStrokeColor(paint(0x6a3fa0, 0.8)); c.setLineWidth(4); c.strokeEllipse(in: CGRect(x: 196, y: 24, width: 74, height: 74)) }
    for k in 0..<4 { put(box(0.21, 0.0016, 0.297), Ink(0xf6f1e2), Float(k % 2) * 0.004, 0.7785 + Float(k) * 0.0018, z + 0.25, ry: 0.06 + Float(k) * 0.02) }
    room.solid.add(flat(V3(-0.105, 0.0005, 0.1485), V3(0.21, 0, 0), V3(0, 0, -0.297)), letter.ink(0.21, 0.297), .move(0, 0.786, z + 0.25) * .turn(y: 0.1))
    put(soft(0.11, 0.018, 0.075, 0.005), Ink(0x23262a, gloss: 0.4), 0.2, 0.786, z + 0.2, ry: -0.2); put(box(0.09, 0.003, 0.055), Ink(0x5a3a8c), 0.2, 0.796, z + 0.2, ry: -0.2); put(lathe([V2(0.024, 0), V2(0.024, 0.012), V2(0.008, 0.022), V2(0.007, 0.045), V2(0.016, 0.06), V2(0.014, 0.078), V2(0, 0.084)], 16), Ink(0x7a3b1e, gloss: 0.6), 0.205, 0.797, z + 0.2)
    put(rod(0.0045, 0.0045, 0.14, 8), Ink(0x1c4fa0, gloss: 0.7), -0.16, 0.782, z + 0.24, rx: .pi / 2, ry: 0.5)
    // Phone with a curly wire, pen stand.
    put(soft(0.2, 0.06, 0.2, 0.02), Ink(0xd8cdb4, gloss: 0.5), 0.82, 0.808, z + 0.06, ry: -0.3); put(soft(0.055, 0.045, 0.23, 0.02), Ink(0xd8cdb4, gloss: 0.5), 0.76, 0.86, z + 0.04, ry: -0.3); room.solid.add(bar((0..<46).map { let a = Float($0) * 0.9; return V3(0.7 - Float($0) * 0.0055 + cos(a) * 0.008, 0.79 + sin(a) * 0.008, z + 0.17) }, 0.0028, 4), Ink(0xd8cdb4))
    // The assistant's desk, turned towards you.
    let a = Self.assistantSeat; desk(.move(a.x - 0.78, 0, a.z) * .turn(y: -.pi / 2), sign: nil, wide: 1.4); stop(0.76, 0.77, 1.4, a.x - 0.78, 0.385, a.z)
    // Window air conditioner that drips, clock, calendar, cupboard, a shelf with the radio on it.
    put(soft(0.68, 0.42, 0.34, 0.02), Ink(0xe9e4d5, gloss: 0.3), -2.5, 2.35, Self.back - 0.1); for k in 0..<8 { put(box(0.6, 0.012, 0.01), 0x9a968a, -2.5, 2.2 + Float(k) * 0.03, Self.back - 0.275) }; put(box(0.16, 0.22, 0.12), Ink(0xd8d2c0), -2.05, 1.72, Self.back - 0.06)
    room.solid.add(flat(V3(-3.955, 1.35, 7.9), V3(0, 0, -0.52), V3(0, 0.65, 0)), calendar.ink(0.52, 0.65)); var d = Dice("cabin"); cupboard(3.45, 9.2, .pi, &d)
    put(soft(0.24, 0.03, 0.95, 0.006), teak, 3.85, 1.2, 8.3); for q: Float in [7.95, 8.65] { put(box(0.18, 0.12, 0.02), teak, 3.87, 1.13, q) }
    put(soft(0.15, 0.24, 0.4, 0.02), Ink(0x5a3018, gloss: 0.5, layer: s.teak), 3.84, 1.335, 8.3); room.solid.add(flat(V3(3.763, 1.36, 8.12), V3(0, 0, 0.36), V3(0, 0.085, 0)), radioFace.ink(0.36, 0.085, glow: 0.35)); put(box(0.004, 0.1, 0.36), Ink(0xc9a56a), 3.763, 1.28, 8.3); for q: Float in [8.16, 8.44] { put(rod(0.018, 0.018, 0.02, 12), brass, 3.755, 1.28, q, rz: .pi / 2) }; room.solid.add(bar([V3(3.86, 1.45, 8.12), V3(3.8, 1.8, 7.9)], 0.003, 4), steel)
    for k in 0..<3 { let x = -3.7 + Float(k) * 0.2; put(lathe([V2(0, 0), V2(0.05, 0), V2(0.05, 0.02), V2(0.012, 0.05), V2(0.012, 0.09), V2(0.055, 0.16), V2(0.06, 0.24), V2(0.05, 0.24), V2(0, 0.14)], 14), brass, x, 0.98, 9.28) }; put(box(0.8, 0.96, 0.34, cell: 0.35), teak, -3.5, 0.48, 9.3); stop(0.8, 1, 0.36, -3.5, 0.5, 9.3)
    fans.append(V3(0, 2.78, 7.0)); tubes += [(V3(-0.6, Self.high - 0.075, 5.0), V3(0.6, Self.high - 0.075, 5.0)), (V3(1.9, Self.high - 0.075, 7.6), V3(3.1, Self.high - 0.075, 7.6))]
  }

  /// Shapes are only needed until the graphics chip has them.
  mutating func dropShapes() { room.solid = Mesh(); room.floor = Mesh(); room.glass = Mesh(); room.wet = Mesh() }
  static let screenMid = V3(-5.42, 1.82, back - 0.05), screenSize = V2(2.2, 1.375)
  /// Where a name plate stands and a microphone bends towards somebody at the table.
  static let microphones: [V3] = meetingSeats.map { s, a in let f = Q(angle: a, axis: V3(0, 1, 0)).act(V3(0, 0, 1)), at = s + f * 0.52; return V3(at.x, 0.7725, at.z) }
  private mutating func meetingRoom() {
    partition(-Self.side, -4.1, gap: -5.9 ... -4.75)
    let t = Self.meetingTable, top = Ink(0x7a4526, gloss: 0.8, layer: s.teak), y: Float = 0.7735
    var line: [V2] = []; for k in 0..<40 { let a = Float(k) / 40 * 2 * .pi; line.append(V2(copysign(pow(abs(cos(a)), 0.75), cos(a)) * 0.65, copysign(pow(abs(sin(a)), 0.55), sin(a)) * 1.64)) }
    put(slab(line, 0.045), top, t.x, 0.75, t.z, rx: -.pi / 2); for z: Float in [-0.9, 0.9] { put(box(0.6, 0.72, 0.08, cell: 0.3), top, t.x, 0.36, t.z + z) }; put(box(0.06, 0.3, 1.7), top, t.x, 0.4, t.z); stop(1.24, 0.78, 3.2, t.x, 0.39, t.z)
    // The wall everybody looks at: the pull-down screen, the whiteboard, and a clock over the chair between them
    let b = Self.back; put(soft(2.36, 0.08, 0.09, 0.03), Ink(0xe9e6dc, gloss: 0.3), -5.42, 2.56, b - 0.06); room.solid.add(flat(V3(-4.32, 1.13, b - 0.045), V3(-2.2, 0, 0), V3(0, 1.375, 0), cell: 0.35), screen.ink(2.2, 1.375, glow: 0.115)); put(box(2.3, 0.03, 0.03), 0x2a2c2e, -5.42, 1.11, b - 0.045)
    put(soft(1.98, 1.16, 0.03, 0.01), Ink(0xb9bec2, gloss: 0.7), -7.98, 1.66, b - 0.02); room.solid.add(flat(V3(-7.03, 1.12, b - 0.04), V3(-1.9, 0, 0), V3(0, 1.08, 0), cell: 0.4), whiteboard.ink(1.9, 1.08, gloss: 0.5)); put(box(1.1, 0.02, 0.07), steel, -7.98, 1.07, b - 0.06); for (k, c) in [(0, 0x1d3f8a), (1, 0xb3261e), (2, 0x2f7a4f)] as [(Int, UInt32)] { put(rod(0.008, 0.008, 0.12, 8), Ink(c, gloss: 0.4), -7.75 - Float(k) * 0.16, 1.09, b - 0.065, rz: .pi / 2) }
    let dial = p.spot(192, 192) { c, r in c.setFillColor(paint(0xfbf8ee)); c.fillEllipse(in: r.insetBy(dx: 2, dy: 2)); for k in 0..<12 { let a = CGFloat(k) / 12 * 2 * .pi; c.setStrokeColor(paint(0x1c1a1a)); c.setLineWidth(k % 3 == 0 ? 9 : 4); c.move(to: CGPoint(x: 96 + sin(a) * 86, y: 96 + cos(a) * 86)); c.addLine(to: CGPoint(x: 96 + sin(a) * 68, y: 96 + cos(a) * 68)); c.strokePath() } }
    let on = M4.move(-6.7, 2.86, b - 0.05) * .turn(y: .pi); var c = Mesh(), face = flat(V3(-0.175, -0.175, 0), V3(0.35, 0, 0), V3(0, 0.35, 0)); let round = (0..<28).map { k -> V2 in let a = Float(k) / 28 * 2 * .pi; return V2(cos(a), sin(a)) }; c.add(slab(round.map { $0 * 0.195 }, 0.05), Ink(0x2a2c2e, gloss: 0.5), 0, 0, -0.01); face.p = round.map { V3($0.x * 0.175, $0.y * 0.175, 0.017) }; face.n = Array(repeating: V3(0, 0, 1), count: 28); face.uv = round.map { V2(($0.x + 1) * 0.175, ($0.y + 1) * 0.175) }; face.i = (1..<27).flatMap { [0, UInt32($0), UInt32($0 + 1)] }; c.add(face, dial.ink(0.35, 0.35, gloss: 0.5)); room.solid.add(c, on); clocks.append(on * .move(0, 0, 0.024) * .scale(V3(repeating: 0.66)))
    // The document board on the side wall, and the projector under the ceiling
    room.solid.add(flat(V3(-4.114, 1.32, 5.3), V3(0, 0, 1.6), V3(0, 1.06, 0)), papers.ink(1.6, 1.06)); put(soft(0.03, 1.16, 1.7, 0.008), teak, -4.095, 1.85, 6.1)
    put(soft(0.34, 0.12, 0.28, 0.02), Ink(0xe9e6dc, gloss: 0.4), -6.1, 2.72, 6.2); put(rod(0.02, 0.02, 0.5), steel, -6.1, 3.02, 6.2); put(rod(0.035, 0.035, 0.03, 14), Ink(0x20242a, gloss: 1), -6.03, 2.72, 6.35, rx: .pi / 2)
    // At every place: a name plate, a microphone, something to write on and water with a lid, as it should be
    let names = Meeting.team.map(\.name); for (k, m) in Self.microphones.enumerated() {
      let (seat, a) = Self.meetingSeats[k], turn = Q(angle: a, axis: V3(0, 1, 0)), f = turn.act(V3(0, 0, 1)), side = turn.act(V3(1, 0, 0)), plate = p.spot(240, 72) { c, r in c.fill(r, paint(0x2a1a12)); c.setStrokeColor(paint(0xd9b45b)); c.setLineWidth(3); c.stroke(r.insetBy(dx: 5, dy: 5)); var s: CGFloat = 46; while width(names[k], font(signFont, s)) > 214 { s -= 2 }; c.text(names[k], font(signFont, s), paint(0xf3dc9a), x: r.midX, y: 36 - s * 0.34, middle: true) }
      let stand = seat + f * 0.62 + V3(0, y, 0), to = atan2(-6.7 - stand.x, 3.4 - stand.z); let look = M4.move(stand) * .turn(y: k == 6 ? .pi : mix(to, a, 0.18)); room.solid.add(slab([V2(-0.12, 0), V2(0.12, 0), V2(0.12, 0.072), V2(-0.12, 0.072)], 0.006), Ink(0x2a1a12), look * .turn(x: -0.32)); room.solid.add(flat(V3(-0.117, 0.002, 0.0036), V3(0.234, 0, 0), V3(0, 0.069, 0)), plate.ink(0.234, 0.069, gloss: 0.5), look * .turn(x: -0.32))
      put(rod(0.045, 0.05, 0.022, 16), Ink(0x23262a, gloss: 0.4), m.x + side.x * 0.2, y + 0.011, m.z + side.z * 0.2); let from = m + side * 0.2 + V3(0, 0.02, 0); room.solid.add(bar(curve([from, from + V3(0, 0.12, 0) - f * 0.01, from + V3(0, 0.21, 0) - f * 0.09], 4), 0.005, 6), Ink(0x23262a)); put(pill(0.011, 0.028, 10), 0x17191c, (from - f * 0.105).x, from.y + 0.222, (from - f * 0.105).z, rx: 0.9, ry: a)
      let pad = seat + f * 0.44 - side * 0.05; put(soft(0.15, 0.012, 0.21, 0.003), Ink([0xf5f1e4, 0xe8d9a8, 0xf5f1e4][k % 3]), pad.x, y + 0.006, pad.z, ry: a + 0.08); put(rod(0.004, 0.004, 0.13, 6), Ink([0x1c4fa0, 0xb3261e, 0x23262a][k % 3], gloss: 0.6), pad.x + side.x * 0.06, y + 0.016, pad.z + side.z * 0.06, rx: .pi / 2, ry: a + 0.4)
      let cup = seat + f * 0.55 - side * 0.26; put(lathe([V2(0, 0), V2(0.026, 0), V2(0.031, 0.088), V2(0.029, 0.086), V2(0, 0.006)], 12), Ink(0xcfdcd8, gloss: 1), cup.x, y, cup.z); put(rod(0.036, 0.036, 0.006, 14), steel, cup.x, y + 0.092, cup.z)
    }
    // Biscuits, a jug, the telephone that looks like a starfish, two files nobody opened
    put(lathe([V2(0, 0), V2(0.13, 0), V2(0.15, 0.018), V2(0.13, 0.008), V2(0, 0.008)], 24), steel, t.x + 0.05, y, t.z + 0.42); for k in 0..<9 { let a = Float(k) * 0.7; put(soft(0.055, 0.008, 0.038, 0.003), 0xd9a45c, t.x + 0.05 + cos(a) * 0.07, y + 0.016 + Float(k) * 0.003, t.z + 0.42 + sin(a) * 0.07, ry: a * 2) }
    put(lathe([V2(0, 0), V2(0.065, 0), V2(0.075, 0.12), V2(0.05, 0.2), V2(0.06, 0.24), V2(0.05, 0.24)], 18), steel, t.x - 0.08, y, t.z - 0.62); room.solid.add(bar([V3(0.055, 0.2, 0), V3(0.12, 0.19, 0), V3(0.12, 0.08, 0), V3(0.07, 0.05, 0)], 0.007, 6), steel, .move(t.x - 0.08, y, t.z - 0.62))
    for k in 0..<3 { let a = Float(k) / 3 * 2 * .pi; put(soft(0.075, 0.03, 0.17, 0.014), Ink(0x2a2d32, gloss: 0.45), t.x + sin(a) * 0.085, y + 0.018, t.z - 0.12 + cos(a) * 0.085, ry: a) }; put(rod(0.045, 0.06, 0.04, 18), Ink(0x3a3e44, gloss: 0.5), t.x, y + 0.025, t.z - 0.12); for (dx, dz, c) in [(-0.12, 0.98, 0xa8352c), (0.16, -1.15, 0xc9b48c)] as [(Float, Float, UInt32)] { put(soft(0.23, 0.02, 0.31, 0.004), Ink(c), t.x + dx, y + 0.01, t.z + dz, ry: dx * 2) }
    fans.append(V3(t.x, 2.78, 5.5)); tubes += [(V3(t.x - 0.6, Self.high - 0.075, 4.35), V3(t.x + 0.6, Self.high - 0.075, 4.35)), (V3(t.x - 0.6, Self.high - 0.075, 7.2), V3(t.x + 0.6, Self.high - 0.075, 7.2))]
  }

  private mutating func lobby() {
    let w = Self.side, d = Self.door
    // Two teak doors standing open, and the string of marigolds from the last festival that nobody took down.
    for e: Float in [-1, 1] { put(soft(0.045, 2.1, 0.56, 0.01, cell: 0.4), teak, w + 0.24, 1.06, d.z + e * 0.8, ry: e * 0.3); }
    put(box(0.1, 0.09, 1.35), teak, w - 0.03, 2.2, d.z); for e: Float in [-1, 1] { put(box(0.1, 2.2, 0.09), teak, w - 0.03, 1.1, d.z + e * 0.62) }
    var q = Dice("toran"); for k in 0..<17 { let u = Float(k) / 16, sag = sin(u * .pi * 4) * sin(u * .pi * 4) * 0.07, z = d.z - 0.62 + u * 1.24; put(ball(0.028, 8), Ink(q.pick([0xc97a16, 0xb8620e, 0xa9701f])), w - 0.1, 2.14 - sag, z); if k % 4 == 0 { put(leaf(0.05), Ink(0x5f6a34), w - 0.1, 2.04, z, rz: 1.4) } }
    put(soft(0.55, 0.012, 0.95, 0.004), Ink(0x6d4a34), w - 0.55, 0.006, d.z); put(box(1.6, 0.06, 1.4), Ink(0xb9b2a4), w + 0.9, -0.03, d.z); put(box(0.1, 3.3, 5), cream, w + 1.9, 1.65, d.z); put(box(2, 0.1, 5), white, w + 1.0, 3.0, d.z); lampAt(V3(w + 1.0, 2.8, d.z), 0xfff0d8, 0.5)
    // Shoes stay at the door.
    for y: Float in [0.12, 0.34] { put(box(0.3, 0.02, 0.8), steel, w - 0.2, y, 7.75) }; for z: Float in [7.36, 8.14] { put(box(0.28, 0.42, 0.02), steel, w - 0.2, 0.21, z) }; stop(0.32, 0.45, 0.85, w - 0.2, 0.22, 7.75)
    for k in 0..<5 { let z = 7.45 + Float(k % 3) * 0.24, y: Float = k < 3 ? 0.13 : 0.35, c: UInt32 = q.pick([0x4a2c1a, 0x1f1f22, 0x7a3a20, 0x2c4468]); for e: Float in [-0.05, 0.05] { put(soft(0.24, 0.03, 0.085, 0.015), Ink(c), w - 0.2, y + 0.015, z + e); put(ring(0.04, 0.008, turn: .pi, 8), Ink(c), w - 0.24, y + 0.03, z + e, ry: .pi / 2) } }
    // Fire buckets full of sand.
    let fire = p.spot(128, 128) { c, r in c.fill(r, paint(0xb8201a)); c.text("FIRE", font(signFont, 58), paint(0xffffff), x: r.midX, y: 44, middle: true) }
    put(bar([V3(0, 0, 3.75), V3(0, 0, 5.15)], 0.014, 6), iron, w - 0.17, 1.62, 0)
    for k in 0..<4 { let z = 3.92 + Float(k) * 0.35; put(lathe([V2(0, -0.12), V2(0.085, -0.12), V2(0.125, 0.12), V2(0.118, 0.12), V2(0, 0.1)], 18), fire.ink(1, 1, gloss: 0.5).solid(0xb8201a), w - 0.17, 1.4, z); room.solid.add(flat(V3(w - 0.291, 1.33, z - 0.06), V3(0, 0, 0.12), V3(0, 0.12, 0)), fire.ink(0.12, 0.12, gloss: 0.4)); put(ring(0.12, 0.005, turn: .pi, 12), iron, w - 0.17, 1.52, z, ry: .pi / 2); put(lathe([V2(0.115, 0), V2(0, 0.03)], 14), 0xc9a878, w - 0.17, 1.5, z) }
    // Water: a twenty litre jar on a stand, steel tumblers.
    put(box(0.34, 0.75, 0.34, cell: 0.3), Ink(0xdfe6e8, gloss: 0.3), 4.42, 0.375, 3.75); put(lathe([V2(0.05, 0), V2(0.06, 0.05), V2(0.135, 0.1), V2(0.135, 0.17), V2(0.128, 0.18), V2(0.135, 0.19), V2(0.135, 0.3), V2(0.128, 0.31), V2(0.135, 0.32), V2(0.12, 0.42), V2(0, 0.43)], 24), Ink(0x7db8d8, gloss: 0.9), 4.42, 0.75, 3.75); stop(0.36, 1.2, 0.36, 4.42, 0.6, 3.75)
    // Tea: a kettle on a small gas stove.
    put(box(1.1, 0.04, 0.5, cell: 0.25), teak, 4.75, 0.76, 9.18); for e: Float in [-1, 1] { put(box(0.04, 0.75, 0.44), teak, 4.75 + e * 0.5, 0.37, 9.18) }; stop(1.1, 0.8, 0.5, 4.75, 0.4, 9.18)
    put(soft(0.42, 0.07, 0.3, 0.015), steel, 4.55, 0.82, 9.18); put(ring(0.07, 0.008, 14), iron, 4.55, 0.865, 9.18, rx: .pi / 2)
    room.solid.add(lathe([V2(0, 0), V2(0.1, 0), V2(0.115, 0.04), V2(0.1, 0.1), V2(0.05, 0.135), V2(0.012, 0.15), V2(0.016, 0.17), V2(0, 0.175)], 22), Ink(0xb9b4aa, gloss: 0.85), .move(4.55, 0.87, 9.18)); room.solid.add(bar([V3(0.1, 0.04, 0), V3(0.16, 0.08, 0), V3(0.19, 0.13, 0)], 0.014, 8), Ink(0xb9b4aa, gloss: 0.85), .move(4.55, 0.87, 9.18)); put(ring(0.075, 0.007, turn: .pi, 12), black, 4.55, 0.97, 9.18)
    // Photocopier.
    put(soft(0.72, 0.85, 0.6, 0.03, cell: 0.3), Ink(0xcfd2cf, gloss: 0.3), 6.6, 0.425, 9.12); put(soft(0.74, 0.1, 0.62, 0.02), Ink(0x4a5056, gloss: 0.3), 6.6, 0.9, 9.12); put(soft(0.7, 0.06, 0.5, 0.02), Ink(0xdedfd9), 6.6, 0.98, 9.16); put(box(0.3, 0.012, 0.3), 0xffffff, 7.05, 0.6, 9.12); stop(0.78, 1.02, 0.64, 6.6, 0.5, 9.12)
    var e = Dice("lobby"); cupboard(8.6, 9.2, .pi, &e)
    // The battery that keeps the office going in a power cut.
    put(soft(0.42, 0.2, 0.3, 0.02), Ink(0x23262a, gloss: 0.4), 8.85, 0.72, 3.62); put(soft(0.5, 0.32, 0.26, 0.015), Ink(0x9c2a22, gloss: 0.3), 8.85, 0.3, 3.62); put(box(0.56, 0.02, 0.32), iron, 8.85, 0.6, 3.62); put(box(0.56, 0.02, 0.32), iron, 8.85, 0.12, 3.62); for a: Float in [-1, 1] { for b: Float in [-1, 1] { put(box(0.02, 0.72, 0.02), iron, 8.85 + a * 0.27, 0.36, 3.62 + b * 0.15) } }; stop(0.6, 0.85, 0.36, 8.85, 0.42, 3.62)
    tubes += [(V3(6.0, Self.high - 0.075, 6.2), V3(7.2, Self.high - 0.075, 6.2))]; fans.append(V3(6.6, 2.78, 7.6))
  }
  /// The small things that make it somebody's office. Each has a job.
  private mutating func details() {
    let w = Self.side; var d = Dice("details"); func paper(_ wide: Int, _ tall: Int, _ f: @escaping (CGContext, CGRect) -> Void) -> Pictures.Spot { p.spot(wide, tall, f) }
    func hang(_ s: Pictures.Spot, _ a: V3, _ along: V3, _ h: Float, tilt: Float = 0) { let l = simd_length(along), up = V3(0, 1, 0) * cos(tilt) + along / l * sin(tilt), way = along / l * cos(tilt) - V3(0, 1, 0) * sin(tilt); room.solid.add(flat(a, way * l, up * h), s.ink(l, h, gloss: 0.2)) }
    // Between the hall and the cabin: the poster everybody straightens and that never stays straight, a calendar, notes by hand
    let poster = paper(300, 210) { c, r in c.fill(r, paint(0x24414f)); let sun = CGGradient(colorsSpace: nil, colors: [paint(0xf0b95a), paint(0xc96a3c), paint(0x24414f, 0)] as CFArray, locations: [0, 0.5, 1])!; c.drawRadialGradient(sun, startCenter: CGPoint(x: 220, y: 120), startRadius: 0, endCenter: CGPoint(x: 220, y: 120), endRadius: 90, options: []); c.setFillColor(paint(0x16272f)); c.move(to: CGPoint(x: 0, y: 40)); for (x, y) in [(60, 90), (105, 62), (170, 120), (230, 70), (300, 104), (300, 0), (0, 0)] { c.addLine(to: CGPoint(x: x, y: y)) }; c.fillPath(); c.text("HARD WORK", font(signFont, 38), paint(0xfdf3dc), x: 14, y: 158); c.text("IS THE KEY. PLEASE RETURN THE KEY.", font(bookFont, 13), paint(0xfdf3dc), x: 14, y: 14) }
    hang(poster, V3(-3.8, 1.55, Self.front - 0.055), V3(0.0001, 0, 0) + V3(-0.62, 0, 0), 0.43, tilt: 0.055)
    let note = paper(150, 110) { c, r in c.fill(r, paint(0xfdf6d2)); for (k, l) in ["Fan regulator", "is for show only.", "Do not turn."].enumerated() { c.text(l, font("BradleyHandITCTT-Bold", 18), paint(0x1d3f8a), x: 9, y: 78 - CGFloat(k) * 27) } }
    let tea = paper(150, 110) { c, r in c.fill(r, paint(0xffffff)); for (k, l) in ["Wash your own", "glass. Your mother", "is not posted here."].enumerated() { c.text(l, font("BradleyHandITCTT-Bold", 17), paint(0xa32a22), x: 8, y: 78 - CGFloat(k) * 27) } }
    hang(note, V3(-w + 0.135, 1.62, -1.425), V3(0, 0, -0.15), 0.11, tilt: -0.05); hang(tea, V3(4.7, 1.3, Self.back - 0.012), V3(-0.24, 0, 0), 0.175, tilt: 0.03)
    // By the entrance: the visitors' register on its little table, today's paper, first aid, the wall telephone, the electrical panel
    put(box(0.62, 0.03, 0.44), teak, 8.86, 0.92, 4.62); for a: Float in [-1, 1] { for b: Float in [-1, 1] { put(box(0.03, 0.9, 0.03), teak, 8.86 + a * 0.27, 0.45, 4.62 + b * 0.18) } }; stop(0.62, 0.95, 0.44, 8.86, 0.48, 4.62)
    let register = paper(300, 200) { c, r in c.fill(r, paint(0xf3efdf)); c.fill(CGRect(x: 149, y: 0, width: 3, height: 200), paint(0xc9c0a8)); for k in 0..<11 { c.fill(CGRect(x: 8, y: 14 + CGFloat(k) * 15, width: 284, height: 1), paint(0x9fb6d0)); if k > 3 { c.fill(CGRect(x: 14, y: 17 + CGFloat(k) * 15, width: CGFloat(d.between(40, 110)), height: 5), paint(0x2a3f7a, 0.75)); c.fill(CGRect(x: 160, y: 17 + CGFloat(k) * 15, width: CGFloat(d.between(20, 80)), height: 5), paint(0x2a3f7a, 0.75)) } }; c.text("NAME", font(signFont, 14), paint(0xa32a22), x: 14, y: 182); c.text("WHY", font(signFont, 14), paint(0xa32a22), x: 160, y: 182) }
    put(soft(0.44, 0.025, 0.31, 0.005), Ink(0x6e3327), 8.86, 0.945, 4.62, ry: -.pi / 2 + 0.1); room.solid.add(flat(V3(-0.205, 0.0135, 0.14), V3(0.41, 0, 0), V3(0, 0, -0.28)), register.ink(0.41, 0.28), .move(8.86, 0.945, 4.62) * .turn(y: -.pi / 2 + 0.1)); put(rod(0.004, 0.004, 0.14, 6), Ink(0x1c4fa0), 8.8, 0.965, 4.45, rx: .pi / 2, ry: 0.7)
    put(soft(0.34, 0.42, 0.13, 0.012), Ink(0xf2f0e8, gloss: 0.3), w - 0.07, 1.62, 3.42, ry: .pi / 2); put(box(0.004, 0.05, 0.16), Ink(0x2f7a4f), w - 0.138, 1.64, 3.42); put(box(0.004, 0.16, 0.05), Ink(0x2f7a4f), w - 0.138, 1.64, 3.42) // first aid
    put(soft(0.2, 0.26, 0.07, 0.02), Ink(0xc9bfa5, gloss: 0.5), w - 0.045, 1.5, 7.02, ry: .pi / 2); put(soft(0.055, 0.21, 0.05, 0.022), Ink(0xbdb296, gloss: 0.5), w - 0.115, 1.5, 6.965); put(rod(0.045, 0.045, 0.012, 18), Ink(0x3a3630, gloss: 0.4), w - 0.086, 1.49, 7.06, rz: .pi / 2); room.solid.add(bar((0..<40).map { let a = Float($0) * 0.95; return V3(w - 0.09 + cos(a) * 0.009, 1.38 - Float($0) * 0.007 + sin(a) * 0.006, 6.97 + sin(Float($0) / 40 * .pi) * 0.05) }, 0.0026, 4), Ink(0x3a3630)) // telephone
    let danger = paper(110, 110) { c, r in c.fill(r, paint(0xe8b93a)); c.text("440", font(signFont, 44), paint(0x1c1a1a), x: r.midX, y: 52, middle: true); c.text("VOLTS", font(signFont, 26), paint(0x1c1a1a), x: r.midX, y: 20, middle: true) }
    put(soft(0.5, 0.62, 0.14, 0.01), Ink(0x8a928e, gloss: 0.35), 7.75, 1.62, Self.back - 0.07); hang(danger, V3(7.9, 1.66, Self.back - 0.143), V3(-0.15, 0, 0), 0.15); for k in 0..<5 { put(box(0.05, 0.075, 0.012), 0x1c1a1a, 7.57 + Float(k) * 0.075, 1.47, Self.back - 0.146) }; for k in 0..<4 { put(rod(0.014, 0.014, Self.high - 1.95), plastic, 7.6 + Float(k) * 0.09, 1.93 + (Self.high - 1.95) / 2, Self.back - 0.03) } // electrical panel
    // Tea corner: everything somebody needs who has five minutes
    for (k, c) in [(0, 0xb8642a), (1, 0xf0e8d2), (2, 0x6e4a2c)] as [(Int, UInt32)] { put(lathe([V2(0, 0), V2(0.042, 0), V2(0.042, 0.11), V2(0.036, 0.12), V2(0, 0.12)], 14), Ink(c, gloss: 0.7), 5.02 + Float(k) * 0.095, 0.78, 9.32); put(rod(0.04, 0.04, 0.018, 14), Ink(0xa8352c, gloss: 0.5), 5.02 + Float(k) * 0.095, 0.91, 9.32) }
    for k in 0..<6 { put(lathe([V2(0, 0), V2(0.021, 0), V2(0.027, 0.062), V2(0.025, 0.06), V2(0, 0.004)], 10), Ink(0xd8e2de, gloss: 1), 4.86 + Float(k % 3) * 0.062, 0.78, 9.06 + Float(k / 3) * 0.062) }; put(soft(0.09, 0.14, 0.055, 0.012), Ink(0x4a8ac0, gloss: 0.4), 4.3, 0.85, 9.32, ry: 0.2) // milk
    // Your cabin: a stapler, the newspaper, a trophy case nobody asks about
    put(soft(0.035, 0.03, 0.15, 0.008), Ink(0x2b4a7c, gloss: 0.5), 0.62, 0.795, 6.72, ry: 0.5); put(soft(0.28, 0.012, 0.36, 0.003), Ink(0xe3ddcb), -0.78, 0.785, 6.1, ry: -0.3); put(box(0.2, 0.002, 0.03), 0x33302a, -0.75, 0.793, 5.98, ry: -0.3)
  }
  private mutating func lampAt(_ p: V3, _ c: UInt32, _ power: Float) { room.lamps.append(Lamp(p - V3(0.1, 0, 0), p + V3(0.1, 0, 0), c, power)) }

  // ---- Out of the window ----

  private mutating func city() {
    var d = Dice("street"); let street: Float = -4.4, z0 = far - 24, z1 = Self.back + 24
    for sx: Float in [-1, 1] {
      let x = sx * (Self.side + 0.3), near: Float = sx < 0 ? 11 : 6.5
      room.solid.add(flat(V3(sx < 0 ? x - 60 : x, street, z1), V3(60, 0, 0), V3(0, 0, z0 - z1), cell: 8), Ink(0x77706a)) // ground
      room.solid.add(flat(V3(sx < 0 ? x - near + 1.5 : x + 1.5, street + 0.02, z1), V3(near - 3, 0, 0), V3(0, 0, z0 - z1), cell: 6), Ink(0x3d3c3e)) // road
      var z = z1
      while z > z0 { room.cut() // houses across the street: shops below, washing and water tanks above
        let wide = d.between(6, 10), tall = d.between(sx < 0 ? 6 : 4.4, sx < 0 ? 13 : 9), deep: Float = 9, cx = x + sx * (near + deep / 2), cz = z - wide / 2, body = Ink(d.pick([0xe7c9a4, 0xd99a86, 0x9cc0c4, 0xe3d9bd, 0xa9c29a, 0xe0b45e, 0xcfa7ae]), layer: s.lime), trim = Ink(d.pick([0x7a3b2c, 0x2f5d62, 0xf0e8d4, 0x35507a]))
        put(box(deep, tall, wide - 0.25, cell: 3), body, cx, street + tall / 2, cz); put(box(deep + 0.3, 0.5, wide - 0.1), body, cx, street + tall + 0.2, cz)
        let face = cx - sx * deep / 2, floors = Int(tall / 3)
        put(box(0.5, 0.7, wide - 0.6), Ink(d.pick([0x35507a, 0x8f3b30, 0xc9a03c, 0x3f6b58]), glow: 0.12, dims: true), face - sx * 0.2, street + 2.75, cz) // a shop board, lit at night
        put(box(0.06, 2.3, wide - 1.6), Ink(0x4a4038, glow: 0.05, dims: true), face - sx * 0.02, street + 1.2, cz); for k in 0..<3 { put(box(0.3, 0.05, wide - 1.8), Ink(0x8a6a48), face - sx * 0.05, street + 0.6 + Float(k) * 0.6, cz); for i in 0..<Int((wide - 2) / 0.35) { put(box(0.18, d.between(0.18, 0.42), 0.24), Ink(d.pick([0xc9503a, 0xd9ad48, 0x4a759c, 0xf0ede4, 0x5f9078])), face - sx * 0.12, street + 0.8 + Float(k) * 0.6, cz - wide / 2 + 1.2 + Float(i) * 0.35) } } // goods
        shops.append((V3(face - sx * 0.3, street + 2.42, cz), wide - 1.5))
        for fl in 1..<max(2, floors + 1) { for k in 0..<Int(wide / 2.2) {
          let wz = cz - wide / 2 + 1.3 + Float(k) * 2.2, y = street + Float(fl) * 3 + 1.2, on = d.next() < 0.55; if y + 0.8 > street + tall { continue }
          put(box(0.12, 1.5, 1.2), trim, face, y, wz); put(box(0.06, 1.3, 1.0), Ink(on ? d.pick([0xffd9a0, 0xe4f0ff, 0xffe9c4]) : 0x38424a, gloss: 0.6, glow: on ? 0.075 : 0, dims: true), face - sx * 0.05, y, wz)
          if k % 2 == 0 { put(box(0.9, 0.08, 2.0), body, face - sx * 0.45, y - 0.95, wz); for b in 0..<9 { put(box(0.03, 0.8, 0.03), trim, face - sx * 0.88, y - 0.55, wz - 0.95 + Float(b) * 0.237) }; put(box(0.05, 0.05, 2.0), trim, face - sx * 0.88, y - 0.13, wz)
            if d.next() < 0.6 { for c in 0..<4 { let tall = d.between(0.4, 0.75), at = V3(face - sx * 0.8, y + 0.72, wz - 0.88 + Float(c) * 0.45); let ink = Ink(d.pick([0xc9503a, 0xf2efe6, 0x4a759c, 0xd9ad48, 0x7d4f6e, 0x5f9078]), sways: true); var g = sheet((0...3).map { r in (0...2).map { k in at + V3(0, -tall * Float(r) / 3, 0.18 * Float(k)) } }, thick: 0.01); g.uv = g.p.map { V2(0, (at.y - $0.y) * 1.5) }; room.solid.add(g, ink) } } }
        } }
        put(rod(0.62, 0.66, 1.2, 14), Ink(0x17181a, gloss: 0.3), cx - sx * 2.5, street + tall + 1.05, cz + d.between(-1.5, 1.5)); if d.next() < 0.5 { put(rod(0.62, 0.66, 1.2, 14), Ink(0x17181a, gloss: 0.3), cx - sx * 1.0, street + tall + 1.05, cz + 1) }
        put(lathe([V2(0, 0), V2(0.2, 0.03), V2(0.36, 0.12), V2(0.35, 0.13), V2(0, 0.02)], 14), Ink(0xc9ccd0), cx - sx * 4, street + tall + 0.8, cz - 1.2, rx: -0.7, ry: d.between(-1, 1)); put(rod(0.02, 0.02, 0.5, 6), iron, cx - sx * 4, street + tall + 0.6, cz - 1.2)
        z -= wide
      }
      for k in 0..<Int((z1 - z0) / 11) { room.cut() // neem trees, poles and far too many wires
        let tz = z1 - 5 - Float(k) * 11, tx = x + sx * 2.1; tree(V3(tx, street, tz), &d)
        put(rod(0.07, 0.1, 6.6, 8), Ink(0x8a8880), tx - sx * 0.3, street + 3.3, tz - 5.5); put(box(1.1, 0.07, 0.07), iron, tx - sx * 0.3, street + 6.2, tz - 5.5); put(soft(0.34, 0.08, 0.16, 0.03), Ink(0xfff1d6, glow: 1, dims: true), tx + sx * 0.6, street + 5.7, tz - 5.5); room.lamps.append(Lamp(V3(tx + sx * 0.5, street + 5.6, tz - 5.5), V3(tx + sx * 0.7, street + 5.6, tz - 5.5), 0xffd9a0, 2.2))
        for i in 0..<5 { let px = tx - sx * 0.3 - 0.5 + Float(i) * 0.25, sag = d.between(0.3, 0.9); room.solid.add(bar((0...6).map { let u = Float($0) / 6; return V3(px, street + 6.24 - sag * 4 * u * (1 - u), tz - 5.5 - 11 * u) }, 0.012, 3), black) }
      }
      room.cut(); for _ in 0..<26 { let q = d.between(45, 130), h = d.between(9, 34), wide = d.between(8, 18), cz = d.between(z0 - 60, z1 + 60); put(box(12, h, wide), Ink(0x9aa3b0), x + sx * q, street + h / 2, cz); for _ in 0..<7 { put(box(0.2, 1.6, 1.4), Ink(0xffc98a, glow: 0.085, dims: true), x + sx * (q - 6.1), street + d.between(2, h), cz + d.between(-wide / 2.3, wide / 2.3)) } }
    }
    room.cut(); room.solid.add(flat(V3(-90, street - 0.02, z1 + 80), V3(180, 0, 0), V3(0, 0, -200), cell: 40), Ink(0x6d675f))
    for k in 0..<5 { let x = -14 + Float(k) * 7, h = d.between(5, 9); put(box(6.4, h, 8), Ink(d.pick([0xe7c9a4, 0x9cc0c4, 0xd99a86]), layer: s.lime), x, street + h / 2, Self.back + 13); put(rod(0.62, 0.66, 1.2, 14), black, x, street + h + 0.6, Self.back + 10.5) } // behind your window
  }
  private mutating func tree(_ p: V3, _ d: inout Dice) {
    let h = d.between(4.4, 5.8), bark = Ink(0x5d4a3a), top = p + V3(d.between(-0.2, 0.2), h, d.between(-0.2, 0.2)); room.solid.add(bar(curve([p, p + V3(0.12, h * 0.4, 0.1), top], 3), 0.13, 7), bark)
    var ends: [V3] = [top]; for k in 0..<7 { let a = Float(k) * 0.9 + d.next(), l = d.between(1.0, 1.9), from = mix(p + V3(0.1, h * 0.45, 0.08), top, d.between(0.1, 0.9)), to = from + V3(cos(a) * l, d.between(0.5, 1.5), sin(a) * l); room.solid.add(bar([from, mix(from, to, 0.5) + V3(0, 0.12, 0), to], 0.045, 5), bark); ends.append(to) }
    for e in ends where abs(e.x) > Self.side + 1.35 { var c = ball(0.44, 9); let a = d.next() * 6; for i in c.p.indices { let p = c.p[i], dent: Float = 0.2 * sin(p.x * 8 + a) * sin(p.y * 7 + a), bump: Float = 0.14 * sin(p.z * 13); c.p[i] = V3(p.x, p.y * 0.72, p.z) * (1 + dent + bump); c.uv[i] = V2(0, 0.45) }; room.solid.add(c, Ink(0x37502b, sways: true), e.x, e.y, e.z) } // the dark inside of the crown
    for e in ends { for _ in 0..<110 { // sprays of leaves
      let a0 = d.next() * 6.283, up = d.between(-0.9, 1), out = d.between(0.36, 0.86), flat0 = sqrt(1 - up * up), q = e + V3(cos(a0) * flat0, up * 0.8, sin(a0) * flat0) * out; if abs(q.x) < Self.side + 0.55 { continue }
      let a = d.next() * 6.283, u = V3(cos(a), d.between(-0.6, 0.3), sin(a)) * d.between(0.17, 0.3), v = simd_normalize(simd_cross(u, V3(d.between(-0.5, 0.5), 1, d.between(-0.5, 0.5)))) * d.between(0.05, 0.085), ink = Ink(d.pick([0x4f7338, 0x5e8340, 0x436633, 0x72934c, 0x4d703d]), sways: true)
      var leaf = Shape(); let flat = simd_normalize(simd_cross(u, v)); for s: Float in [1, -1] { let f = UInt32(leaf.p.count); leaf.p += [q, q + u * 0.45 + v * s, q + u, q + u * 0.45 - v * s]; leaf.n += Array(repeating: flat * -s, count: 4); leaf.uv += Array(repeating: V2(0, 0.55), count: 4); leaf.i += [f, f + 1, f + 2, f, f + 2, f + 3] }; room.solid.add(leaf, ink) } }
  }
}
extension Ink { func solid(_ rgb: UInt32) -> Ink { Ink(rgb, gloss: gloss) } }
