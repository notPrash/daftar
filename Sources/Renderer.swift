import AppKit
import Metal
import QuartzCore
import simd

// Same layouts as in Shaders.metal.
struct Instance {
  var x, y, z: V4, tint: SIMD4<UInt32>, lamp: V4
  init(_ m: M4, tint: SIMD4<UInt32> = SIMD4(repeating: 0xffff_ffff), lamp: V4 = V4()) {
    let t = m.transpose
    (x, y, z, self.tint, self.lamp) = (t.columns.0, t.columns.1, t.columns.2, tint, lamp)
  }
}
struct Glow {
  var x, y, z, size: Float, color: V4
  init(_ p: V3, _ size: Float, _ color: V3, _ a: Float) { (x, y, z, self.size, self.color) = (p.x, p.y, p.z, size, V4(color, a)) }
}
struct Lamp: Equatable {
  var ax, ay, az: Float, color: UInt32, bx, by, bz, power: Float
  init(_ a: V3, _ b: V3, _ rgb: UInt32, _ power: Float) { (ax, ay, az, color, bx, by, bz, self.power) = (a.x, a.y, a.z, hue(rgb), b.x, b.y, b.z, power) }
}
struct Frame {
  var view = M4.one, back = M4.one, sunMap = M4.one, eye = V4(), sun = V4(), sunColor = V4(), skyTop = V4(), skyLow = V4(), ground = V4()
  var low = V4(), size = V4(), floorBox = V4(), screen = V4(), wind = V4()
}

/// What stands still. `cuts` marks where a new part of the building begins, so parts out of sight can be left out.
struct Room {
  var solid = Mesh(), floor = Mesh(), glass = Mesh(), wet = Mesh(), lamps: [Lamp] = [], low = V3(), high = V3(), cuts: [Int] = []
  mutating func cut() { cuts.append(solid.i.count) }
}

/// What moves, filled in again for every picture; the lists keep their memory. `rough` is the same in simpler shapes, for shadows and for what the floor mirrors.
final class Scene {
  var eye = V3(), aim = Q(angle: 0, axis: V3(0, 1, 0)), fov: Float = 1.15, shift: Float = 0, seconds: Float = 0, wind: Float = 0, rain: Float = 0
  var things: [[Instance]], rough: [[Instance]], glows: [Glow] = [], shades: [Glow] = [], rims: [(Int, Instance)] = []
  init(parts: Int) { things = Array(repeating: [], count: parts); rough = things }
  func empty() {
    for k in things.indices { things[k].removeAll(keepingCapacity: true); rough[k].removeAll(keepingCapacity: true) }
    glows.removeAll(keepingCapacity: true); shades.removeAll(keepingCapacity: true); rims.removeAll(keepingCapacity: true)
  }
  func view(_ aspect: Float) -> M4 { Scene.view(Pose(at: eye, fov: fov, shift: shift), aim, aspect) }
  static func view(_ p: Pose, _ aim: Q, _ aspect: Float) -> M4 {
    var lens = M4.lens(fovY: p.fov, aspect: aspect, near: 0.03); lens.columns.2.x += p.shift
    return lens * M4(aim.inverse) * .move(-p.at)
  }
}

/// Whether a box can be in the picture. Depth runs from 1 (near) to 0 (infinitely far), so only the four sides and "behind you" count.
struct Sight {
  let view: M4
  func box(_ low: V3, _ high: V3) -> Bool {
    var out = SIMD4<Int32>(repeating: 0), behind = 0
    for k in 0..<8 {
      let c = view * V4(k & 1 == 0 ? low.x : high.x, k & 2 == 0 ? low.y : high.y, k & 4 == 0 ? low.z : high.z, 1)
      if c.w < 0.01 { behind += 1 }
      out &+= SIMD4(c.x < -c.w ? 1 : 0, c.x > c.w ? 1 : 0, c.y < -c.w ? 1 : 0, c.y > c.w ? 1 : 0)
    }
    return behind < 8 && out.max() < 8
  }
  func ball(_ p: V3, _ r: Float) -> Bool { box(p - r, p + r) }
}

private func mixed(_ a: V4, _ b: V4, _ t: Float) -> V4 { a + (b - a) * t }

/// Everything that depends on how many rows of desks there are: the room, its pictures and its stored light.
/// Built aside on any thread, then shown in one go, so a growing office never holds up the picture.
final class Stage {
  private(set) var place: Place; let pictures: Pictures, surfaces: Surfaces, code: Pictures.Spot, badge: Pictures.Spot
  fileprivate struct Baked { var still: MTLBuffer, floor: MTLTexture, air: [MTLTexture] }
  fileprivate struct Region { var first, count: Int, low, high: V3 }
  fileprivate let stillV, stillI, glassV, glassI, wetV, wetI: MTLBuffer, solidCount, floorFirst, floorCount, glassCount, wetCount: Int, rays: MTLAccelerationStructure, regions: [Region]
  fileprivate var shown: Baked, next: Baked, spareAir: [MTLTexture], light = Light(hour: 12, day: 100)
  private unowned let r: Renderer
  private var room: Room { place.room }
  private(set) var isBaking = false; private var round = 0 // which light is being worked out; an older one stops
  var isDay: Bool { light.isDay }

  init(_ r: Renderer, rows: Int) {
    self.r = r; pictures = Pictures(r.device, pages: 9 + (rows * 6 + 11) / (rows > 16 ? 48 : rows > 7 ? 27 : 12)); surfaces = Surfaces(pictures)
    code = pictures.spot(320, 200) { codeScreen($0, $1) }; badge = pictures.spot(96, 140) { badgePicture($0, $1) } // the same order every time, because the people's shapes remember where these are
    place = Place(rows: rows, pictures, surfaces); let room = place.room
    var all = room.solid; solidCount = all.i.count; floorFirst = all.i.count; all.add(room.floor, .one); (floorCount, glassCount, wetCount) = (room.floor.i.count, room.glass.i.count, room.wet.i.count)
    (stillV, stillI, glassV, glassI, wetV, wetI) = (r.upload(all.v), r.upload(all.i), r.upload(room.glass.v), r.upload(room.glass.i), r.upload(room.wet.v), r.upload(room.wet.i))
    regions = zip([0] + room.cuts, room.cuts + [room.solid.i.count]).compactMap { a, b in
      if a == b { return nil }; var low = V3(repeating: 1e9), high = -low
      for i in room.solid.i[a..<b] { let v = room.solid.v[Int(i)], p = V3(v.x, v.y, v.z); low = simd_min(low, p); high = simd_max(high, p) }
      return Region(first: a, count: b - a, low: low, high: high)
    }
    let g = MTLAccelerationStructureTriangleGeometryDescriptor(); (g.vertexBuffer, g.vertexStride, g.vertexFormat, g.indexBuffer, g.indexType, g.triangleCount) = (stillV, 32, .float3, stillI, .uint32, all.i.count / 3)
    let q = MTLPrimitiveAccelerationStructureDescriptor(); q.geometryDescriptors = [g]
    let s = r.device.accelerationStructureSizes(descriptor: q), loose = r.device.makeAccelerationStructure(size: s.accelerationStructureSize)!, small = r.device.makeBuffer(length: 8)!
    let cb = r.aside.makeCommandBuffer()!, e = cb.makeAccelerationStructureCommandEncoder()!
    e.build(accelerationStructure: loose, descriptor: q, scratchBuffer: r.device.makeBuffer(length: max(16, s.buildScratchBufferSize), options: .storageModePrivate)!, scratchBufferOffset: 0); e.writeCompactedSize(accelerationStructure: loose, buffer: small, offset: 0); e.endEncoding(); cb.commit(); cb.waitUntilCompleted()
    rays = r.device.makeAccelerationStructure(size: Int(small.contents().load(as: UInt32.self)))!; let cb2 = r.aside.makeCommandBuffer()!, e2 = cb2.makeAccelerationStructureCommandEncoder()!; e2.copyAndCompact(sourceAccelerationStructure: loose, destinationAccelerationStructure: rays); e2.endEncoding(); cb2.commit(); cb2.waitUntilCompleted()
    let air = Self.airSize(room), still = stillV.length / 32 * 8
    func fresh() -> Baked { Baked(still: r.device.makeBuffer(length: max(16, still), options: .storageModePrivate)!, floor: Self.floorMap(r.device, room), air: Self.airMaps(r.device, air)) }
    (shown, next, spareAir) = (fresh(), fresh(), Self.airMaps(r.device, air)); place.dropShapes() // the graphics chip has them now
  }
  /// For the checks: what is kept, in MB.
  var sizes: String { func mb(_ n: Int) -> String { String(format: "%.0f", Double(n) / 1_048_576) }; return "\(stillV.length / 32) points \(mb(stillV.length)), light \(mb(shown.still.length * 2)), corners \(mb(stillI.length)), rays \(mb(rays.size)), pictures \(mb(pictures.texture.allocatedSize)) on \(pictures.used) of \(pictures.count) pages, air \(mb(shown.air.reduce(0) { $0 + $1.allocatedSize } * 3))" }
  private static let lights = DispatchQueue(label: "light", qos: .utility)
  private static func airSize(_ r: Room) -> MTLSize { let s = r.high - r.low; return MTLSize(width: Int(s.x / 0.55), height: Int(s.y / 0.5), depth: Int(s.z / 0.55)) }
  private static func airMaps(_ d: MTLDevice, _ s: MTLSize) -> [MTLTexture] {
    (0..<3).map { _ in let q = MTLTextureDescriptor(); q.textureType = .type3D; q.pixelFormat = .rgba16Float; (q.width, q.height, q.depth) = (s.width, s.height, s.depth); q.usage = [.shaderRead, .shaderWrite]; q.storageMode = .private; return d.makeTexture(descriptor: q)! }
  }
  private static func floorMap(_ d: MTLDevice, _ r: Room) -> MTLTexture {
    let s = r.high - r.low, q = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: Int(s.x / 0.06), height: Int(s.z / 0.06), mipmapped: false); q.usage = [.shaderRead, .shaderWrite]; q.storageMode = .private; return d.makeTexture(descriptor: q)!
  }

  // ---- Light ----

  fileprivate func frame(_ l: Light) -> Frame {
    var f = Frame(); let s = room.high - room.low
    f.sun = V4(l.sun, l.isDay ? 1 : 0); f.sunColor = V4(l.sunColor, 0); f.skyTop = V4(l.skyTop, l.stars); f.skyLow = V4(l.skyLow, 0); f.ground = V4(l.ground, 0)
    f.low = V4(room.low, 0); f.size = V4(s, 0); f.floorBox = V4(room.low.x, room.low.z, 1 / s.x, 1 / s.z)
    // The sun's view of the building, just big enough to hold it.
    let mid = (room.low + room.high) / 2, look = M4.look(from: mid + l.sun * 60, to: mid, up: abs(l.sun.y) > 0.98 ? V3(0, 0, 1) : V3(0, 1, 0))
    var a = V3(repeating: 1e9), b = V3(repeating: -1e9)
    for k in 0..<8 { let p = look.point(V3(k & 1 == 0 ? room.low.x - 1 : room.high.x + 1, k & 2 == 0 ? 0 : room.high.y + 0.4, k & 4 == 0 ? room.low.z - 1 : room.high.z + 1)); a = simd_min(a, p); b = simd_max(b, p) }
    f.sunMap = .box(left: a.x, right: b.x, bottom: a.y, top: b.y, near: -b.z - 30, far: -a.z + 2) * look
    return f
  }
  /// Works out the light again. With `atOnce` it waits for the result; otherwise it happens in the background, in short portions, while you are not moving.
  /// Measured: all of it takes 0.2 s in one go. In tiny pieces, one per picture, it doubled the load for 16 s, because every piece has a price of its own.
  func bake(_ l: Light, _ lamps: [Lamp], atOnce: Bool) {
    var f = frame(l); let lampBuf = r.upload(lamps), s = Self.airSize(room), stillCount = stillV.length / 32
    var job = [UInt32](repeating: 0, count: 8); job[1] = UInt32(lamps.count); (job[4], job[5], job[6]) = (UInt32(s.width), UInt32(s.height), UInt32(s.depth))
    let averages = pictures.averages, a = next.air, b = spareAir, still = next.still, floor = next.floor
    var steps: [(MTLCommandBuffer) -> Void] = []
    func run(_ name: String, _ grid: MTLSize, first: Int = 0, rays: Int, turn: Int = 0, _ more: @escaping (MTLComputeCommandEncoder) -> Void) {
      steps.append { [unowned self] cb in
        let e = cb.makeComputeCommandEncoder()!
        e.setComputePipelineState(r.jobs[name]!); e.setAccelerationStructure(self.rays, bufferIndex: 0); e.setBuffer(stillV, offset: 0, index: 1); e.setBuffer(stillI, offset: 0, index: 2); e.setBytes(&f, length: MemoryLayout<Frame>.stride, index: 3)
        var j = job; (j[0], j[2], j[3]) = (UInt32(first), UInt32(rays), UInt32(turn))
        var bytes = j.withUnsafeBytes { Array($0) }; averages.withUnsafeBytes { bytes += Array($0) }
        e.setBytes(bytes, length: bytes.count, index: 4); e.setBuffer(lampBuf, offset: 0, index: 5); more(e)
        e.dispatchThreads(grid, threadsPerThreadgroup: grid.depth > 1 ? MTLSize(width: 4, height: 4, depth: 4) : grid.height > 1 ? MTLSize(width: 8, height: 8, depth: 1) : MTLSize(width: 64, height: 1, depth: 1)); e.endEncoding()
      }
    }
    for bounce in 0..<4 { // each round adds one more bounce
      let rays = bounce == 3 ? 320 : 128, thick = max(2, bounce == 3 ? 12 : 30)
      for z in stride(from: 0, to: s.depth, by: thick) { run("bakeAir", MTLSize(width: s.width, height: s.height, depth: min(thick, s.depth - z)), first: z, rays: rays, turn: bounce) { e in for k in 0..<3 { e.setTexture(bounce == 0 ? nil : a[k], index: k); e.setTexture(b[k], index: k + 3) } } }
      run("fillAir", s, rays: 0) { e in for k in 0..<3 { e.setTexture(b[k], index: k); e.setTexture(a[k], index: k + 3) } }
    }
    let chunk = 8_000, rows = 24
    for first in stride(from: 0, to: stillCount, by: chunk) { run("bakeStill", MTLSize(width: min(chunk, stillCount - first), height: 1, depth: 1), first: first, rays: 128) { e in for k in 0..<3 { e.setTexture(a[k], index: k) }; e.setBuffer(still, offset: 0, index: 6) } }
    for first in stride(from: 0, to: floor.height, by: rows) { run("bakeFloor", MTLSize(width: floor.width, height: min(rows, floor.height - first), depth: 1), first: first, rays: 96) { e in for k in 0..<3 { e.setTexture(a[k], index: k) }; e.setTexture(floor, index: 3) } }
    func one(_ s: (MTLCommandBuffer) -> Void) { let cb = r.aside.makeCommandBuffer()!; s(cb); cb.commit(); cb.waitUntilCompleted() }
    round += 1; let mine = round; if atOnce { Self.lights.sync { steps.forEach(one) }; swap(&shown, &next); light = l; isBaking = false; return }
    isBaking = true; Self.lights.async { [weak self] in
      let began = Date(); for s in steps { while let q = self, q.round == mine, q.r.busy, Date().timeIntervalSince(began) < 90 { usleep(25_000) }; guard let q = self, q.round == mine else { return }; one(s); usleep(9_000) }
      DispatchQueue.main.async { guard let q = self, q.round == mine else { return }; swap(&q.shown, &q.next); q.light = l; q.isBaking = false } }
  }
}

final class Renderer {
  let device: MTLDevice, queue: MTLCommandQueue, aside: MTLCommandQueue // aside: work nobody waits for
  var stage: Stage! // what is on show
  var pictures: Pictures { stage.pictures }
  private let lib: MTLLibrary, turns = DispatchSemaphore(value: 3)
  private var draws: [String: MTLRenderPipelineState] = [:]; fileprivate var jobs: [String: MTLComputePipelineState] = [:]
  private let nearer: MTLDepthStencilState, behind: MTLDepthStencilState, over: MTLDepthStencilState, forSun: MTLDepthStencilState

  struct Part { var first, count: Int, radius: Float }
  private(set) var parts: [Part] = []
  private var movable = Mesh(), movV: MTLBuffer!, movI: MTLBuffer!
  private var spare: [[String: MTLBuffer]] = [[:], [:], [:]], turn = 0
  private var color4: MTLTexture!, depth4: MTLTexture!, mirror: MTLTexture!, mirrorDepth: MTLTexture!, sunMap: MTLTexture!, plainMirror: MTLTexture, size = SIMD2(0, 0)
  private(set) var gpuTime = 0.0, commands = 0 // seconds and draw commands of the last picture
  /// The floor's mirror is the first thing to go when the Mac has to save power.
  var mirrors = true
  /// True while you are moving or something needs every picture: work that can wait, waits.
  var busy = false

  /// The drawing code: inside the app, or next to the program when it is tested without one.
  static let source = (try? String(contentsOf: Bundle.main.url(forResource: "Shaders", withExtension: "metal") ?? URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("Shaders.metal"), encoding: .utf8)) ?? ""
  init(shaders: String) throws {
    device = MTLCreateSystemDefaultDevice()!; queue = device.makeCommandQueue()!; aside = device.makeCommandQueue()!; lib = try device.makeLibrary(source: shaders, options: nil); let d = device
    func depth(_ f: MTLCompareFunction, _ write: Bool) -> MTLDepthStencilState { let q = MTLDepthStencilDescriptor(); q.depthCompareFunction = f; q.isDepthWriteEnabled = write; return d.makeDepthStencilState(descriptor: q)! }
    (nearer, behind, over, forSun) = (depth(.greater, true), depth(.greaterEqual, false), depth(.greater, false), depth(.lessEqual, true))
    let q1 = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: 1, height: 1, mipmapped: false); q1.usage = .shaderRead; plainMirror = d.makeTexture(descriptor: q1)!
    let grey: [Float16] = [0.55, 0.53, 0.48, 1]; plainMirror.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: grey, bytesPerRow: 8)
    func pipe(_ name: String, _ v: String, _ f: String?, mirrored: Bool = false, blend: (MTLBlendFactor, MTLBlendFactor)? = nil, shadow: Bool = false) throws {
      let q = MTLRenderPipelineDescriptor(), k = MTLFunctionConstantValues(); var m = mirrored; k.setConstantValue(&m, type: .bool, index: 0)
      q.vertexFunction = try lib.makeFunction(name: v, constantValues: k); if let f { q.fragmentFunction = try lib.makeFunction(name: f, constantValues: k) }
      q.depthAttachmentPixelFormat = .depth32Float
      if !shadow {
        q.rasterSampleCount = mirrored ? 1 : 4; let c = q.colorAttachments[0]!; c.pixelFormat = mirrored ? .rg11b10Float : .bgra8Unorm_srgb
        if let blend { c.isBlendingEnabled = true; (c.sourceRGBBlendFactor, c.destinationRGBBlendFactor, c.sourceAlphaBlendFactor, c.destinationAlphaBlendFactor) = (blend.0, blend.1, .zero, .one) }
      }
      draws[name] = try device.makeRenderPipelineState(descriptor: q)
    }
    for m in [false, true] { let t = m ? "~" : ""; try pipe("still" + t, "still", "solid", mirrored: m); try pipe("moving" + t, "moving", "solid", mirrored: m); try pipe("sky" + t, "everywhere", "heaven", mirrored: m) }
    try pipe("stone", "still", "stone"); try pipe("glass", "glassy", "glass", blend: (.one, .oneMinusSourceAlpha)); try pipe("wet", "glassy", "wet", blend: (.one, .oneMinusSourceAlpha))
    try pipe("halo", "halo", "disc", blend: (.one, .one)); try pipe("shade", "shade", "dark", blend: (.zero, .oneMinusSourceAlpha)); try pipe("rim", "rim", "rimColor")
    try pipe("stillSun", "stillSun", nil, shadow: true); try pipe("movingSun", "movingSun", nil, shadow: true)
    for n in ["bakeAir", "fillAir", "bakeStill", "bakeFloor"] { jobs[n] = try device.makeComputePipelineState(function: lib.makeFunction(name: n)!) }
    let q = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: 2048, height: 2048, mipmapped: false); q.usage = [.renderTarget, .shaderRead]; q.storageMode = .private; sunMap = device.makeTexture(descriptor: q)
  }

  // ---- Things ----

  func part(_ m: Mesh) -> Int { parts.append(Part(first: movable.i.count, count: m.i.count, radius: m.reach)); movable.add(m, .one); movV = nil; return parts.count - 1 }
  /// For the checks, in MB.
  var sizes: String { func mb(_ n: Int) -> String { String(format: "%.0f", Double(n) / 1_048_576) }; return "\(parts.count) movable parts \(movV.length / 32) points \(mb(movV.length + movI.length)), per picture \(mb(spare.reduce(0) { $0 + $1.values.reduce(0) { $0 + $1.length } })), screen \(mb(color4.allocatedSize + depth4.allocatedSize)), mirror \(mb(mirror.allocatedSize + mirrorDepth.allocatedSize)), sun \(mb(sunMap.allocatedSize)), all \(mb(device.currentAllocatedSize))" }
  /// Sends all movable shapes to the graphics chip, once, before the first picture.
  func ready() { (movV, movI) = (upload(movable.v), upload(movable.i)); movable = Mesh() }
  fileprivate func upload<T>(_ a: [T]) -> MTLBuffer { a.isEmpty ? device.makeBuffer(length: 16)! : a.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: $0.count, options: .storageModeShared)! } }

  // ---- One picture ----

  private func resize(_ w: Int, _ h: Int) {
    guard size != SIMD2(w, h) else { return }; size = SIMD2(w, h)
    func tex(_ f: MTLPixelFormat, _ w: Int, _ h: Int, samples: Int = 1, keep: Bool) -> MTLTexture {
      let q = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: max(1, w), height: max(1, h), mipmapped: false); q.usage = keep ? [.renderTarget, .shaderRead] : .renderTarget
      if samples > 1 { q.textureType = .type2DMultisample; q.sampleCount = samples }; q.storageMode = keep ? .private : .memoryless; return device.makeTexture(descriptor: q)!
    }
    color4 = tex(.bgra8Unorm_srgb, w, h, samples: 4, keep: false); depth4 = tex(.depth32Float, w, h, samples: 4, keep: false)
    mirror = tex(.rg11b10Float, w / 3, h / 3, keep: true); mirrorDepth = tex(.depth32Float, w / 3, h / 3, keep: false)
  }
  /// Memory for this picture's lists, used again three pictures later.
  private func memory(_ name: String, _ need: Int) -> MTLBuffer {
    if (spare[turn][name]?.length ?? -1) < need { spare[turn][name] = device.makeBuffer(length: max(256, need * 3 / 2), options: .storageModeShared) }; return spare[turn][name]!
  }
  private func bytes<T>(_ a: [T], _ name: String) -> MTLBuffer { let b = memory(name, a.count * MemoryLayout<T>.stride); a.withUnsafeBytes { if $0.count > 0 { b.contents().copyMemory(from: $0.baseAddress!, byteCount: $0.count) } }; return b }

  func draw(_ s: Scene, on out: MTLTexture, then: ((MTLCommandBuffer) -> Void)? = nil) {
    turns.wait(); turn = (turn + 1) % 3; if movV == nil { ready() }; resize(out.width, out.height)
    let cb = queue.makeCommandBuffer()!, t = stage!, light = t.light; t.pictures.refresh(cb)
    var f = t.frame(light); f.view = s.view(Float(out.width) / Float(out.height)); f.back = f.view.inverse; f.eye = V4(s.eye, s.seconds); f.screen = V4(Float(out.width), Float(out.height), light.exposure, light.haze); f.wind = V4(s.wind, s.rain, 0, 0)
    if s.rain > 0.01 { let q = s.rain * 0.92; f.sunColor *= 1 - q; f.skyTop = mixed(f.skyTop, V4(0.2, 0.22, 0.25, f.skyTop.w), light.isDay ? q : 0); f.skyLow = mixed(f.skyLow, V4(0.36, 0.38, 0.4, 0), light.isDay ? q : 0); f.ground *= 1 - 0.5 * q; f.screen.w += 0.004 * s.rain } // grey, and the far end of the street fades
    var m = f; m.view = f.view * .scale(V3(1, -1, 1)); m.back = m.view.inverse; m.eye.y = -m.eye.y

    // All moving things in one piece of memory: the fine shapes, the rough ones, the outlines.
    typealias Run = (part: Part, first: Int, count: Int); var runs: [Run] = [], simple: [Run] = [], n = 0
    let total = s.things.reduce(0) { $0 + $1.count } + s.rough.reduce(0) { $0 + $1.count } + s.rims.count, inst = memory("things", total * MemoryLayout<Instance>.stride), to = inst.contents().bindMemory(to: Instance.self, capacity: max(1, total))
    func put(_ lists: [[Instance]], _ runs: inout [Run]) { for (k, a) in lists.enumerated() where !a.isEmpty { a.withUnsafeBufferPointer { (to + n).update(from: $0.baseAddress!, count: a.count) }; runs.append((parts[k], n, a.count)); n += a.count } }
    put(s.things, &runs); put(s.rough, &simple); let rimFirst = n; for r in s.rims { to[n] = r.1; n += 1 }
    let glows = bytes(s.glows, "glows"), shades = bytes(s.shades, "shades"); var count = 0

    func moving(_ e: MTLRenderCommandEncoder, _ runs: [Run]) {
      e.setVertexBuffer(movV, offset: 0, index: 0); e.setVertexBuffer(inst, offset: 0, index: 3); count += runs.count
      for r in runs { e.drawIndexedPrimitives(type: .triangle, indexCount: r.part.count, indexType: .uint32, indexBuffer: movI, indexBufferOffset: r.part.first * 4, instanceCount: r.count, baseVertex: 0, baseInstance: r.first) }
    }
    func still(_ e: MTLRenderCommandEncoder, _ view: M4?) { // only the parts of the building in sight, neighbours drawn together
      e.setVertexBuffer(t.stillV, offset: 0, index: 0); var first = 0, length = 0; let sight = view.map { Sight(view: $0) }
      func flush() { if length > 0 { count += 1; e.drawIndexedPrimitives(type: .triangle, indexCount: length, indexType: .uint32, indexBuffer: t.stillI, indexBufferOffset: first * 4) } }
      for r in t.regions where sight?.box(r.low, r.high) ?? true { if r.first == first + length && length > 0 { length += r.count } else { flush(); (first, length) = (r.first, r.count) } }; flush()
    }
    func bind(_ e: MTLRenderCommandEncoder, _ f: inout Frame) {
      e.setVertexBytes(&f, length: MemoryLayout<Frame>.stride, index: 1); e.setFragmentBytes(&f, length: MemoryLayout<Frame>.stride, index: 1); e.setVertexBuffer(t.shown.still, offset: 0, index: 2)
      for k in 0..<3 { e.setVertexTexture(t.shown.air[k], index: k); e.setFragmentTexture(t.shown.air[k], index: k) }
      e.setFragmentTexture(t.pictures.texture, index: 3); e.setFragmentTexture(sunMap, index: 4); e.setCullMode(.back)
    }

    if light.isDay {
      let q = MTLRenderPassDescriptor(); q.depthAttachment.texture = sunMap; q.depthAttachment.loadAction = .clear; q.depthAttachment.storeAction = .store; q.depthAttachment.clearDepth = 1
      let e = cb.makeRenderCommandEncoder(descriptor: q)!; e.setDepthStencilState(forSun); e.setVertexBytes(&f, length: MemoryLayout<Frame>.stride, index: 1); e.setDepthBias(2, slopeScale: 2, clamp: 0.01)
      e.setFrontFacing(.counterClockwise); e.setRenderPipelineState(draws["stillSun"]!); still(e, nil); e.setRenderPipelineState(draws["movingSun"]!); moving(e, simple); e.endEncoding()
    }
    if mirrors { // the room upside down, for the shine of the floor
      let q = MTLRenderPassDescriptor(); q.colorAttachments[0].texture = mirror; q.colorAttachments[0].loadAction = .dontCare; q.colorAttachments[0].storeAction = .store; q.depthAttachment.texture = mirrorDepth; q.depthAttachment.loadAction = .clear; q.depthAttachment.storeAction = .dontCare; q.depthAttachment.clearDepth = 0
      let e = cb.makeRenderCommandEncoder(descriptor: q)!; bind(e, &m); e.setFrontFacing(.clockwise); e.setDepthStencilState(nearer)
      e.setRenderPipelineState(draws["still~"]!); still(e, m.view); e.setRenderPipelineState(draws["moving~"]!); moving(e, simple)
      e.setDepthStencilState(behind); e.setCullMode(.none); e.setRenderPipelineState(draws["sky~"]!); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
    }
    let q = MTLRenderPassDescriptor(); q.colorAttachments[0].texture = color4; q.colorAttachments[0].resolveTexture = out; q.colorAttachments[0].loadAction = .dontCare; q.colorAttachments[0].storeAction = .multisampleResolve
    q.depthAttachment.texture = depth4; q.depthAttachment.loadAction = .clear; q.depthAttachment.storeAction = .dontCare; q.depthAttachment.clearDepth = 0
    let e = cb.makeRenderCommandEncoder(descriptor: q)!; bind(e, &f); e.setFrontFacing(.counterClockwise); e.setDepthStencilState(nearer)
    e.setRenderPipelineState(draws["moving"]!); moving(e, runs); e.setRenderPipelineState(draws["still"]!); still(e, f.view)
    e.setFragmentTexture(t.shown.floor, index: 5); e.setFragmentTexture(mirrors ? mirror : plainMirror, index: 6); e.setRenderPipelineState(draws["stone"]!); e.setVertexBuffer(t.stillV, offset: 0, index: 0)
    e.drawIndexedPrimitives(type: .triangle, indexCount: t.floorCount, indexType: .uint32, indexBuffer: t.stillI, indexBufferOffset: t.floorFirst * 4)
    if !s.rims.isEmpty { // drawn inside out, so only the edge around them shows
      var c = V4(1, 0.72, 0.16, 1); e.setCullMode(.front); e.setRenderPipelineState(draws["rim"]!); e.setFragmentBytes(&c, length: 16, index: 0); e.setVertexBuffer(movV, offset: 0, index: 0); e.setVertexBuffer(inst, offset: 0, index: 3)
      for (k, r) in s.rims.enumerated() { let p = parts[r.0]; e.drawIndexedPrimitives(type: .triangle, indexCount: p.count, indexType: .uint32, indexBuffer: movI, indexBufferOffset: p.first * 4, instanceCount: 1, baseVertex: 0, baseInstance: rimFirst + k) }
    }
    e.setCullMode(.none); e.setDepthStencilState(behind); e.setRenderPipelineState(draws["sky"]!); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.setDepthStencilState(over)
    if !s.shades.isEmpty { e.setRenderPipelineState(draws["shade"]!); e.setVertexBuffer(shades, offset: 0, index: 3); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: s.shades.count) }
    let wet = t.wetCount; if wet > 0 && s.rain > 0.02 { e.setRenderPipelineState(draws["wet"]!); e.setVertexBuffer(t.wetV, offset: 0, index: 0); e.drawIndexedPrimitives(type: .triangle, indexCount: wet, indexType: .uint32, indexBuffer: t.wetI, indexBufferOffset: 0) }
    let glass = t.glassCount; if glass > 0 { e.setRenderPipelineState(draws["glass"]!); e.setVertexBuffer(t.glassV, offset: 0, index: 0); e.drawIndexedPrimitives(type: .triangle, indexCount: glass, indexType: .uint32, indexBuffer: t.glassI, indexBufferOffset: 0) }
    if !s.glows.isEmpty { e.setRenderPipelineState(draws["halo"]!); e.setVertexBuffer(glows, offset: 0, index: 3); e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: s.glows.count) }
    e.endEncoding(); then?(cb); commands = count + s.rims.count + 5
    cb.addCompletedHandler { [turns, weak self] c in let t = c.gpuEndTime - c.gpuStartTime; turns.signal(); DispatchQueue.main.async { self?.gpuTime = t } }; cb.commit()
  }

  /// A picture as a file, without a window. For checks.
  func photo(_ s: Scene, _ w: Int, _ h: Int) -> (CGImage, Double) {
    let q = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: w, height: h, mipmapped: false); q.usage = .renderTarget; q.storageMode = .shared
    let t = device.makeTexture(descriptor: q)!; var done: MTLCommandBuffer!; draw(s, on: t) { done = $0 }; done.waitUntilCompleted()
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    t.getBytes(c.data!, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0); return (c.makeImage()!, done.gpuEndTime - done.gpuStartTime)
  }
}
