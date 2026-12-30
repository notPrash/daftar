import Foundation
import simd

/// The world outside the windows: a little traffic, people walking past, birds, kites, shops that open and close.
/// Cheap on purpose. It is worked out from the time alone, so nothing has to be remembered or calculated while nobody looks.
struct Street {
  static let ground: Float = -4.4
  private struct Ride { let kind: Int, side, lane, speed, gap, start: Float, colour: UInt32 }
  private let rides: [Ride], walkers: [(Person, Float, Float, Float)], shops: [(V3, Float, Float, Float)] // person, side, speed, start; place, width, opens, closes
  private let long: Float

  init(_ p: Place) {
    var d = Dice("traffic"); long = Place.back - p.far + 60; let colours: [UInt32] = [0xb9bec2, 0xa8352c, 0xf0ede4, 0x35507a, 0x8a8f94]
    rides = (0..<6).map { k in Ride(kind: [0, 1, 1, 2, 0, 1, 2, 1, 0][k], side: k % 3 == 2 ? 1 : -1, lane: k % 2 == 0 ? 1 : -1, speed: d.between(5, 8.5), gap: d.between(1.6, 3.4), start: d.between(0, 300), colour: d.pick(colours)) }
    walkers = (0..<4).map { k in let q = Person(Project(id: "guest street \(k)", name: ""), Look("street \(k)"), Nature("street \(k)"), seat: 3000 + k, home: V3(), face: 0, desk: nil); q.mode = .foot; q.up = 1; return (q, k % 3 == 0 ? 1 : -1, d.between(0.9, 1.5) * (k % 2 == 0 ? 1 : -1), d.between(0, 300)) }
    shops = p.shops.map { ($0.0, $0.1, d.between(8.5, 10.5), d.between(20, 22.5)) }
  }

  /// Everything outside for this moment. `much` is 0 when the Mac has to save power.
  func draw(_ o: Office, _ s: Scene, much: Int) {
    let t = Float(o.now.truncatingRemainder(dividingBy: 7200)), h = o.hour, busy = smooth(6.5, 9, h) * (1 - smooth(21, 23.5, h)), dark = !o.r.stage.isDay, white = SIMD4<UInt32>(repeating: 0xffff_ffff), props = o.props, low = Place.back + 28
    func add(_ part: Int, _ m: M4, _ c: UInt32 = 0xffffff, _ d: UInt32 = 0x4a4238, glow: Bool = false) { s.things[part].append(Instance(m, tint: SIMD4(white.x, hue(c), hue(0x2a2c2e), hue(d, dark ? 1 : 0)))) }
    for (at, wide, opens, closes) in shops { let shut = max(1 - smooth(opens, opens + 0.15, h), smooth(closes, closes + 0.15, h)); if o.sight.ball(at, wide) { add(props.shutter, .move(at) * .scale(V3(1, 0.18 + 2.2 * shut, wide)), glow: false) } }
    if much == 0 { return }
    for (k, r) in rides.enumerated() where Float(k) < 1 + 5 * busy {
      let far = long * r.gap, z = low - (t * r.speed + r.start).truncatingRemainder(dividingBy: far), at = V3(r.side * (Place.side + (r.side < 0 ? 5.6 : 4.4)) + r.lane * (r.side < 0 ? 1.5 : 1.0), Self.ground + 0.03, r.lane > 0 ? z : 2 * (low - long / 2) - z); if at.z < low - long || at.z > low || !o.sight.ball(at + V3(0, 1, 0), 2.4) { continue }
      let bump = sin(t * 9 + Float(k)) * 0.012; add([props.auto, props.scooter, props.car][r.kind], .move(at + V3(0, bump, 0)) * .turn(y: r.lane > 0 ? .pi : 0), r.colour, [0xd9c08a, 0x4a759c, 0xb0563a][k % 3]) }
    for (k, w) in walkers.enumerated() where Float(k) < 1 + 3 * busy {
      let (p, side, v, start) = w, far = long * 1.7, u = (t * abs(v) + start).truncatingRemainder(dividingBy: far), z = v > 0 ? low - u : low - long + u, at = V3(side * (Place.side + 1.75 + Float(k % 3) * 0.35), Self.ground, z); if z < low - long || z > low || !o.sight.ball(at + V3(0, 1, 0), 1.2) { continue }
      p.b.at = at + V3(0, 0.5, 0); p.turn = Q(angle: v > 0 ? .pi : 0, axis: V3(0, 1, 0)); p.vel = V3(0, 0, -v); p.stride = t * .pi * abs(v) / max(0.24, 2 * abs(v) * 0.33); p.held = o.stance(p, .rest, t + p.beat); o.draw(p, s, rim: false) }
    if o.weather.rain > 0.4 { return }
    // Birds in the afternoon sky, kites when there is wind, all far enough to be a few lines
    if !dark { let flock = (t / 47).rounded(.down), u = (t / 47 - flock) * 1.6; if u < 1 { for k in 0..<6 { let f = Float(k), e: Float = Int(flock) % 2 == 0 ? -1 : 1, at = V3(e * (30 + f * 1.3), 9 + f * 0.6 + sin(t + f) * 0.4, mix(low, low - long, u) + f * 1.9 * (k % 2 == 0 ? 1 : -1)); add(props.flyer, .move(at) * .turn(y: .pi) * .scale(V3(1.1, 1.1 + sin(t * 11 + f) * 1.6, 1.1))) } }
      for k in 0..<3 { let f = Float(k), at = V3(-(24 + f * 9), 12 + f * 3 + sin(t * 0.5 + f * 2) * 1.6, -2 - f * 7 + sin(t * 0.33 + f) * 3.5); s.things[props.crumb].append(Instance(.move(at) * .turn(x: 0.5, y: 1.2, z: 0.785 + sin(t * 1.3 + f) * 0.2) * .scale(V3(0.85, 1.2, 0.02)), tint: SIMD4(hue([0xc9503a, 0x35507a, 0xd9ad48][k]), white.x, white.x, white.x))) } }
  }
}
