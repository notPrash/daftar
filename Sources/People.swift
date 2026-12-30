import Foundation
import simd

/// Movable parts, each built once and drawn many times. Bodies come in a fine and a rough version for near and far.
struct Kit {
  typealias Pair = (near: Int, far: Int, tiny: Int) // three versions, for near, far and very far
  let hips, thigh, shin, shoe, foot, skirt, gown, drape, sleeveL, sleeveR, longL, longR, armL, armR, armLongL, armLongR, handL, handR, head: Pair
  let shirt, kurta, saree: Pair
  let hair: [Pair] // short, curly, bun, plait, long, turban, scarf, bald
  let beard, moustache: Pair
  let eyes, iris, dots, shut, mouth, shout, glasses, card, chair, stool, boss: Int
  let fan, blades, tube, lid, glass: Int

  // ---- How somebody is put together ----

  static let waist = V3(0, 0.53, -0.06), stand = V3(0, 0.93, 0), hip = V3(0.088, -0.035, 0.015), neck = V3(0, 0.5, 0.0), shoulder = V3(0.168, 0.405, -0.008), upper: Float = 0.27, fore: Float = 0.24, thighs: Float = 0.42, shins: Float = 0.41

  private static func torso(_ kind: Int) -> Clay {
    var c = Clay(folds: 0.0026, lumps: [(.egg(V3(0, 0.29, 0), V3(0.158, 0.18, 0.1)), 0), (.egg(V3(0, 0.09, 0.012), V3(0.145, 0.18, 0.112)), 0.08), (.limb(V3(-0.148, 0.41, -0.01), V3(0.148, 0.41, -0.01), 0.052, 0.052), 0.07), (.egg(V3(0, -0.04, 0.0), V3(0.17, 0.12, 0.135)), 0.08)])
    if kind > 0 { c.lumps += [(.ball(V3(-0.062, 0.265, 0.075), 0.05), 0.05), (.ball(V3(0.062, 0.265, 0.075), 0.05), 0.05)] }
    c.lumps.append((.cut(V3(0, 0.515, 0.012), V3(0.062, 0.05, 0.062)), 0.02))
    c.lumps.append((.cut(V3(0, -0.215, 0), V3(0.45, 0.1, 0.45)), 0.006)) // the hem
    return c
  }
  /// Where the front (or back) of a body is, so pockets and buttons lie on it.
  private static func skin(_ c: Clay, _ x: Float, _ y: Float, back: Bool = false) -> V3 {
    var z: Float = back ? -0.3 : 0.3; for _ in 0..<40 { let d = c.depth(V3(x, y, z)); if d < 0.0004 { break }; z -= back ? -d : d }
    return V3(x, y, z)
  }
  private static func over(_ c: Clay, _ x: Float, _ z: Float) -> V3 { var y: Float = 0.7; for _ in 0..<40 { let d = c.depth(V3(x, y, z)); if d < 0.0004 { break }; y -= d }; return V3(x, y, z) }

  init(_ r: Renderer, _ code: Pictures.Spot, _ badge: Pictures.Spot) {
    func pair(_ make: (Float) -> Mesh) -> Pair { (r.part(make(1)), r.part(make(2.2)), r.part(make(4))) }
    func one(_ make: (inout Mesh) -> Void) -> Int { var m = Mesh(); make(&m); return r.part(m) }
    let dark: Ink = 0x17120f

    // Legs hang down from the hip like arms from the shoulder, so the same people can sit, stand and walk.
    hips = pair { q in var m = Mesh(); m.add(Clay(folds: 0.002, lumps: [(.egg(V3(0, -0.02, 0.0), V3(0.165, 0.1, 0.125)), 0), (.limb(V3(-0.08, -0.05, 0.01), V3(0.08, -0.05, 0.01), 0.085, 0.085), 0.06)]).mesh(V3(-0.22, -0.18, -0.18), V3(0.22, 0.12, 0.18), 0.017 * q), .cloth); return m }
    thigh = pair { q in var m = Mesh(); m.add(Clay(folds: 0.002, lumps: [(.limb(V3(0, 0.01, 0), V3(0, -0.42, 0), 0.083, 0.06), 0)]).mesh(V3(-0.12, -0.52, -0.12), V3(0.12, 0.12, 0.12), 0.018 * q), .cloth); return m }
    shin = pair { q in var m = Mesh(); m.add(Clay(folds: 0.002, lumps: [(.limb(V3(0, 0, 0), V3(0, -0.37, 0), 0.06, 0.05), 0), (.limb(V3(0, -0.37, 0), V3(0, -0.4, 0.004), 0.053, 0.055), 0.02), (.cut(V3(0, -0.46, 0), V3(0.08, 0.035, 0.08)), 0.004)]).mesh(V3(-0.09, -0.46, -0.09), V3(0.09, 0.09, 0.09), 0.017 * q), .cloth); return m }
    shoe = pair { q in var m = Mesh(); m.add(Clay(lumps: [(.egg(V3(0, -0.045, 0.055), V3(0.043, 0.034, 0.118)), 0), (.egg(V3(0, -0.02, -0.03), V3(0.036, 0.05, 0.05)), 0.03)]).mesh(V3(-0.07, -0.1, -0.11), V3(0.07, 0.05, 0.2), 0.0125 * q), Ink(0x2b1a12, gloss: 0.6)); m.add(box(0.07, 0.012, 0.2), 0x14100d, 0, -0.077, 0.045); return m }
    foot = pair { q in // bare in a sandal
      var m = Mesh(); m.add(Clay(lumps: [(.egg(V3(0, -0.05, 0.055), V3(0.038, 0.024, 0.1)), 0), (.limb(V3(0, 0.03, 0), V3(0, -0.04, -0.012), 0.03, 0.03), 0.03)]).mesh(V3(-0.07, -0.1, -0.09), V3(0.07, 0.07, 0.18), 0.0125 * q), .skin); m.add(soft(0.082, 0.014, 0.225, 0.006, steps: 1), Ink(0x7a4526), 0, -0.077, 0.045); m.add(bar([V3(-0.04, -0.06, 0.07), V3(0, -0.018, 0.08), V3(0.04, -0.06, 0.07)], 0.007, 5), Ink(0x7a4526)); return m }
    gown = pair { q in // a kurta down to the knees
      let c = Clay(folds: 0.003, lumps: [(.egg(V3(0, -0.02, 0), V3(0.17, 0.12, 0.13)), 0), (.block(V3(0, -0.24, 0), V3(0.185, 0.26, 0.135), 0.11), 0.09), (.cut(V3(-0.2, -0.45, 0), V3(0.035, 0.2, 0.1)), 0.02), (.cut(V3(0.2, -0.45, 0), V3(0.035, 0.2, 0.1)), 0.02), (.cut(V3(0, -0.56, 0), V3(0.3, 0.07, 0.3)), 0.01)]); var m = Mesh(); m.add(c.mesh(V3(-0.26, -0.56, -0.2), V3(0.26, 0.14, 0.2), 0.02 * q), .shirt); return m }
    drape = pair { q in // a saree down to the ankles, with its pleats in front
      var l: [(Lump, Float)] = [(.egg(V3(0, -0.02, 0), V3(0.178, 0.12, 0.14)), 0), (.block(V3(0, -0.45, 0), V3(0.172, 0.5, 0.128), 0.08), 0.1), (.block(V3(0, -0.85, 0.01), V3(0.2, 0.2, 0.16), 0.05), 0.2)]; for e in -2...2 { l.append((.limb(V3(Float(e) * 0.014 + 0.02, -0.08, 0.13), V3(Float(e) * 0.034 + 0.03, -0.95, 0.18), 0.013, 0.02), 0.016)) }; l.append((.cut(V3(0, -0.93, 0), V3(0.4, 0.07, 0.4)), 0.01))
      var m = Mesh(); m.add(Clay(folds: 0.003, lumps: l).mesh(V3(-0.27, -0.9, -0.24), V3(0.27, 0.14, 0.26), 0.022 * q), .shirt); return m }
    skirt = pair { q in // a saree or a long kurta over the knees
      let c = Clay(lumps: [(.egg(V3(0, 0.02, -0.05), V3(0.18, 0.11, 0.15)), 0), (.block(V3(0, -0.01, 0.17), V3(0.155, 0.07, 0.24), 0.065), 0.06), (.block(V3(0, -0.22, 0.33), V3(0.15, 0.24, 0.075), 0.06), 0.06), (.limb(V3(0.04, 0.05, 0.38), V3(0.05, -0.44, 0.4), 0.02, 0.025), 0.03), (.limb(V3(-0.02, 0.05, 0.39), V3(-0.03, -0.44, 0.41), 0.016, 0.022), 0.03)])
      var m = Mesh(); m.add(c.mesh(V3(-0.26, -0.5, -0.26), V3(0.26, 0.17, 0.5), 0.017 * q), .shirt, .move(0, 0.52, 0))
      for e: Float in [-1, 1] { m.add(ball(0.05, 12), Ink(0x8a4a2a, gloss: 0.2), e * 0.08, 0.03, 0.42, size: V3(0.75, 0.6, 1.7)) }; return m
    }
    func collar(_ m: inout Mesh, _ c: Clay, _ q: Float) { // stands up round the neck, folds over, and ends in two points
      let tip = Self.skin(c, 0.05, 0.39) + V3(0, 0, 0.005), top = curve([V3(0, 0.505, -0.06), V3(0.042, 0.503, -0.043), V3(0.06, 0.492, -0.006), V3(0.046, 0.471, 0.042), V3(0.007, 0.442, 0.077)], q == 1 ? 4 : 2), low = curve([Self.skin(c, 0, 0.445, back: true) - V3(0, 0, 0.004), V3(0.06, 0.462, -0.064), V3(0.086, 0.458, -0.012), V3(0.079, 0.433, 0.048), tip], q == 1 ? 4 : 2), n = V3(-1, 1, 1)
      let mid = top.indices.map { (top[$0] + low[$0]) / 2 + simd_normalize(V3(top[$0].x, 0.05, top[$0].z)) * 0.007 }
      m.add(sheet([low, mid, top]), .shirt); m.add(sheet([top.map { $0 * n }, mid.map { $0 * n }, low.map { $0 * n }]), .shirt)
    }
    shirt = pair { q in
      let c = Self.torso(0); var m = Mesh(); m.add(c.mesh(V3(-0.24, -0.2, -0.17), V3(0.24, 0.5, 0.19), 0.0145 * q), .shirt); collar(&m, c, q)
      if q == 1 { // buttons down the front, and a pocket with a pen in it
        for k in 0..<6 { let p = Self.skin(c, 0, 0.40 - Float(k) * 0.075); m.add(rod(0.0055, 0.0055, 0.004, 8), Ink(0xf2ece0, gloss: 0.6), p.x, p.y, p.z + 0.001, rx: .pi / 2) }
        m.add(bar((0..<9).map { Self.skin(c, 0.016, 0.42 - Float($0) * 0.06) }, 0.0016, 4), Ink(0xb8b8b8, slot: 2))
        let a = Self.skin(c, 0.075, 0.315) + V3(0, 0, 0.004); m.add(sheet([0.268, 0.295, 0.325, 0.352].map { (y: Float) -> [V3] in [0.036, 0.055, 0.075, 0.094, 0.11].map { (x: Float) -> V3 in Self.skin(c, x, y) + V3(0, 0, 0.0035) } }, thick: 0.003), Ink(0xeaeaea, slot: 2)); m.add(sheet([0.343, 0.3535].map { (y: Float) -> [V3] in [0.036, 0.055, 0.075, 0.094, 0.11].map { (x: Float) -> V3 in Self.skin(c, x, y) + V3(0, 0, 0.0055) } }, thick: 0.002), Ink(0xd8d8d8, slot: 2)); m.add(rod(0.0035, 0.0035, 0.1, 6), Ink(0x1c3f9c, gloss: 0.6), a.x + 0.018, a.y + 0.03, a.z + 0.002, rx: -0.12)
      }; return m
    }
    kurta = pair { q in // with a dupatta over both shoulders
      let c = Self.torso(1); var m = Mesh(); m.add(c.mesh(V3(-0.24, -0.2, -0.17), V3(0.24, 0.5, 0.19), 0.0145 * q), .shirt)
      var folds: [[V3]] = []
      for k in 0...6 { let s = Float(k) / 6, lift: Float = k % 2 == 0 ? 0.003 : 0.008 // hangs in front in a curve, both ends go down the back
        let front = (-6...6).map { i -> V3 in let u = Float(i) / 6, x = u * (0.088 + 0.03 * s); return Self.skin(c, x, 0.43 - (0.075 + 0.1 * s) * (1 - u * u)) + V3(0, 0, lift) }
        func back(_ e: Float) -> [V3] { [Self.over(c, e * (0.082 + 0.03 * s), 0.03) + V3(0, lift + 0.003, 0), Self.over(c, e * (0.076 + 0.036 * s), -0.02) + V3(0, lift + 0.004, 0)] + [0.4, 0.28, 0.14, 0.0].map { (y: Float) -> V3 in Self.skin(c, e * (0.05 + 0.075 * s), y, back: true) - V3(0, 0, lift + 0.008) } }
        folds.append(curve(back(-1).reversed() + front + back(1), q == 1 ? 2 : 1)) }
      m.add(sheet(folds.reversed()), .cloth); return m
    }
    saree = pair { q in // the loose end goes over the left shoulder and down the back
      let c = Self.torso(1); var m = Mesh(); m.add(c.mesh(V3(-0.24, -0.2, -0.17), V3(0.24, 0.5, 0.19), 0.0145 * q), .cloth)
      let d: [V3] = [V3(-0.15, 0.0, 0.05), Self.skin(c, -0.1, 0.08), Self.skin(c, -0.03, 0.18), Self.skin(c, 0.04, 0.28), Self.skin(c, 0.09, 0.36), V3(0.115, 0.452, 0.0), Self.skin(c, 0.11, 0.34, back: true), Self.skin(c, 0.1, 0.18, back: true), Self.skin(c, 0.09, 0.0, back: true), V3(0.09, -0.16, -0.17)]
      var w = Clay(lumps: [(.egg(V3(0, -0.05, 0.0), V3(0.178, 0.13, 0.145)), 0)]); for k in 0..<d.count - 1 { for s: Float in [-0.036, 0, 0.036] { let o = V3(s * 0.75, s * 0.75, 0); w.lumps.append((.limb(d[k] + o, d[k + 1] + o, 0.02, 0.02), 0.012)) } }
      m.add(w.mesh(V3(-0.25, -0.24, -0.24), V3(0.25, 0.54, 0.22), 0.0125 * q), .shirt); return m
    }

    // Arms hang down from the shoulder; elbow and wrist are worked out by `reach`.
    func arm(_ e: Float, _ q: Float, _ long: Bool) -> Mesh {
      var m = Mesh(); let side = M4.scale(V3(e, 1, 1))
      if long { m.add(Clay(folds: 0.0022, lumps: [(.limb(V3(0, 0.0, 0), V3(0, -0.27, 0), 0.05, 0.045), 0)]).mesh(V3(-0.08, -0.33, -0.08), V3(0.08, 0.08, 0.08), 0.0125 * q), .shirt, side) }
      else { m.add(Clay(lumps: [(.limb(V3(0, 0, 0), V3(0, -0.14, 0), 0.05, 0.054), 0), (.cut(V3(0, -0.215, 0), V3(0.075, 0.04, 0.075)), 0.008)]).mesh(V3(-0.08, -0.22, -0.08), V3(0.08, 0.08, 0.08), 0.0125 * q), .shirt, side); m.add(Clay(lumps: [(.limb(V3(0, -0.1, 0), V3(0, -0.27, 0), 0.041, 0.036), 0)]).mesh(V3(-0.06, -0.32, -0.06), V3(0.06, -0.04, 0.06), 0.0125 * q), .skin, side) }
      return m
    }
    func fore(_ e: Float, _ q: Float, _ long: Bool) -> Mesh {
      var m = Mesh(); let side = M4.scale(V3(e, 1, 1))
      if long { m.add(Clay(folds: 0.0022, lumps: [(.limb(V3(0, 0, 0), V3(0, -0.215, 0), 0.043, 0.034), 0), (.cut(V3(0, -0.262, 0), V3(0.05, 0.035, 0.05)), 0.004)]).mesh(V3(-0.07, -0.26, -0.07), V3(0.07, 0.07, 0.07), 0.0125 * q), .shirt, side); m.add(rod(0.026, 0.024, 0.06, 12), .skin, 0, -0.225, 0) }
      else {
        m.add(Clay(lumps: [(.limb(V3(0, 0, 0), V3(0, -0.24, 0), 0.037, 0.024), 0), (.egg(V3(0, -0.075, 0), V3(0.042, 0.09, 0.04)), 0.03)]).mesh(V3(-0.07, -0.29, -0.07), V3(0.07, 0.07, 0.07), 0.0115 * q), .skin, side)
        if e < 0 && q == 1 { m.add(ring(0.0275, 0.004, 18), Ink(0xc9ccd2, gloss: 0.9), 0, -0.212, 0, rx: .pi / 2); m.add(rod(0.015, 0.015, 0.007, 14), Ink(0x1b2230, gloss: 0.9), 0, -0.212, -0.029, rx: .pi / 2) } // a steel watch
      }
      return m
    }
    func palm(_ e: Float, _ q: Float) -> Mesh { // wrist at zero, fingers point down, palm towards z
      var h = Clay(lumps: [(.limb(V3(0, 0, 0), V3(0, -0.02, 0), 0.0235, 0.022), 0), (.egg(V3(0, -0.05, 0.002), V3(0.037, 0.048, 0.0165)), 0.02), (.limb(V3(-0.026, -0.025, 0.006), V3(-0.048, -0.062, 0.022), 0.0115, 0.009), 0.012)])
      for k in 0..<4 { let x = -0.026 + Float(k) * 0.0172, l: Float = [0.052, 0.06, 0.056, 0.042][k]; h.lumps += [(.limb(V3(x, -0.083, 0.003), V3(x * 1.05, -0.083 - l * 0.55, 0.012), 0.0088, 0.0082), 0.006), (.limb(V3(x * 1.05, -0.083 - l * 0.55, 0.012), V3(x * 1.05, -0.083 - l, 0.03), 0.0082, 0.007), 0.003)] }
      var m = Mesh(); m.add(h.mesh(V3(-0.075, -0.17, -0.04), V3(0.06, 0.04, 0.06), [0.0068, 0.014, 0.021][q == 1 ? 0 : q < 3 ? 1 : 2]), .skin, .scale(V3(e, 1, 1))); return m
    }
    (handL, handR) = (pair { palm(-1, $0) }, pair { palm(1, $0) })
    (sleeveL, sleeveR) = (pair { arm(-1, $0, false) }, pair { arm(1, $0, false) }); (longL, longR) = (pair { arm(-1, $0, true) }, pair { arm(1, $0, true) })
    (armL, armR) = (pair { fore(-1, $0, false) }, pair { fore(1, $0, false) }); (armLongL, armLongR) = (pair { fore(-1, $0, true) }, pair { fore(1, $0, true) })

    // ---- Heads: the joint is at the top of the neck, the face looks along z ----

    let low = V3(-0.13, -0.09, -0.14), high = V3(0.13, 0.27, 0.15)
    var c = Clay(lumps: [(.egg(V3(0, 0.135, -0.01), V3(0.076, 0.09, 0.092)), 0), (.egg(V3(0, 0.085, 0.024), V3(0.0605, 0.082, 0.064)), 0.045), (.egg(V3(0, 0.022, 0.055), V3(0.027, 0.02, 0.026)), 0.035), (.limb(V3(0, -0.085, -0.02), V3(0, 0.05, -0.012), 0.05, 0.047), 0.03), (.limb(V3(-0.034, 0.124, 0.074), V3(0.034, 0.124, 0.074), 0.011, 0.011), 0.022)])
    for e: Float in [-1, 1] { c.lumps += [(.ball(V3(e * 0.035, 0.07, 0.05), 0.024), 0.035), (.cut(V3(e * 0.03, 0.104, 0.096), V3(0.018, 0.0125, 0.015)), 0.016), (.egg(V3(e * 0.079, 0.097, -0.004), V3(0.0085, 0.029, 0.018)), 0.01)] }
    c.lumps += [(.limb(V3(0, 0.112, 0.085), V3(0, 0.077, 0.103), 0.0068, 0.0112), 0.014), (.ball(V3(-0.0105, 0.0735, 0.0935), 0.0078), 0.008), (.ball(V3(0.0105, 0.0735, 0.0935), 0.0078), 0.008), (.egg(V3(0, 0.047, 0.077), V3(0.026, 0.012, 0.012)), 0.014)]
    let skull = c; func on(_ x: Float, _ y: Float, _ out: Float = 0) -> V3 { Self.skin(skull, x, y) + V3(0, 0, out) }
    head = pair { q in var m = Mesh(); m.add(skull.mesh(low, high, 0.0062 * q), .skin); return m }
    func shell(_ grow: Float) -> [(Lump, Float)] { [(.egg(V3(0, 0.142, -0.014), V3(0.079 + grow, 0.092 + grow, 0.096 + grow)), 0)] }
    let face: (Lump, Float) = (.cut(V3(0, 0.06, 0.09), V3(0.077, 0.122, 0.082)), 0.01), nape: (Lump, Float) = (.cut(V3(0, -0.01, 0.0), V3(0.12, 0.062, 0.14)), 0.015)
    var styles: [Clay] = []
    styles.append(Clay(lumps: shell(0.004) + [face, nape, (.egg(V3(0.012, 0.213, 0.022), V3(0.066, 0.03, 0.062)), 0.03), (.egg(V3(-0.012, 0.217, 0.052), V3(0.046, 0.022, 0.03)), 0.02), (.cut(V3(-0.052, 0.25, 0.03), V3(0.006, 0.032, 0.07)), 0.014)])) // combed to the side
    var curls = Clay(lumps: shell(0.0) + [face, nape]); var d = Dice("curls"); for _ in 0..<190 { let a = d.next() * 6.283, u = d.between(-0.1, 1), s = sqrt(max(0, 1 - u * u)), p = V3(0, 0.142, -0.014) + V3(cos(a) * s * 0.083, u * 0.096, sin(a) * s * 0.1); if p.z > 0.03 && p.y < 0.188 || p.y < 0.075 { continue }; curls.lumps.append((.ball(p, d.between(0.0085, 0.0135)), 0.004)) }; styles.append(curls)
    let parting: (Lump, Float) = (.cut(V3(0, 0.25, 0.05), V3(0.004, 0.02, 0.09)), 0.008)
    let frame: [(Lump, Float)] = [(.limb(V3(-0.02, 0.215, 0.06), V3(-0.068, 0.165, 0.05), 0.014, 0.014), 0.02), (.limb(V3(-0.068, 0.165, 0.05), V3(-0.083, 0.09, 0.022), 0.014, 0.012), 0.02), (.limb(V3(0.02, 0.215, 0.06), V3(0.068, 0.165, 0.05), 0.014, 0.014), 0.02), (.limb(V3(0.068, 0.165, 0.05), V3(0.083, 0.09, 0.022), 0.014, 0.012), 0.02)]
    styles.append(Clay(lumps: shell(0.005) + [face, nape, (.ball(V3(0, 0.14, -0.13), 0.036), 0.012), parting]))
    var plait: [(Lump, Float)] = shell(0.005) + [face, nape, parting]; for k in 0..<8 { let y = 0.05 - Float(k) * 0.042, z = -0.108 - 0.02 * sin(min(1, Float(k) / 3) * 1.57); plait += [(.egg(V3(-0.009, y, z), V3(0.022, 0.026, 0.018)), 0.004), (.egg(V3(0.009, y - 0.021, z), V3(0.022, 0.026, 0.018)), 0.004)] }; styles.append(Clay(lumps: plait))
    styles.append(Clay(lumps: shell(0.008) + [face] + frame + [(.limb(V3(-0.075, 0.11, -0.01), V3(-0.09, -0.09, 0.0), 0.03, 0.026), 0.03), (.limb(V3(0.075, 0.11, -0.01), V3(0.09, -0.09, 0.0), 0.03, 0.026), 0.03), (.limb(V3(-0.045, 0.1, -0.07), V3(-0.035, -0.1, -0.09), 0.045, 0.036), 0.03), (.limb(V3(0.045, 0.1, -0.07), V3(0.035, -0.1, -0.09), 0.045, 0.036), 0.03), (.limb(V3(0, 0.1, -0.08), V3(0, -0.13, -0.1), 0.045, 0.03), 0.03), parting]))
    var turban: [(Lump, Float)] = [(.egg(V3(0, 0.196, -0.012), V3(0.094, 0.08, 0.112)), 0), (.egg(V3(0, 0.13, -0.045), V3(0.084, 0.075, 0.074)), 0.03)]
    for k in 0..<5 { let t = Float(k) / 4; for e: Float in [-1, 1] { // pleats that meet above the forehead and run down over the ears
      let line = (0...7).map { i -> V3 in let a = Float(i) / 7 * .pi, r = 1.03 - 0.26 * t * t; return V3(e * sin(a) * 0.092 * r + e * 0.002, mix(mix(0.186, 0.13, sin(a / 2)), 0.105, max(0, -cos(a))) + 0.086 * t, -0.012 + cos(a) * 0.106 * r) }
      for i in 0..<7 { turban.append((.limb(line[i], line[i + 1], 0.0165, 0.0165), 0.003)) }
    } }; styles.append(Clay(lumps: turban))
    styles.append(Clay(lumps: [(.egg(V3(0, 0.13, -0.012), V3(0.092, 0.11, 0.108)), 0), (.limb(V3(0, 0.04, 0.0), V3(0, -0.075, -0.004), 0.082, 0.092), 0.05), (.limb(V3(-0.05, 0.02, 0.06), V3(0.06, -0.06, 0.07), 0.026, 0.03), 0.03), (.cut(V3(0, 0.095, 0.115), V3(0.056, 0.082, 0.075)), 0.012)]))
    styles.append(Clay(lumps: shell(0.003) + [face, nape, (.cut(V3(0, 0.235, 0.01), V3(0.074, 0.075, 0.1)), 0.012)]))
    hair = styles.enumerated().map { k, c in pair { q in
      let deep: Float = k == 3 ? -0.34 : k == 4 || k == 6 ? -0.19 : -0.1; var m = Mesh(); m.add(c.mesh(V3(-0.15, deep, -0.19), V3(0.15, 0.29, 0.15), 0.0078 * q), k == 5 || k == 6 ? Ink(0xffffff, slot: 4) : .hair); return m } }
    beard = pair { q in var c = Clay(folds: 0.0022, fine: 4.5, lumps: [(.egg(V3(0, 0.045, 0.034), V3(0.069, 0.072, 0.07)), 0), (.egg(V3(0, 0.0, 0.055), V3(0.038, 0.035, 0.035)), 0.03), (.cut(V3(0, 0.125, 0.06), V3(0.075, 0.066, 0.09)), 0.012), (.cut(V3(0, 0.047, 0.1), V3(0.022, 0.0075, 0.03)), 0.004), (.cut(V3(0, 0.06, -0.07), V3(0.12, 0.12, 0.08)), 0.015)]); c.lumps.append((.limb(V3(-0.026, 0.056, 0.085), V3(0.026, 0.056, 0.085), 0.0065, 0.0065), 0.006)); var m = Mesh(); m.add(c.mesh(V3(-0.1, -0.06, -0.06), V3(0.1, 0.12, 0.13), 0.0068 * q), .hair); return m }
    moustache = pair { q in let m0 = on(0, 0.0605, -0.0015), l = on(0.015, 0.058, -0.001), r = on(0.029, 0.052, -0.001), n = V3(-1, 1, 1), c = Clay(lumps: [(.limb(m0, l, 0.0062, 0.0072), 0), (.limb(l, r, 0.0068, 0.0035), 0.003), (.limb(m0, l * n, 0.0062, 0.0072), 0.002), (.limb(l * n, r * n, 0.0068, 0.0035), 0.003)]); var m = Mesh(); m.add(c.mesh(V3(-0.045, 0.035, 0.065), V3(0.045, 0.08, 0.125), 0.0038 * min(q, 1.6)), .hair); return m }

    func brows(_ m: inout Mesh) { for e: Float in [-1, 1] { m.add(bar([on(e * 0.0125, 0.123, 0.0005), on(e * 0.021, 0.127, 0.001), on(e * 0.031, 0.1285, 0.001), on(e * 0.045, 0.1235, 0.0005)], 0.0033, 6), .hair) } }
    let eye = V3(0.0295, 0.1035, 0.0775)
    eyes = one { m in brows(&m); for e: Float in [-1, 1] { let x = eye.x * e
      m.add(ball(0.0126, 14), Ink(0xece6df, gloss: 0.9), x, eye.y, eye.z)
      let lids = Clay(lumps: [(.ball(V3(0, 0, 0), 0.0146), 0), (.cut(V3(0, -0.0012, 0.014), V3(0.0128, 0.0052, 0.016)), 0.0012)]) // an almond opening, like real lids
      m.add(lids.mesh(V3(-0.018, -0.018, -0.012), V3(0.018, 0.018, 0.018), 0.0019), .skin, x, eye.y, eye.z); m.add(bar((0...6).map { let u = Float($0) / 6 * 2 - 1; return V3(x + u * 0.0122, eye.y + 0.0042 * (1 - u * u) - 0.0008, eye.z + 0.0139 - abs(u * u) * 0.006) }, 0.0009, 4), dark) } }
    iris = one { m in for e: Float in [-1, 1] { let x = eye.x * e; m.add(lathe([V2(0.0064, 0), V2(0.005, 0.0016), V2(0, 0.0024)], 14), Ink(0x3a2115, gloss: 1), x, eye.y, eye.z + 0.011, rx: .pi / 2); m.add(lathe([V2(0.003, 0), V2(0, 0.001)], 10), Ink(0x050404, gloss: 1), x, eye.y, eye.z + 0.0131, rx: .pi / 2) } }
    dots = one { m in for e: Float in [-1, 1] { m.add(ball(1, 6), 0x1a120e, eye.x * e, eye.y, eye.z + 0.012, size: V3(0.0105, 0.0052, 0.004)); m.add(box(0.03, 0.006, 0.006), .hair, 0.029 * e, 0.1275, 0.0885) } } // eyes and brows from a distance
    shut = one { m in brows(&m); for e: Float in [-1, 1] { let x = eye.x * e; m.add(ball(0.0143, 14), .skin, x, eye.y, eye.z); m.add(bar((0...6).map { let u = Float($0) / 6 * 2 - 1; return V3(x + u * 0.0122, eye.y - 0.0046 + u * u * 0.003, eye.z + 0.0139 - u * u * 0.0058) }, 0.001, 4), dark) } }
    mouth = one { m in // corners a little up, so nobody looks cross
      m.add(bar([on(-0.024, 0.0498, -0.001), on(-0.0105, 0.0494, 0), on(0, 0.0484, 0), on(0.0105, 0.0494, 0), on(0.024, 0.0498, -0.001)], 0.0031, 6), Ink(0xc88880, gloss: 0.3, slot: 1)); m.add(bar([on(-0.019, 0.0462, -0.001), on(0, 0.0424, 0), on(0.019, 0.0462, -0.001)], 0.0038, 6), Ink(0xcf9088, gloss: 0.35, slot: 1)); m.add(bar([on(-0.0255, 0.0505, 0.0012), on(-0.0115, 0.0472, 0.0028), on(0, 0.046, 0.003), on(0.0115, 0.0472, 0.0028), on(0.0255, 0.0505, 0.0012)], 0.0009, 4), 0x3a1512) }
    shout = one { m in let z = on(0, 0.045).z; m.add(ball(1, 14), 0x35100e, 0, 0.043, z - 0.004, size: V3(0.0165, 0.0155, 0.0085)); m.add(ring(0.016, 0.0034, 16), Ink(0xc88880, gloss: 0.3, slot: 1), 0, 0.043, z + 0.002); m.add(box(0.019, 0.005, 0.004), 0xf4efe6, 0, 0.0535, z + 0.002) }
    glasses = one { m in for e: Float in [-1, 1] { m.add(ring(0.0215, 0.0017, 20), Ink(0x1a1a1e, gloss: 0.8), e * 0.0305, 0.1025, 0.0985, size: V3(1.05, 0.86, 1)); m.add(bar([V3(e * 0.053, 0.106, 0.0975), V3(e * 0.078, 0.108, 0.06), V3(e * 0.083, 0.106, -0.005)], 0.0015, 5), Ink(0x1a1a1e, gloss: 0.8)) }; m.add(bar([V3(-0.009, 0.105, 0.0995), V3(0, 0.108, 0.1025), V3(0.009, 0.105, 0.0995)], 0.0015, 5), Ink(0x1a1a1e, gloss: 0.8)) }
    card = one { m in // identity card on a ribbon, always worn
      let c = Self.torso(0); for e: Float in [-1, 1] { m.add(bar([V3(e * 0.055, 0.49, -0.03), V3(e * 0.066, 0.46, 0.03)] + [0.4, 0.33, 0.25].map { (y: Float) -> V3 in Self.skin(c, e * 0.06 * (y - 0.2) / 0.24, y) + V3(0, 0, 0.004) } + [V3(0, 0.222, Self.skin(c, 0, 0.222).z + 0.005)], 0.0034, 4), Ink(0x1f4fa3)) }
      let z = Self.skin(c, 0, 0.17).z + 0.012; m.add(soft(0.058, 0.084, 0.003, 0.001), 0xffffff, 0, 0.172, z); m.add(flat(V3(-0.028, 0.131, z + 0.002), V3(0.056, 0, 0), V3(0, 0.082, 0)), badge.ink(0.056, 0.082, gloss: 0.6)) }

    // ---- Furniture that moves ----

    func seat(_ m: inout Mesh, _ c: Ink, tall: Float) {
      let metal = Ink(0x9ba1a6, gloss: 0.75); for k in 0..<5 { let a = Float(k) / 5 * 2 * .pi; m.add(soft(0.04, 0.032, 0.29, 0.012), metal, sin(a) * 0.16, 0.095, cos(a) * 0.16, ry: a); m.add(rod(0.028, 0.028, 0.024, 10), Ink(0x1b1b1d, gloss: 0.3), sin(a) * 0.29, 0.03, cos(a) * 0.29, ry: a + 1, rz: .pi / 2); m.add(rod(0.01, 0.01, 0.06, 6), metal, sin(a) * 0.29, 0.065, cos(a) * 0.29) }
      m.add(rod(0.026, 0.026, 0.3), Ink(0x2a2c2e, gloss: 0.5), 0, 0.25, 0); m.add(soft(0.47, 0.085, 0.46, 0.035, steps: 3), c, 0, 0.425, -0.01); m.add(bar([V3(0, 0.38, -0.12), V3(0, 0.39, -0.26), V3(0, 0.5, -0.31), V3(0, 0.75, -0.315)], 0.017, 8), metal)
      m.add(soft(0.43, tall, 0.06, 0.029, steps: 3), c, 0, 0.6 + tall / 2, -0.285, rx: -0.09) }
    chair = one { m in seat(&m, Ink(0x5a2320, gloss: 0.35), tall: 0.42) }
    stool = one { m in // the same chair from a distance
      let metal = Ink(0x9ba1a6, gloss: 0.75), c = Ink(0x5a2320, gloss: 0.35); for k in 0..<5 { let a = Float(k) / 5 * 2 * .pi; m.add(box(0.04, 0.032, 0.29), metal, sin(a) * 0.16, 0.095, cos(a) * 0.16, ry: a) }; m.add(rod(0.026, 0.026, 0.3, 6), Ink(0x2a2c2e), 0, 0.25, 0); m.add(soft(0.47, 0.085, 0.46, 0.035, steps: 1), c, 0, 0.425, -0.01); m.add(box(0.03, 0.4, 0.03), metal, 0, 0.58, -0.32); m.add(soft(0.43, 0.42, 0.06, 0.029, steps: 1), c, 0, 0.81, -0.285, rx: -0.09) }
    boss = one { m in // yours: taller, armrests, and a white towel over the back
      seat(&m, Ink(0x3a2418, gloss: 0.5), tall: 0.66); for e: Float in [-1, 1] { m.add(bar([V3(e * 0.23, 0.42, 0.08), V3(e * 0.28, 0.5, 0.09), V3(e * 0.28, 0.65, 0.08)], 0.014, 7), Ink(0x9ba1a6, gloss: 0.75)); m.add(soft(0.065, 0.035, 0.32, 0.016), Ink(0x2a1a12, gloss: 0.4), e * 0.28, 0.66, 0.0) }
      m.add(soft(0.4, 0.34, 0.075, 0.03), Ink(0xf3efe6), 0, 1.13, -0.31, rx: -0.09); for y: Float in [1.0, 1.02] { m.add(box(0.402, 0.008, 0.078), Ink(0x2f5d9c), 0, y, -0.298, rx: -0.09) } }
    fan = one { m in let c = Ink(0x6d4a30, gloss: 0.4); m.add(rod(0.012, 0.012, 0.42, 8), Ink(0xd9d3c2, gloss: 0.5), 0, 0.31, 0); m.add(lathe([V2(0.012, 0), V2(0.055, 0.02), V2(0.05, 0.07), V2(0, 0.08)], 16), Ink(0xd9d3c2, gloss: 0.4), 0, 0.44, 0); m.add(lathe([V2(0, -0.055), V2(0.05, -0.05), V2(0.085, -0.02), V2(0.092, 0.02), V2(0.07, 0.055), V2(0.03, 0.09), V2(0, 0.095)], 22), c) }
    blades = one { m in for k in 0..<3 { let a = Float(k) / 3 * 2 * .pi, turn = M4.turn(y: a); m.add(box(0.035, 0.008, 0.16), Ink(0x4d3422, gloss: 0.4), turn * .move(0, 0.0, 0.14)); m.add(slab([V2(-0.055, 0), V2(0.055, 0), V2(0.066, 0.42), V2(0.05, 0.445), V2(-0.05, 0.445), V2(-0.066, 0.42)], 0.005), Ink(0x7a5438, gloss: 0.35), turn * .move(0, 0, 0.19) * .turn(x: .pi / 2, y: 0) * .turn(y: 0.16)) } }
    tube = one { m in m.add(soft(1.24, 0.045, 0.06, 0.008), Ink(0xf0eee6, gloss: 0.3), 0, 0.04, 0); m.add(rod(0.014, 0.014, 1.17, 10), Ink(0xf4f9ff, glow: 0.8, dims: true), 0, -0.008, 0, rz: .pi / 2); for e: Float in [-1, 1] { m.add(box(0.03, 0.05, 0.04), Ink(0xf0eee6), e * 0.6, 0.0, 0) }; m.add(rod(0.011, 0.011, 0.03, 8), Ink(0xb9bdc0, gloss: 0.6), 0.48, 0.0, 0.03) }
    lid = one { m in // hinge at the bottom edge, screen towards minus z
      m.add(soft(0.335, 0.218, 0.0075, 0.0035), Ink(0x9aa0a8, gloss: 0.7), 0, 0.109, 0.004); m.add(flat(V3(0.1645, 0.004, -0.0003), V3(-0.329, 0, 0), V3(0, 0.21, 0)), Ink(0x0b0c0e, gloss: 0.8)); m.add(flat(V3(0.16, 0.0085, -0.0008), V3(-0.32, 0, 0), V3(0, 0.2, 0)), { var i = code.ink(0.32, 0.2, gloss: 0.7, glow: 0.36, dims: true); i.slot = 4; return i }()); m.add(lathe([V2(0.013, 0), V2(0, 0.0008)], 14), Ink(0xe6e9ec, gloss: 0.9), 0, 0.115, 0.0078, rx: .pi / 2) }
    glass = one { m in m.add(lathe([V2(0, 0), V2(0.021, 0), V2(0.027, 0.062), V2(0.0262, 0.062), V2(0.0245, 0.052), V2(0, 0.052)], 10), Ink(0xa8683a, gloss: 0.9)); m.add(lathe([V2(0.0268, 0.054), V2(0.0285, 0.0645), V2(0.0265, 0.0645)], 10), Ink(0xdfe6e2, gloss: 1)) } // cutting chai
  }

  /// Shoulder and wrist decide where the elbow goes. Returns the upper arm, the forearm and the wrist.
  static func reach(_ s: V3, _ wrist: V3, _ hint: V3, _ upper: Float = Kit.upper, _ fore: Float = Kit.fore) -> (M4, M4, V3) {
    var d = wrist - s; let far = clamp(simd_length(d), 0.08, upper + fore - 0.004); d = simd_normalize(d)
    let a = (upper * upper + far * far - fore * fore) / (2 * far), h = sqrt(max(0, upper * upper - a * a)), side = simd_normalize(hint - d * simd_dot(hint, d)), elbow = s + d * a + side * h, end = s + d * far
    return (along(s, elbow - s, -side), along(elbow, end - elbow, -side), end)
  }
  /// Something that hangs down from `at`, turned to point `way`, with its front towards `front`.
  static func along(_ at: V3, _ way: V3, _ front: V3) -> M4 {
    let y = -simd_normalize(way); var z = front - y * simd_dot(front, y); z = simd_length(z) < 0.01 ? simd_normalize(simd_cross(y, V3(1, 0, 0.01))) : simd_normalize(z)
    return M4(V4(simd_cross(y, z), 0), V4(y, 0), V4(z, 0), V4(at, 1))
  }
}

/// What somebody looks like. Decided by the project's folder, so it never changes.
struct Look {
  var skin, shirt, hair, cloth: UInt32, body: Int, style: Int, beard = 0, glasses = false, long = false, idle: Int, size: Float
  init(_ seed: String) {
    var d = Dice(seed + "look"); for _ in 0..<3 { _ = d.next() }
    skin = d.pick([0xd9a67e, 0xc98f66, 0xb97e56, 0xa36a46, 0x8a5638, 0xe4b993, 0xb07750]); hair = d.pick([0x1b1411, 0x1f1713, 0x2a1c15, 0x1b1411, 0x6d6a68, 0x3a231a]); idle = Int(d.next() * 4); size = d.between(0.96, 1.04); glasses = d.next() < 0.34
    if d.next() < 0.45 { // kurta and dupatta, or a saree
      body = d.next() < 0.6 ? 1 : 2; style = d.pick([2, 3, 4, 3, 2, 4, 6]); long = body == 1
      (shirt, cloth) = d.pick([(0xa8324a, 0xe0a83a), (0x1f6f6a, 0xe8d8b0), (0xd98a2b, 0x7a2348), (0x3a4f8f, 0xd9c7e0), (0x7d3f6e, 0xe5b9a0), (0x4f7d3a, 0xf0dc8a), (0xc9563a, 0x2f5d55), (0xe3d6bd, 0xa8324a)])
    } else {
      body = 0; style = d.pick([0, 0, 1, 5, 7, 0, 1]); long = d.next() < 0.4
      shirt = d.pick([0xdfe8f2, 0xa9c4de, 0xf1e9d6, 0xc7d8b8, 0xe6b8a8, 0x8fa8c8, 0xf2f2f0, 0x9a3d3a, 0x3e5c78, 0xd9c08a]); cloth = d.pick([0x2b303b, 0x3b3530, 0x4a4238, 0x23262e, 0x5a5148])
      beard = style == 5 ? 2 : d.pick([0, 1, 1, 0, 2, 0]); if style == 5 { cloth = d.pick([0x1f3a6e, 0x7a1f2b, 0x1d1d22, 0xd0701e]) }
    }
    func dyed(_ c: UInt32) -> UInt32 { let deep = d.between(0.84, 1.04); return [16, 8, 0].reduce(0) { $0 | UInt32(min(255, Float(c >> UInt32($1) & 255) * deep * d.between(0.95, 1.04))) << UInt32($1) } }; shirt = dyed(shirt); cloth = dyed(cloth) // no two shops sell exactly the same red
  }
  init(_ skin: UInt32, _ shirt: UInt32, _ hair: UInt32, _ cloth: UInt32, body: Int, style: Int, beard: Int = 0, glasses: Bool = false, long: Bool = false) {
    (self.skin, self.shirt, self.hair, self.cloth, self.body, self.style, self.beard, self.glasses, self.long, idle, size) = (skin, shirt, hair, cloth, body, style, beard, glasses, long, 0, 1)
  }
  init(helper: Void) { self.init(0xc98f66, 0xe3b04b, 0x1b1411, 0x7a2348, body: 1, style: 3, long: true) }
  /// The seven people of the meeting room, in the order of their seats.
  init(team k: Int) {
    self = [Look(0xd9a67e, 0xc9563a, 0x1f1713, 0x2f5d55, body: 1, style: 4), Look(0xa36a46, 0xa9c4de, 0x1b1411, 0x2b303b, body: 0, style: 1, beard: 2, glasses: true, long: true), Look(0xb97e56, 0x1f6f6a, 0x1b1411, 0xe8d8b0, body: 2, style: 2),
            Look(0xc98f66, 0x3e5c78, 0x1f1713, 0x4a4238, body: 0, style: 0, beard: 1), Look(0xd9a67e, 0xf1e9d6, 0x1b1411, 0xd0701e, body: 0, style: 5, beard: 2, long: true), Look(0x8a5638, 0x9a3d3a, 0x5d5a58, 0x3b3530, body: 0, style: 7, beard: 1, glasses: true),
            Look(0xb07750, 0x7d3f6e, 0x4a4643, 0xe5b9a0, body: 2, style: 2, glasses: true)][k]
  }
}
