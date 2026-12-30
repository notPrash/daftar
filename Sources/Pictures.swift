import AppKit
import CoreText
import Metal
import simd

/// Everything painted: floor tiles, wood, signs, the calendar. Kept as a stack of square pictures the graphics chip reads.
final class Pictures {
  static let side = 1024; let count: Int // pages
  let texture: MTLTexture
  private(set) var averages = [V4](repeating: V4(1, 1, 1, 1), count: 24) // average colour per layer, for traced light
  private var pages: [CGContext?]; private(set) var used = 0; private var dirty: [Int: CGRect] = [:], signs = Set<Int>(), row = (page: -1, x: 0, y: 0, tall: 0)

  init(_ device: MTLDevice, pages n: Int) {
    count = n; pages = Array(repeating: nil, count: n); let q = MTLTextureDescriptor(); q.textureType = .type2DArray; q.pixelFormat = .rgba8Unorm_srgb; (q.width, q.height, q.arrayLength) = (Self.side, Self.side, n); q.mipmapLevelCount = 9; q.usage = [.shaderRead, .renderTarget]; q.storageMode = .shared
    texture = device.makeTexture(descriptor: q)!
  }
  /// A whole page, for surfaces that repeat. Returns the layer number to put on an Ink.
  func page(_ paint: (CGContext, CGFloat) -> Void) -> Int {
    let k = min(used, count - 1); used += 1 // the checks make sure that there are enough
    let c = CGContext(data: nil, width: Self.side, height: Self.side, bitsPerComponent: 8, bytesPerRow: Self.side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(.white); c.fill(CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
    paint(c, CGFloat(Self.side)); pages[k] = c; dirty[k] = CGRect(x: 0, y: 0, width: Self.side, height: Self.side); averages[k + 1] = Self.average(c)
    return k + 1
  }
  /// A small part of a page, for one sign. `paint` can be run again later with `repaint`.
  struct Spot { var layer: Int, rect: CGRect
    /// For a flat piece measured in metres from its lower left corner.
    func ink(_ w: Float, _ h: Float, _ rgb: UInt32 = 0xffffff, gloss: Float = 0, glow: Float = 0, dims: Bool = false) -> Ink {
      let s = Float(Pictures.side)
      return Ink(rgb, gloss: gloss, glow: glow, layer: layer, dims: dims, map: V4(Float(rect.width) / s / w, -Float(rect.height) / s / h, Float(rect.minX) / s, 1 - Float(rect.minY) / s))
    }
  }
  func spot(_ w: Int, _ h: Int, _ paint: (CGContext, CGRect) -> Void) -> Spot {
    if row.page < 0 || (row.x + w > Self.side && row.y + row.tall + h > Self.side) { row = (page({ _, _ in }) - 1, 0, 0, 0) }
    if row.x + w > Self.side { row.y += row.tall; row.x = 0; row.tall = 0 }
    if row.y + h > Self.side { row = (page({ _, _ in }) - 1, 0, 0, 0) }
    signs.insert(row.page); let r = CGRect(x: row.x, y: row.y, width: w, height: h); row.x += w; row.tall = max(row.tall, h)
    let s = Spot(layer: row.page + 1, rect: r); repaint(s, paint); return s
  }
  func repaint(_ s: Spot, _ paint: (CGContext, CGRect) -> Void) {
    guard let c = pages[s.layer - 1] else { return }
    c.saveGState(); c.clip(to: s.rect); c.translateBy(x: s.rect.minX, y: s.rect.minY); paint(c, CGRect(origin: .zero, size: s.rect.size)); c.restoreGState(); dirty[s.layer - 1] = dirty[s.layer - 1]?.union(s.rect) ?? s.rect
  }
  /// The same, but the slow painting happens elsewhere and only the finished picture is put in place here.
  func repaintSoon(_ s: Spot, _ paint: @escaping (CGContext, CGRect) -> Void) {
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let r = CGRect(origin: .zero, size: s.rect.size); guard let c = CGContext(data: nil, width: Int(r.width), height: Int(r.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
      paint(c, r); let i = c.makeImage(); DispatchQueue.main.async { if let i { self?.repaint(s) { $0.draw(i, in: $1) } } }
    }
  }
  private static func average(_ c: CGContext) -> V4 { // for light that bounces off it
    let n = 8, d = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: c.colorSpace!, bitmapInfo: c.bitmapInfo.rawValue)!; d.interpolationQuality = .medium; d.draw(c.makeImage()!, in: CGRect(x: 0, y: 0, width: n, height: n))
    let p = d.data!.bindMemory(to: UInt8.self, capacity: n * n * 4); var sum = V3(); func light(_ v: UInt8) -> Float { pow(Float(v) / 255, 2.2) }
    for i in 0..<n * n { sum += V3(light(p[i * 4]), light(p[i * 4 + 1]), light(p[i * 4 + 2])) }; return V4(sum / Float(n * n), 1)
  }
  /// Sends only what was painted since the last time; the graphics chip makes the smaller versions itself.
  func refresh(_ cb: MTLCommandBuffer) {
    if dirty.isEmpty { return }; let e = cb.makeBlitCommandEncoder()!
    for (k, r) in dirty {
      guard let c = pages[k] else { continue }; let x = max(0, Int(r.minX)), y = max(0, Self.side - Int(r.maxY.rounded(.up))), w = min(Self.side - x, Int(r.width.rounded(.up))), h = min(Self.side - y, Int(r.height.rounded(.up)))
      texture.replace(region: MTLRegionMake2D(x, y, w, h), mipmapLevel: 0, slice: k, withBytes: c.data! + y * c.bytesPerRow + x * 4, bytesPerRow: c.bytesPerRow, bytesPerImage: 0)
      if let one = texture.makeTextureView(pixelFormat: texture.pixelFormat, textureType: .type2D, levels: 0..<texture.mipmapLevelCount, slices: k..<k + 1) { e.generateMipmaps(for: one) }
      if !signs.contains(k) { pages[k] = nil } // floors and walls are never painted again
    }
    e.endEncoding(); dirty = [:]
  }
}

// ---- Drawing helpers ----

func paint(_ rgb: UInt32, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: a) }
func font(_ name: String, _ size: CGFloat) -> CTFont { CTFontCreateWithName(name as CFString, size, nil) }
let signFont = "OctoberCondensedDL-Black", bookFont = "KohinoorDevanagari-Semibold"

extension CGContext {
  func text(_ s: String, _ f: CTFont, _ color: CGColor, x: CGFloat, y: CGFloat, middle: Bool = false) {
    let l = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: f, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color]))
    textPosition = CGPoint(x: middle ? x - CTLineGetTypographicBounds(l, nil, nil, nil) / 2 : x, y: y); CTLineDraw(l, self)
  }
  func fill(_ r: CGRect, _ c: CGColor) { setFillColor(c); fill(r) }
}
func width(_ s: String, _ f: CTFont) -> CGFloat { CTLineGetTypographicBounds(CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: f])), nil, nil, nil) }
