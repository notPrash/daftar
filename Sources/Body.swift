import Foundation
import simd

/// What somebody does with their body right now. Office life, never a claim about the project: only `type` belongs to real work.
enum Doing { case rest, chin, behindHead, sip, type, read, news, phone, stretch, lookUp, fan, fix, point, crossed, behindBack, hipHand, explain, laugh, wave, asleep, startled, despair, pour, cheer }

final class Person {
  enum Mode { case sitting, foot, flying, back, arriving }
  var data: Project, seat: Int
  let look: Look, nature: Nature, home: V3, face: Float, desk: M4? // where the chair belongs, which way it faces, and their desk
  var mode = Mode.sitting, b: Body, turn: Q, spin = V3(), off = V3(), shove = V3(), aside: Float = 0, path: [V3] = []
  // On their feet
  var up: Float = 0, slide: Float = 0, fall: Float = 0, chair: M4 // 0 sits, 1 stands; how far the chair is rolled back; 1 lies on the floor; where the chair is left
  var heading: Float, vel = V3(), stride: Float = 0, hurry: Float = 1, route: [V3] = [], stuck = 0.0, step = V3() // step: a small sidestep around someone
  var doing: Doing?, carry: Props.Carry?, script: [Act] = [], since = 0.0, restless = 0.0, busyWith: String?, away = false
  // How the body is held, always on its way to the next pose
  var held = Stance(), lid: Float = 0.3, fan: Float = 0, blades = Float.random(in: 0...6), lamp: Float = 1, broken = false
  var hurt = -9.0, wake = 0.0, sore: Float = 0, holi: Float = 0, colour: UInt32 = 0, beaten = false, hits = 0
  var words = "", quiet = 0.0, speaking = false, thinking = false, facing: V3?, talkUntil = 0.0
  var began = 0.0, until = 0.0, chai = 0.0, from = V3(), tilt = Q(angle: 0, axis: V3(0, 1, 0)), sipping: Float = 0, late = -999.0, sway: Float = 0
  var seen = true, owed: Float = 0, fanBroken = false, lightOff = false, cheer = -9.0, hasFloor = false, holds: Thing? // in the last picture; time not lived yet; small troubles of the day
  var mouth: Float? // how far the voice opens it; nothing: nobody hears a voice
  var gaze = V2(), eyes = V2(), glance = 0.0 // where the eyes go, inside the head
  let beat: Float

  init(_ d: Project, _ look: Look, _ nature: Nature, seat: Int, home: V3, face: Float, desk: M4?) {
    (data, self.look, self.nature, self.seat, self.home, self.face, self.desk, heading) = (d, look, nature, seat, home, face, desk, face)
    b = Body(at: home + V3(0, 0.5, 0), r: 0.42, slip: 1.1, heavy: true); turn = Q(angle: face, axis: V3(0, 1, 0)); beat = Float(seat % 97) * 2.399; chair = .move(home) * .turn(y: face)
    var dice = Dice(d.id); blades = dice.next() * 6
  }
  var isTeam: Bool { data.id.hasPrefix("team") }
  var isGuest: Bool { data.id.hasPrefix("guest") }
  var isProject: Bool { !isTeam && !isGuest && data.id != "assistant" }
  var floor: V3 { V3(b.at.x, 0, b.at.z) }
  var root: M4 { M4.move(b.at) * M4(turn) * .move(0, -0.5 + 0.1 * fall, 0) * .turn(x: 1.42 * fall) }
  var waist: V3 { mix(Kit.waist, Kit.stand, up) + V3(0, 0, sin(up * .pi) * 0.06) }
  var top: V3 { (root * .move(waist) * .turn(x: held.lean) * .move(Kit.neck)).point(V3(0, 0.26, 0)) }
  /// Where they stand after getting up: between the chair, rolled back, and the desk.
  var stand: V3 { home + Q(angle: face, axis: V3(0, 1, 0)).act(V3(0, 0, -0.17)) }
}

/// Where the wrists go, measured from the spot on the floor under somebody, how far they lean and how the head is held.
struct Stance {
  var lean: Float = 0.05, neck = V3(), wrist = [V3(-0.17, 0.812, 0.335), V3(0.17, 0.812, 0.335)], point = [V3(0.55, -0.1, 1), V3(-0.55, -0.1, 1)], palm = [V3(0, -1, 0), V3(0, -1, 0)], fast: Float = 7
  mutating func right(_ w: V3, _ p: V3, _ q: V3) { wrist[1] = w; point[1] = p; palm[1] = q }
  mutating func left(_ w: V3, _ p: V3, _ q: V3) { wrist[0] = w; point[0] = p; palm[0] = q }
  /// The same with both hands, mirrored.
  mutating func both(_ w: V3, _ p: V3, _ q: V3) { right(w, p, q); let n = V3(-1, 1, 1); left(w * n, p * n, q * n) }
}

extension Office {
  /// The pose somebody should be in. `t` is time in seconds, a little different for everyone, so nobody moves together.
  func stance(_ p: Person, _ doing: Doing, _ t: Float) -> Stance {
    var s = Stance(); let h = p.waist.y, slow: Float = calm ? 0 : 1, b = p.beat, n = p.nature
    s.neck = V3(sin(t * 0.7 + b) * 0.03, sin(t * 0.33 + b * 5) * 0.42, 0)
    if p.up > 0.5 { // standing: arms hang, and swing with every step
      let v = simd_length(p.vel), swing = min(0.2, v * 0.15) * n.swing; s.lean = n.stoop + v * 0.035; s.neck.y *= v > 0.3 ? 0.35 : 1; s.neck.x -= n.stoop * 0.8
      for i in 0..<2 { let e: Float = i == 0 ? -1 : 1; s.wrist[i] = V3(e * 0.232, h - 0.082, 0.045 + sin(p.stride + (i == 0 ? 0 : .pi)) * swing); s.point[i] = V3(-e * 0.08, -1, 0.12); s.palm[i] = V3(-e, 0, 0.1) }
    }
    switch doing {
    case .rest: if p.up < 0.5 && n.leg { s.neck.x += sin(t * 21) * 0.004 * slow }
    case .type: s.lean = 0.14; s.neck = V3(0.2 + sin(t * 0.9 + b) * 0.03, sin(t * 0.8 + b) * 0.12, 0); s.fast = 18
      for i in 0..<2 { let e: Float = i == 0 ? -1 : 1, k = t * (i == 0 ? 17 : 21) + b + Float(i) * 2; s.wrist[i] = V3(e * 0.083 + sin(t * 2.3 + b + Float(i)) * 0.022, 0.822 + max(0, sin(k)) * 0.014 * (sin(t * 0.7 + b) > -0.75 ? 1 : 0), 0.362); s.point[i] = V3(e * -0.12, -0.24, 1) }
    case .asleep: s.lean = 0.93 + sin(t * 1.2 + b) * 0.012 * slow; s.neck = V3(-0.35, p.seat % 2 == 0 ? 1.15 : -1.15, 0.1); s.wrist = [V3(0.10, 0.80, 0.42), V3(-0.09, 0.825, 0.38)]; s.point = [V3(1, 0, 0.1), V3(-1, 0, 0.15)]
    case .chin: s.lean = 0.28; s.right(V3(0.105, 0.985, 0.215), V3(-1, 0.2, -0.05), V3(0, 1, -0.1)); s.neck.y *= 0.4; s.neck.x -= 0.02 // chin on the back of the hand
    case .behindHead: s.lean = -0.13; s.both(V3(0.07, h + 0.6, -0.13), V3(-1, 0.3, 0), V3(0, 0, 1)); s.neck.x -= 0.12
    case .sip: let u = sin(t * 0.55 + b); p.sipping = ease(p.sipping, u > 0.72 ? 1 : 0, 5, step); let low = p.up > 0.5 ? V3(0.15, h + 0.17, 0.27) : V3(0.2, 0.812, 0.36)
      s.right(mix(low, V3(0.07, h + 0.48, 0.21), p.sipping), mix(V3(-0.6, 0, 1), V3(-0.75, 0.25, 0.35), p.sipping), mix(V3(-0.8, 0, -0.35), V3(-0.4, 0, -0.9), p.sipping)); s.neck.x -= p.sipping * 0.16; if p.sipping > 0.3 { s.neck.y *= 0.2 }
    case .read: s.both(V3(0.12, h + (p.up > 0.5 ? 0.2 : 0.31), 0.28), V3(-0.15, 0.35, 1), V3(0, 1, -0.3)); s.neck = V3(0.34, sin(t * 0.5 + b) * 0.1, 0); s.lean += 0.04
    case .news: s.both(V3(0.27, h + 0.34, 0.3), V3(-0.1, 1, 0.1), V3(-1, 0, 0)); s.neck = V3(0.14, sin(t * 0.4 + b) * 0.22, 0)
    case .phone: s.right(V3(0.13, h + 0.55, 0.045), V3(-0.12, 1, 0.12), V3(-1, 0, 0.1)); if p.up > 0.5 && simd_length(p.vel) < 0.2 { let g = sin(t * 1.7 + b); s.left(V3(-0.2 + g * 0.05, h + 0.16 + g * 0.05, 0.26), V3(0.3, 0.4, 1), V3(0.7, 0.6, 0)) }; s.neck.z = -0.1
    case .stretch: let u = sin(min(1, Float(now - p.since) / 2.6) * .pi); s.both(mix(V3(0.23, h + 0.2, 0.1), V3(0.15, h + 0.88, -0.03), u), V3(-0.25, 1, 0), V3(0, 0, 1)); s.lean = -0.16 * u; s.neck = V3(-0.3 * u, 0, 0); s.fast = 5
    case .lookUp: s.neck = V3(-0.55, sin(t * 0.8 + b) * 0.15, 0)
    case .fan: s.right(V3(0.16 + sin(t * 9) * 0.055, h + 0.4, 0.25), V3(-0.35, 1, 0), V3(-0.8, 0, -0.5)); s.neck = V3(-0.1, sin(t * 0.7 + b) * 0.2, sin(t * 0.6) * 0.06); s.fast = 16
    case .fix: s.lean = 0.2; s.neck = V3(0.22, sin(t * 1.1) * 0.12, 0); let k = sin(t * 5.3); s.right(V3(0.11 + k * 0.03, h + 0.26 + abs(k) * 0.03, 0.42), V3(-0.1, 0.05, 1), V3(-0.5, -0.8, 0)); s.left(V3(-0.13, h + 0.22, 0.4), V3(0.2, 0, 1), V3(0.6, -0.7, 0)); s.fast = 14
    case .point: s.right(V3(0.16, h + 0.44, 0.45), V3(0, 0.06, 1), V3(-1, 0, 0)); s.neck.y = 0
    case .crossed: s.right(V3(-0.09, h + 0.23, 0.18), V3(-1, 0.15, 0.1), V3(0, 0, -1)); s.left(V3(0.09, h + 0.18, 0.17), V3(1, 0.1, 0.1), V3(0, 0, -1))
    case .behindBack: s.both(V3(0.055, h + 0.0, -0.165), V3(-1, -0.25, 0), V3(0, 0, -1)); s.neck.x -= 0.03
    case .hipHand: s.right(V3(0.215, h + 0.035, 0.02), V3(-0.4, -0.6, 0.5), V3(-1, 0, 0)); s.lean -= 0.02
    case .explain: let a = sin(t * 2.7 + b), c = sin(t * 1.9 + b * 2), low = p.up > 0.5 ? h + 0.18 : 0.94; s.lean += 0.05; s.wrist = [V3(-0.2 + c * 0.05, low + a * 0.06, 0.32), V3(0.2 + a * 0.06, low + 0.02 + c * 0.07, 0.32)]; s.point = [V3(0.4, 0.5, 1), V3(-0.4, 0.6, 1)]; s.palm = [V3(0.6, 0.6, -0.2), V3(-0.6, 0.6, -0.2)]; s.neck = V3(sin(t * 5) * 0.04, s.neck.y * 0.3, 0)
    case .laugh: s.lean = -0.06 + sin(t * 15) * 0.02 * slow; s.neck = V3(-0.2 + sin(t * 15) * 0.05 * slow, s.neck.y * 0.3, 0); s.both(V3(0.11, h + (p.up > 0.5 ? 0.12 : 0.3), 0.2), V3(-1, 0.1, 0.2), V3(0, 0, -1)); s.fast = 12
    case .wave: s.right(V3(0.27, h + 0.72, 0.1 + cos(t * 7) * 0.05 * slow), V3(sin(t * 7) * 0.35 * slow, 1, 0.05), V3(0, 0, 1)); s.neck.x = -0.05; s.fast = 12
    case .startled: s.both(V3(0.19, h + 0.46, 0.22), V3(0.15, 1, 0), V3(0, 0, 1)); s.lean = -0.12; s.neck = V3(-0.12, s.neck.y * 0.4, 0); s.fast = 16
    case .cheer: s.both(V3(0.2 + sin(t * 13) * 0.03, h + 0.74 + sin(t * 13) * 0.05, 0.08), V3(0.1, 1, 0), V3(0, 0, 1)); s.neck = V3(-0.18, 0, 0); s.fast = 14
    case .despair: s.lean = p.up > 0.5 ? 0.05 : 0.24; s.both(V3(0.115, h + (p.up > 0.5 ? 0.62 : 0.52), 0.1), V3(-0.55, 0.8, -0.3), V3(-0.3, 0, -1)); s.neck = V3(0.25, sin(t * 2.2) * 0.14, 0)
    case .pour: s.lean = 0.14; s.right(V3(0.1, h + 0.27 + sin(t * 2) * 0.02, 0.38), V3(-0.3, -0.35, 1), V3(-0.8, -0.2, 0)); s.left(V3(-0.1, h + 0.06, 0.36), V3(0.3, 0, 1), V3(1, 0, 0)); s.neck = V3(0.3, 0, 0)
    }
    if p.holds != nil && p.up > 0.5 { s.both(V3(0.1, h + 0.07, 0.27), V3(-0.2, 0.1, 1), V3(-0.4, 1, 0)); s.neck.x += 0.12 }
    if let c = p.carry, p.up > 0.5 { // full hands come first
      switch c {
      case .stack, .parcel, .sweets: s.both(V3(0.14, h + 0.05, 0.25), V3(-0.12, 0.05, 1), V3(0, 1, 0)); if c == .stack { s.lean -= 0.08; s.neck.x -= 0.12 }
      case .file: if doing != .read && doing != .fan { s.left(V3(-0.1, h + 0.17, 0.15), V3(0.7, 0.2, 0.6), V3(0, 0, -1)) }
      case .glass, .tumbler: if doing != .sip { s.right(V3(0.15, h + 0.17, 0.27), V3(-0.6, 0, 1), V3(-0.8, 0, -0.35)) }
      case .tiffin: s.right(V3(0.225, h - 0.08, 0.05), V3(0, -1, 0.1), V3(-1, 0, 0))
      default: break }
    }
    return s
  }

  func draw(_ p: Person, _ s: Scene, rim: Bool) {
    if p.away || !sight.ball(p.b.at + V3(0, 0.3, 0), r.stage.isDay ? 2.4 : 1.25) { drawDesk(p, s); return } // not in the picture, nor its shadow
    inSight += 1; if p.mode == .foot { onFoot += 1 }
    let l = p.look, d = p.data, far = simd_length(p.b.at - cam.at), near = far < fine, root = p.root, awake = isAwake(p), t = now + Double(p.beat), white = SIMD4<UInt32>(repeating: 0xffff_ffff)
    var c = [l.skin, l.shirt, l.hair, l.cloth]; if p.holi > 0 { c = c.map { blend($0, p.colour, p.holi * 0.8) } }
    let tint = SIMD4(hue(c[0]), hue(c[1]), hue(c[2]), hue(c[3])), glow = d.needsYou || d.status == .working
    var lamp = V4(); if glow, p.mode == .sitting, let desk = p.desk { lamp = V4(desk.point(V3(0, 0.9, -0.12)), Float(bitPattern: hue(d.needsYou ? 0xffb020 : 0x8fd8ff, 0))) }
    func add(_ part: Int, _ m: M4, plain: Bool = false, rough: Int = -1, rims: Bool = true) { let i = Instance(m, tint: plain ? white : tint, lamp: lamp); s.things[part].append(i); if rough >= 0 { s.rough[rough].append(i) }; if rim && rims { s.rims.append((part, i)) } }
    func add(_ q: Kit.Pair, _ m: M4) { add(near ? q.near : far < fine * 2 ? q.far : q.tiny, m, rough: q.tiny) }

    let seated = p.up < 0.02 && p.mode != .foot, stool = near ? kit.chair : kit.stool, chair = seated ? root : p.chair
    if !p.isGuest { add(stool, chair, rough: kit.stool); s.shades.append(Glow(V3(chair.spot.x, 0.004, chair.spot.z), 0.5, V3(), seated && p.b.at.y > 0.7 ? 0 : 0.55)) }

    // Hips, legs and feet
    let base = p.waist, pelvis = root * .move(base) * .turn(x: p.held.lean * 0.25), v = simd_length(p.vel), long = clamp(v * 0.33, 0, 0.36), tall = p.up > 0.5
    if l.body == 0 { add(kit.hips, pelvis) } else if !tall { add(kit.skirt, root * .move(0, 0, 0.12 * p.up) ) } else { let sway = M4.turn(x: sin(p.stride * 2) * 0.03 * v, z: sin(p.stride) * 0.05 * v); add(l.body == 1 ? kit.gown : kit.drape, pelvis * sway) }
    if l.body == 0 || tall { for i in 0..<2 {
      let e: Float = i == 0 ? -1 : 1, a = p.stride + (i == 0 ? 0 : .pi), hip = base + V3(e * Kit.hip.x, Kit.hip.y, Kit.hip.z), lift = max(0, sin(a)) * min(1, v * 1.6) * (0.06 + 0.035 * p.nature.bounce)
      let sit = V3(e * 0.1, 0.085, 0.36), step = V3(e * (0.1 - 0.02 * min(1, v)), 0.085 + lift, 0.03 - cos(a) * long + (p.carry == .stack ? 0.02 : 0)), ankle = mix(sit, step, smooth(0.1, 0.95, p.up))
      let (thigh, shin, end) = Kit.reach(hip, ankle, V3(e * 0.14, 0.15, 1), Kit.thighs, Kit.shins), pitch = tall ? sin(a) * cos(a) * -0.5 * min(1, v) + (sin(a) < 0 && cos(a) > 0.4 ? 0.3 * (cos(a) - 0.4) * min(1, v) : 0) : 0
      if l.body < 2 { add(kit.thigh, root * thigh); add(kit.shin, root * shin) }; add(l.body == 0 ? kit.shoe : kit.foot, root * .move(end) * .turn(x: pitch, y: e * 0.1))
    } }

    // Body and head
    let waist = M4.move(base) * .turn(x: p.held.lean), body = root * waist, back = waist.inverse, k = p.held.neck
    add([kit.shirt, kit.kurta, kit.saree][l.body], body); if near && l.body == 0 { add(kit.card, body, plain: true) }
    let head = body * .move(Kit.neck) * .turn(x: k.x, y: k.y, z: k.z) * .scale(V3(repeating: l.size)), talks = p.speaking || now < p.talkUntil, loud = now - p.hurt < 1.4 || p.mode == .flying || p.doing == .startled || p.doing == .laugh || now < p.cheer || p.mouth.map { $0 > 0.32 } ?? (talks && sin(t * 17) + sin(t * 11.3) > 0.1), blink = (t * 0.23).truncatingRemainder(dividingBy: 1) < 0.025
    add(kit.head, head); add(kit.hair[l.style], head); if l.beard > 0 { add(l.beard == 1 ? kit.moustache : kit.beard, head) }
    if far < 18 { add(!awake || blink ? kit.shut : far < 4.5 ? kit.eyes : kit.dots, head, rims: false); if awake && !blink && far < 4.5 { add(kit.iris, head * .move(sin(p.eyes.x) * 0.0126, sin(p.eyes.y) * -0.0126, 0), rims: false) }; if far < 11 || loud { add(loud ? kit.shout : kit.mouth, head, rims: false) } }; if l.glasses && far < 11 { add(kit.glasses, head, plain: true) }

    // Arms and what is in the hands
    var hands = [M4.one, .one]
    for i in 0..<2 {
      let e: Float = i == 0 ? -1 : 1, shoulder = V3(Kit.shoulder.x * e, Kit.shoulder.y, Kit.shoulder.z), w = p.held.wrist[i], hint = !awake && seated ? V3(e, -0.1, -0.1) : w.y > base.y + 0.57 ? V3(e, -0.25, 0.1) : w.z < -0.05 ? V3(e, -0.2, -0.6) : V3(e * 0.75, -1, -0.35)
      let (u, f, end) = Kit.reach(shoulder, back.point(w), back.way(hint)); hands[i] = body * Kit.along(end, back.way(p.held.point[i]), back.way(p.held.palm[i]))
      add(l.long ? (i == 0 ? kit.longL : kit.longR) : (i == 0 ? kit.sleeveL : kit.sleeveR), body * u); add(l.long ? (i == 0 ? kit.armLongL : kit.armLongR) : (i == 0 ? kit.armL : kit.armR), body * f); add(i == 0 ? kit.handL : kit.handR, hands[i])
    }
    if let c = p.carry ?? (p.sipping > 0 || p.doing == .sip || now < p.chai && seated && awake && p.doing == nil && d.status != .working && !d.needsYou && spot != .laptop(d.id) ? .glass : nil) {
      let level = M4(Q(angle: p.yawNow, axis: V3(0, 1, 0))), mid = (hands[0].spot + hands[1].spot) / 2, front = level.way(V3(0, 0, 1)), part = props.carry[c.rawValue]; var m: M4
      switch c {
      case .glass, .tumbler: m = .move(hands[1].point(V3(-0.012, -0.085, 0.045))) * level * .turn(x: -p.sipping * 0.7) * .move(0, c == .glass ? -0.034 : 0, 0)
      case .file: m = p.doing == .read ? .move(mid + front * 0.1 + V3(0, 0.03, 0)) * level * .turn(x: -1.05) : p.doing == .fan ? hands[1] * .move(0, -0.2, 0.0) * .turn(x: 0.15) : .move(hands[0].spot + front * 0.05 + V3(0, 0.05, 0)) * level * .turn(x: -0.08, y: 0.3)
      case .paper: m = .move(mid + front * 0.03 + V3(0, 0.03, 0)) * level * .turn(x: -0.12)
      case .phone: m = hands[1] * .move(-0.012, -0.07, 0.018)
      case .spanner: m = hands[1] * .move(-0.02, -0.07, 0.03) * .turn(x: -1.2)
      case .tiffin: m = .move(hands[1].spot - V3(0, 0.27, 0)) * level
      case .stack, .parcel, .sweets: m = .move(mid + front * 0.1 + V3(0, c == .parcel ? 0.11 : 0.04, 0)) * level * .turn(x: c == .stack ? sin(p.stride * 2) * 0.03 : 0) }
      let i = Instance(m); s.things[part].append(i); s.rough[part].append(i)
    }
    if !seated && p.b.at.y < 1.1 { s.shades.append(Glow(V3(p.b.at.x, 0.005, p.b.at.z), 0.34 + p.fall * 0.3, V3(), 0.5)) }
    drawDesk(p, s)
  }
  /// The laptop stays where it is, whoever is away.
  private func drawDesk(_ p: Person, _ s: Scene) {
    guard let desk = p.desk, sight.ball(desk.spot + V3(0, 0.8, 0), 0.5) else { return }; let d = p.data, white: UInt32 = 0xffff_ffff
    let bright: Float = p.broken ? 0.8 : d.status == .asleep && spot != .laptop(d.id) ? 0 : d.needsYou || d.trouble != nil ? 1 : d.status == .working ? 0.85 : 0.35, i = Instance(Self.lid(desk, p.lid), tint: SIMD4(white, white, white, hue(p.broken ? 0x3b6bff : d.needsYou ? 0xffb63d : d.trouble != nil ? 0xff5a40 : 0xffffff, bright))); s.things[kit.lid].append(i); s.rough[kit.lid].append(i)
  }
  /// Awake as a person. A project that sleeps is something else: its laptop, fan and light stay off.
  func isAwake(_ p: Person) -> Bool { p.data.status != .asleep || now < p.wake || p.mode == .foot || p.up > 0.02 || spot == .laptop(p.data.id) }
}
extension Person { var yawNow: Float { let f = turn.act(V3(0, 0, 1)); return atan2(f.x, f.z) } }
