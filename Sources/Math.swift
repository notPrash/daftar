import simd

typealias V2 = SIMD2<Float>
typealias V3 = SIMD3<Float>
typealias V4 = SIMD4<Float>
typealias M4 = float4x4
typealias Q = simd_quatf

extension M4 {
  static let one = matrix_identity_float4x4
  static func move(_ v: V3) -> M4 { M4(V4(1, 0, 0, 0), V4(0, 1, 0, 0), V4(0, 0, 1, 0), V4(v, 1)) }
  static func move(_ x: Float, _ y: Float, _ z: Float) -> M4 { move(V3(x, y, z)) }
  static func scale(_ v: V3) -> M4 { M4(diagonal: V4(v, 1)) }
  static func turn(x: Float = 0, y: Float = 0, z: Float = 0) -> M4 {
    M4(Q(angle: y, axis: V3(0, 1, 0)) * Q(angle: x, axis: V3(1, 0, 0)) * Q(angle: z, axis: V3(0, 0, 1)))
  }
  // Far things need no limit, and depth runs from 1 (near) to 0 (far), which keeps it exact at a distance.
  static func lens(fovY: Float, aspect: Float, near: Float) -> M4 {
    let f = 1 / tan(fovY / 2)
    return M4(V4(f / aspect, 0, 0, 0), V4(0, f, 0, 0), V4(0, 0, 0, -1), V4(0, 0, near, 0))
  }
  static func box(left: Float, right: Float, bottom: Float, top: Float, near: Float, far: Float) -> M4 {
    M4(V4(2 / (right - left), 0, 0, 0), V4(0, 2 / (top - bottom), 0, 0), V4(0, 0, 1 / (near - far), 0),
       V4((left + right) / (left - right), (top + bottom) / (bottom - top), near / (near - far), 1))
  }
  static func look(from e: V3, to t: V3, up: V3 = V3(0, 1, 0)) -> M4 {
    let z = simd_normalize(e - t), x = simd_normalize(simd_cross(up, z)), y = simd_cross(z, x)
    return M4(V4(x.x, y.x, z.x, 0), V4(x.y, y.y, z.y, 0), V4(x.z, y.z, z.z, 0), V4(-simd_dot(x, e), -simd_dot(y, e), -simd_dot(z, e), 1))
  }
  func point(_ p: V3) -> V3 { let r = self * V4(p, 1); return r.xyz / r.w }
  func way(_ d: V3) -> V3 { (self * V4(d, 0)).xyz }
  var spot: V3 { columns.3.xyz }
}

extension SIMD4 where Scalar == Float { var xyz: V3 { V3(x, y, z) } }

func clamp<T: Comparable>(_ v: T, _ low: T, _ high: T) -> T { min(max(v, low), high) }
func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
func mix(_ a: V3, _ b: V3, _ t: Float) -> V3 { a + (b - a) * t }
func smooth(_ low: Float, _ high: Float, _ v: Float) -> Float { let t = clamp((v - low) / (high - low), 0, 1); return t * t * (3 - 2 * t) }
/// Moves towards a target by the same amount however many pictures a second there are.
func ease(_ a: Float, _ b: Float, _ rate: Float, _ dt: Float) -> Float { mix(a, b, 1 - exp(-rate * dt)) }
func ease(_ a: V3, _ b: V3, _ rate: Float, _ dt: Float) -> V3 { mix(a, b, 1 - exp(-rate * dt)) }
func ease(_ a: V2, _ b: V2, _ rate: Float, _ dt: Float) -> V2 { a + (b - a) * (1 - exp(-rate * dt)) }
func ease(_ a: Q, _ b: Q, _ rate: Float, _ dt: Float) -> Q { simd_slerp(a, b, 1 - exp(-rate * dt)) }
/// The short way round from one angle to another.
func bend(_ from: Float, _ to: Float) -> Float { atan2(sin(to - from), cos(to - from)) }
func rnd(_ low: Float, _ high: Float) -> Float { Float.random(in: low...high) }
func rnd3(_ r: Float) -> V3 { V3(rnd(-r, r), rnd(-r, r), rnd(-r, r)) }

/// The same numbers every time for the same seed, so a project always looks the same.
struct Dice {
  var s: UInt64
  init(_ text: String) { s = text.utf8.reduce(14695981039346656037) { ($0 ^ UInt64($1)) &* 1099511628211 } }
  mutating func next() -> Float { s = s &* 6364136223846793005 &+ 1442695040888963407; return Float((s >> 33) & 0xffffff) / Float(0x1000000) }
  mutating func pick<T>(_ list: [T]) -> T { list[Int(next() * Float(list.count))] }
  mutating func between(_ a: Float, _ b: Float) -> Float { mix(a, b, next()) }
}
