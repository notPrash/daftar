import simd
import Foundation

/// What the graphics chip reads for each corner. 32 bytes, same layout as in Shaders.metal.
struct Vertex { var x, y, z: Float; var n: UInt32; var c: UInt32; var u, v: Float; var m: UInt32 }

struct Shape { var p: [V3] = [], n: [V3] = [], uv: [V2] = [], i: [UInt32] = [] }

/// Colour and surface. `slot` 1 to 4 takes the colour from whoever wears it, `layer` is a painted picture, `dims` lets its glow be turned down.
struct Ink: ExpressibleByIntegerLiteral {
  var rgb: UInt32, gloss: Float = 0, glow: Float = 0, layer = 0, slot = 0, dims = false, sways = false // sways: moves in the wind, more where v is bigger
  var map = V4(1, 1, 0, 0) // picture scale, then offset
  init(integerLiteral v: UInt32) { rgb = v }
  init(_ rgb: UInt32, gloss: Float = 0, glow: Float = 0, layer: Int = 0, slot: Int = 0, dims: Bool = false, sways: Bool = false, map: V4 = V4(1, 1, 0, 0)) {
    (self.rgb, self.gloss, self.glow, self.layer, self.slot, self.dims, self.sways, self.map) = (rgb, gloss, glow, layer, slot, dims, sways, map)
  }
  static let skin = Ink(0xffffff, gloss: 0.14, slot: 1), shirt = Ink(0xffffff, slot: 2), hair = Ink(0xffffff, gloss: 0.35, slot: 3), cloth = Ink(0xffffff, slot: 4)
  var packed: UInt32 { UInt32(clamp(gloss, 0, 1) * 255) | UInt32(clamp(glow, 0, 1) * 255) << 8 | UInt32(layer) << 16 | UInt32(slot) << 24 | (dims ? 1 << 27 : 0) | (sways ? 1 << 28 : 0) }
}

/// A colour the way the graphics chip wants it.
func hue(_ rgb: UInt32, _ alpha: Float = 1) -> UInt32 { (rgb >> 16 & 255) | (rgb & 0xff00) | (rgb & 255) << 16 | UInt32(clamp(alpha, 0, 1) * 255) << 24 }

struct Mesh {
  var v: [Vertex] = [], i: [UInt32] = []

  mutating func add(_ s: Shape, _ ink: Ink, _ at: M4 = .one) {
    let first = UInt32(v.count), mirrored = simd_determinant(at) < 0, m = ink.packed
    let turn = simd_transpose(simd_inverse(simd_float3x3(at.columns.0.xyz, at.columns.1.xyz, at.columns.2.xyz)))
    let c = hue(ink.rgb)
    for k in s.p.indices {
      let p = at.point(s.p[k]), n = simd_normalize(turn * s.n[k]), uv = s.uv.isEmpty ? V2(0, 0) : s.uv[k]
      assert(n.x.isFinite, "a shape without a size: \(s.p[k])")
      v.append(Vertex(x: p.x, y: p.y, z: p.z, n: Mesh.pack(n), c: c, u: uv.x * ink.map.x + ink.map.z, v: uv.y * ink.map.y + ink.map.w, m: m))
    }
    if mirrored { for t in stride(from: 0, to: s.i.count, by: 3) { i += [first + s.i[t], first + s.i[t + 2], first + s.i[t + 1]] } } else { i += s.i.map { first + $0 } }
  }
  mutating func add(_ s: Shape, _ ink: Ink, _ x: Float, _ y: Float, _ z: Float, rx: Float = 0, ry: Float = 0, rz: Float = 0, size: V3 = V3(1, 1, 1)) {
    add(s, ink, .move(x, y, z) * .turn(x: rx, y: ry, z: rz) * .scale(size))
  }
  /// Puts a whole ready-made thing somewhere.
  mutating func add(_ o: Mesh, _ at: M4) {
    let first = UInt32(v.count), turn = simd_float3x3(at.columns.0.xyz, at.columns.1.xyz, at.columns.2.xyz)
    for var a in o.v { let p = at.point(V3(a.x, a.y, a.z)); (a.x, a.y, a.z) = (p.x, p.y, p.z); a.n = Mesh.pack(simd_normalize(turn * Mesh.unpack(a.n))); v.append(a) }
    i += o.i.map { first + $0 }
  }
  static func pack(_ n: V3) -> UInt32 { // 10 bits each, so soft curves shine evenly
    func ten(_ f: Float) -> UInt32 { UInt32(bitPattern: Int32((clamp(f, -1, 1) * 511).rounded())) & 1023 }
    return ten(n.x) | ten(n.y) << 10 | ten(n.z) << 20
  }
  static func unpack(_ n: UInt32) -> V3 { func one(_ s: UInt32) -> Float { Float(Int32(bitPattern: (n >> s) << 22) >> 22) / 511 }; return V3(one(0), one(10), one(20)) }
  var reach: Float { v.reduce(0) { max($0, simd_length(V3($1.x, $1.y, $1.z))) } }
}

// ---- Shapes. Sizes in metres, middle at zero. ----

/// A flat piece from corner `o` along `a` and `b`, cut into cells so baked light has places to change.
func flat(_ o: V3, _ a: V3, _ b: V3, cell: Float = 99) -> Shape {
  var s = Shape()
  let la = simd_length(a), lb = simd_length(b), na = max(1, Int((la / cell).rounded(.up))), nb = max(1, Int((lb / cell).rounded(.up))), n = simd_normalize(simd_cross(a, b))
  for j in 0...nb { for i in 0...na { let s0 = Float(i) / Float(na), t0 = Float(j) / Float(nb); s.p.append(o + a * s0 + b * t0); s.n.append(n); s.uv.append(V2(s0 * la, t0 * lb)) } }
  for j in 0..<nb { for i in 0..<na { let k = UInt32(j * (na + 1) + i), w = UInt32(na + 1); s.i += [k, k + 1, k + w + 1, k, k + w + 1, k + w] } }
  return s
}
func join(_ parts: [Shape]) -> Shape {
  var s = Shape()
  for q in parts { let f = UInt32(s.p.count); s.p += q.p; s.n += q.n; s.uv += q.uv; s.i += q.i.map { $0 + f } }
  return s
}
func box(_ w: Float, _ h: Float, _ d: Float, cell: Float = 99) -> Shape {
  let x = w / 2, y = h / 2, z = d / 2
  return join([
    flat(V3(x, -y, z), V3(0, 0, -d), V3(0, h, 0), cell: cell), flat(V3(-x, -y, -z), V3(0, 0, d), V3(0, h, 0), cell: cell),
    flat(V3(-x, y, z), V3(w, 0, 0), V3(0, 0, -d), cell: cell), flat(V3(-x, -y, -z), V3(w, 0, 0), V3(0, 0, d), cell: cell),
    flat(V3(-x, -y, z), V3(w, 0, 0), V3(0, h, 0), cell: cell), flat(V3(x, -y, -z), V3(-w, 0, 0), V3(0, h, 0), cell: cell),
  ])
}
/// A box with rounded edges.
func soft(_ w: Float, _ h: Float, _ d: Float, _ r0: Float, steps: Int = 2, cell: Float = 99) -> Shape {
  let r = min(r0, min(w, h, d) / 2), half = V3(w, h, d) / 2, core = half - V3(repeating: r)
  func cuts(_ l: Float) -> [Float] { // close together where the edge bends
    let edge = (0...steps).map { r * (1 - tan(Float.pi / 4 * (1 - Float($0) / Float(steps)))) }, inner = l - 2 * r, n = max(1, Int((inner / cell).rounded(.up)))
    let middle = n > 1 ? (1..<n).map { r + inner * Float($0) / Float(n) } : []
    return edge + middle + edge.reversed().map { l - $0 }
  }
  var s = Shape()
  for face in 0..<6 {
    let k = face / 2, side: Float = face % 2 == 0 ? 1 : -1, ua = (k + 1) % 3, va = (k + 2) % 3
    let us = cuts(half[ua] * 2), vs = cuts(half[va] * 2), first = UInt32(s.p.count)
    for v in vs { for u in us {
      var q = V3(); q[k] = half[k] * side; q[ua] = u - half[ua]; q[va] = v - half[va]
      let inner = simd_clamp(q, -core, core), n = simd_length(q - inner) > 1e-6 ? simd_normalize(q - inner) : { var m = V3(); m[k] = side; return m }()
      s.p.append(inner + n * r); s.n.append(n); s.uv.append(V2(u, v))
    } }
    let row = UInt32(us.count)
    for j in 0..<UInt32(vs.count - 1) { for i in 0..<row - 1 {
      let a = first + j * row + i, b = a + 1, c = a + row + 1, d = a + row
      s.i += side > 0 ? [a, b, c, a, c, d] : [a, c, b, a, d, c]
    } }
  }
  return s
}
/// Turned on a lathe: points as (radius, height) from bottom to top.
func lathe(_ line: [V2], _ n: Int = 20) -> Shape {
  var s = Shape()
  let ways = (0..<line.count - 1).map { i -> V2 in let d = line[i + 1] - line[i]; return simd_length(d) > 1e-6 ? simd_normalize(V2(d.y, -d.x)) : V2(1, 0) }
  for i in ways.indices {
    let first = UInt32(s.p.count)
    for (end, other) in [(i, i - 1), (i + 1, i + 1)] { // smooth over gentle bends, sharp at corners
      let near = ways.indices.contains(other) && simd_dot(ways[i], ways[other]) > 0.6 ? simd_normalize(ways[i] + ways[other]) : ways[i]
      for k in 0...n { let a = Float(k) / Float(n) * 2 * .pi; s.p.append(V3(sin(a) * line[end].x, line[end].y, cos(a) * line[end].x)); s.n.append(V3(sin(a) * near.x, near.y, cos(a) * near.x)); s.uv.append(V2(Float(k) / Float(n), line[end].y)) }
    }
    let w = UInt32(n + 1)
    for k in 0..<UInt32(n) { let a = first + k; s.i += [a, a + 1, a + w + 1, a, a + w + 1, a + w] }
  }
  return s
}
func rod(_ top: Float, _ bottom: Float, _ h: Float, _ n: Int = 14) -> Shape { lathe([V2(0, -h / 2), V2(bottom, -h / 2), V2(top, h / 2), V2(0, h / 2)], n) }
func ball(_ r: Float, _ n: Int = 16) -> Shape { lathe((0...n / 2).map { let a = Float($0) / Float(n / 2) * .pi; return V2(sin(a) * r, -cos(a) * r) }, n) }
func pill(_ r: Float, _ h: Float, _ n: Int = 14) -> Shape {
  let k = n / 4
  return lathe((0...k).map { let a = Float($0) / Float(k) * .pi / 2; return V2(sin(a) * r, -h / 2 - cos(a) * r) } + (0...k).map { let a = Float($0) / Float(k) * .pi / 2; return V2(cos(a) * r, h / 2 + sin(a) * r) }, n)
}
/// A round bar bent along a line of points: grilles, wires, handles.
func bar(_ line: [V3], _ r: Float, _ n: Int = 6, closed: Bool = false) -> Shape {
  var s = Shape(), side = V3()
  let path = closed ? line + [line[0]] : line
  for k in path.indices {
    let before = k > 0 ? path[k] - path[k - 1] : closed ? path[0] - line[line.count - 1] : path[1] - path[0], after = k < path.count - 1 ? path[k + 1] - path[k] : closed ? path[1] - path[0] : before
    let t = simd_normalize(simd_normalize(before) + simd_normalize(after))
    side = side - t * simd_dot(side, t)
    if simd_length(side) < 0.01 { side = abs(t.y) < 0.9 ? simd_cross(t, V3(0, 1, 0)) : simd_cross(t, V3(1, 0, 0)) }
    side = simd_normalize(side)
    let up = simd_cross(t, side)
    for j in 0...n { let a = Float(j) / Float(n) * 2 * .pi, d = side * cos(a) + up * sin(a); s.p.append(path[k] + d * r); s.n.append(d); s.uv.append(V2(Float(j) / Float(n), Float(k))) }
  }
  let w = UInt32(n + 1)
  for k in 0..<UInt32(path.count - 1) { for j in 0..<UInt32(n) { let a = k * w + j; s.i += [a, a + 1, a + w + 1, a, a + w + 1, a + w] } }
  return s
}
func ring(_ big: Float, _ r: Float, turn: Float = 2 * .pi, _ n: Int = 24) -> Shape {
  let closed = turn > 6.2, pts = (0..<(closed ? n : n + 1)).map { k -> V3 in let a = Float(k) / Float(n) * turn; return V3(cos(a) * big, sin(a) * big, 0) }
  return bar(pts, r, 8, closed: closed)
}
/// Thin cloth through a grid of points, seen from both sides.
func sheet(_ g: [[V3]], thick: Float = 0.004) -> Shape {
  var s = Shape(); let h = g.count, w = g[0].count
  func n(_ j: Int, _ i: Int) -> V3 { simd_normalize(simd_cross(g[j][min(i + 1, w - 1)] - g[j][max(i - 1, 0)], g[min(j + 1, h - 1)][i] - g[max(j - 1, 0)][i])) }
  for side: Float in [1, -1] {
    let f = UInt32(s.p.count), r = UInt32(w)
    for j in 0..<h { for i in 0..<w { s.p.append(g[j][i] + n(j, i) * side * thick / 2); s.n.append(n(j, i) * side); s.uv.append(V2(Float(i), Float(j))) } }
    for j in 0..<UInt32(h - 1) { for i in 0..<r - 1 { let a = f + j * r + i; s.i += side > 0 ? [a, a + 1, a + r + 1, a, a + r + 1, a + r] : [a, a + r + 1, a + 1, a, a + r, a + r + 1] } }
  }
  return s
}
/// A smooth line through a few points, with `n` steps between each two.
func curve(_ p: [V3], _ n: Int) -> [V3] {
  var out: [V3] = []
  for k in 0..<p.count - 1 {
    let a = p[max(k - 1, 0)], b = p[k], c = p[k + 1], d = p[min(k + 2, p.count - 1)]
    let one: V3 = c - a, two: V3 = a * 2 - b * 5 + c * 4 - d, three: V3 = (b - c) * 3 - a + d
    for j in 0..<n { let t = Float(j) / Float(n); out.append(b + (one * t + two * (t * t) + three * (t * t * t)) * 0.5) }
  }
  return out + [p[p.count - 1]]
}
/// A flat outline with thickness. The outline runs anticlockwise and has no dents.
func slab(_ line: [V2], _ depth: Float) -> Shape {
  var s = Shape()
  let z = depth / 2, count = UInt32(line.count)
  for side: Float in [1, -1] { let f = UInt32(s.p.count); for q in line { s.p.append(V3(q.x, q.y, z * side)); s.n.append(V3(0, 0, side)); s.uv.append(q) }; for k in 1..<count - 1 { s.i += side > 0 ? [f, f + k, f + k + 1] : [f, f + k + 1, f + k] } }
  for k in line.indices { let a = line[k], b = line[(k + 1) % line.count]; s = join([s, flat(V3(a.x, a.y, z), V3(0, 0, -depth), V3(b.x - a.x, b.y - a.y, 0))]) }
  return s
}

// ---- Soft bodies: lumps that melt into each other, for people ----

enum Lump { case ball(V3, Float), limb(V3, V3, Float, Float), egg(V3, V3), block(V3, V3, Float), cut(V3, V3) }

struct Clay {
  var folds: Float = 0, fine: Float = 1 // how deep the creases of cloth are, and how close together
  var lumps: [(Lump, Float)] // each with how softly it melts into the rest
  func depth(_ p: V3) -> Float {
    var d: Float = 9
    for (l, k) in lumps {
      switch l {
      case let .ball(c, r): d = melt(d, simd_length(p - c) - r, k)
      case let .limb(a, b, ra, rb): let ab = b - a, t = clamp(simd_dot(p - a, ab) / simd_dot(ab, ab), 0, 1); d = melt(d, simd_length(p - a - ab * t) - mix(ra, rb, t), k)
      case let .egg(c, r): d = melt(d, egg(p - c, r), k)
      case let .block(c, h, r): let q = simd_abs(p - c) - h + r; d = melt(d, simd_length(simd_max(q, V3())) + min(max(q.x, q.y, q.z), 0) - r, k)
      case let .cut(c, r): d = -melt(-d, egg(p - c, r), k)
      }
    }
    if folds == 0 { return d }; let q = p * fine
    return d + folds * (sin(q.y * 78 + 2.1 * sin(q.x * 19 + 1) + q.z * 14) + sin(q.x * 47 + q.y * 31 + 1.7 * sin(q.z * 26))) * 0.5
  }
  private func egg(_ q: V3, _ r: V3) -> Float { let a = simd_length(q / r), b = simd_length(q / (r * r)); return b < 1e-6 ? -min(r.x, r.y, r.z) : a * (a - 1) / b }
  private func melt(_ a: Float, _ b: Float, _ k: Float) -> Float { if k <= 0 { return min(a, b) }; let h = max(k - abs(a - b), 0) / k; return min(a, b) - h * h * k / 4 }

  /// The skin around it, as triangles about `cell` big.
  func mesh(_ low: V3, _ high: V3, _ cell: Float) -> Shape {
    let nx = Int(((high.x - low.x) / cell).rounded(.up)) + 1, ny = Int(((high.y - low.y) / cell).rounded(.up)) + 1, nz = Int(((high.z - low.z) / cell).rounded(.up)) + 1
    var f = [Float](repeating: 0, count: nx * ny * nz)
    f.withUnsafeMutableBufferPointer { b in
      let out = b.baseAddress!
      DispatchQueue.concurrentPerform(iterations: nz) { z in for y in 0..<ny { for x in 0..<nx { (out + (z * ny + y) * nx + x).pointee = depth(low + V3(Float(x), Float(y), Float(z)) * cell) } } }
    }
    var s = Shape(), at = [Int32](repeating: -1, count: f.count)
    let steps = [1, nx, nx * ny]
    for z in 0..<nz - 1 { for y in 0..<ny - 1 { for x in 0..<nx - 1 {
      let o = (z * ny + y) * nx + x
      var sum = V3(), n: Float = 0, inside = 0
      for c in 0..<8 where f[o + (c & 1) + (c >> 1 & 1) * nx + (c >> 2) * nx * ny] < 0 { inside += 1 }
      if inside == 0 || inside == 8 { continue }
      for c in 0..<8 { for k in 0..<3 where c >> k & 1 == 0 {
        let a = f[o + (c & 1) + (c >> 1 & 1) * nx + (c >> 2) * nx * ny], b = f[o + (c & 1) + (c >> 1 & 1) * nx + (c >> 2) * nx * ny + steps[k]]
        if (a < 0) != (b < 0) { var q = V3(Float(c & 1), Float(c >> 1 & 1), Float(c >> 2)); q[k] = a / (a - b); sum += q; n += 1 }
      } }
      let p = low + (V3(Float(x), Float(y), Float(z)) + sum / n) * cell, e: Float = cell * 0.4
      at[o] = Int32(s.p.count); s.p.append(p)
      s.n.append(simd_normalize(V3(depth(p + V3(e, 0, 0)) - depth(p - V3(e, 0, 0)), depth(p + V3(0, e, 0)) - depth(p - V3(0, e, 0)), depth(p + V3(0, 0, e)) - depth(p - V3(0, 0, e)))))
      s.uv.append(V2(p.x, p.y))
    } } }
    for z in 1..<nz - 1 { for y in 1..<ny - 1 { for x in 1..<nx - 1 {
      let o = (z * ny + y) * nx + x
      for k in 0..<3 where (f[o] < 0) != (f[o + steps[k]] < 0) {
        let u = steps[(k + 1) % 3], w = steps[(k + 2) % 3], q = [at[o], at[o - u], at[o - u - w], at[o - w]]
        if q.contains(-1) { continue }
        let t = q.map { UInt32($0) }
        s.i += f[o] < 0 ? [t[0], t[1], t[2], t[0], t[2], t[3]] : [t[0], t[2], t[1], t[0], t[3], t[2]]
      }
    } } }
    return s
  }
}
