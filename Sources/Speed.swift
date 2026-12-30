import AppKit
import Metal
import QuartzCore
import os
import simd

/// Marks for Apple's Instruments, for anyone who has Xcode: thinking, preparing and drawing show up as named blocks.
let marks = OSSignposter(subsystem: "local.daftar.office", category: "picture")

/// Decides how much to draw and how often, from what the Mac can do right now.
final class Speed {
  enum Level: Int, CaseIterable, Codable { case low, medium, high; var name: String { ["Low", "Medium", "High"][rawValue] } }
  /// What the settings ask for. Nothing means: decide yourself.
  struct Wish: Equatable { var level: Level?, fps: Int = 0 } // fps 0: as many as suit the moment
  var wish = Wish()
  private(set) var level = Level.medium, fps: Float = 60; var scale: CGFloat = 1.5
  private var seen = (n: 0, time: 0.0, gpu: 0.0, late: 0), most: CGFloat = 2, tried = 0.0, calm = 0
  /// The pictures of the last few seconds, for the overlay.
  private(set) var gaps: [Float] = Array(repeating: 0, count: 240), at = 0
  var think = 0.0, prepare = 0.0, wait = 0.0, people = 0, walking = 0

  var saving: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }
  var heat: ProcessInfo.ThermalState { ProcessInfo.processInfo.thermalState }
  var heatName: String { ["cool", "warm", "hot", "critical"][heat.rawValue] }
  var tooHot: Bool { heat.rawValue >= 2 }
  /// How far the finest bodies are used, how many bits may fly, how much happens in the street.
  var fine: Float { [3.5, 6, 9][level.rawValue] }
  var bits: Int { [120, 300, 500][level.rawValue] }
  var mirrors: Bool { level != .low }

  /// `lively`: you move something, or somebody walks where you can see it. `front`: the window is the one you work in.
  func rate(lively: Bool, front: Bool, reading: Bool, best: Float) -> Float {
    let top: Float = wish.fps > 0 ? Float(wish.fps) : 60 // an even 60 looks smoother than an uneven 120
    if !front { return tooHot ? 8 : 12 }
    if lively { return min(top, best) }
    return min(top, tooHot ? 15 : reading ? 20 : 30) // only fans turn
  }

  /// Called once per picture. Fewer dots before fewer pictures, and never so few that it looks blurred.
  func judge(gap: Double, gpu: Double, now: Double, asked: Float, screen: Double, sharpest: CGFloat) {
    gaps[at % gaps.count] = Float(min(gap, 0.25)); at += 1; if asked != fps { fps = asked; seen = (0, 0, 0, 0) }
    let limit: CGFloat = [1.25, 1.5, 2][level.rawValue]
    if let l = wish.level { level = l } else if tooHot { level = .low } else if now - tried > 60 { level = saving ? .medium : level == .low ? .medium : level }
    if scale > min(limit, sharpest) { scale = min(limit, sharpest) }
    if gap > 0.15 || asked < 50 { return }; let goal = max(1 / Double(asked), screen); seen.n += 1; seen.time += gap; seen.gpu += gpu; if gap > goal * 1.6 { seen.late += 1 }; if seen.n < 80 { return }
    let real = seen.time / Double(seen.n), g = seen.gpu / Double(seen.n), late = seen.late; seen = (0, 0, 0, 0); calm = late == 0 ? calm + 1 : 0
    if (late >= 2 && g > goal * 0.5) || (real > goal * 1.2 && g > goal * 0.55) { // pictures were really lost, and drawing was the reason. Two in 80 can already be felt.
      tried = now; if scale > 1.25 { scale -= 0.25; most = scale } else if wish.level == nil && level != .low { level = Level(rawValue: level.rawValue - 1)! } else if scale > 1 { scale = 1; most = 1 }
    } else if calm >= 6 && g < goal * 0.5 { // a good while without a single lost picture
      if now - tried > 60 { most = 2 }; if scale < min(limit, sharpest, most) { scale += 0.25 } else if wish.level == nil && !saving && level == .medium && now - tried > 60 && g < goal * 0.3 { level = .high }
    }
  }
  func percentile(_ p: Double) -> Float { let a = gaps.filter { $0 > 0 }.sorted(); return a.isEmpty ? 0 : a[min(a.count - 1, Int(Double(a.count) * p))] * 1000 }
}

/// For whoever works on Daftar: what every picture costs. Command, Option and P shows and hides it.
final class SpeedView: NSView {
  private weak var room: RoomView?; private var timer: Timer?
  init(_ r: RoomView) { room = r; super.init(frame: NSRect(x: 0, y: 0, width: 300, height: 214)); timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in if self?.isHidden == false { self?.needsDisplay = true } }; setAccessibilityElement(false) }
  required init?(coder: NSCoder) { fatalError() }
  override var isFlipped: Bool { true }
  override func hitTest(_ p: NSPoint) -> NSView? { nil }
  override func draw(_ r: NSRect) {
    guard let room, let c = NSGraphicsContext.current?.cgContext else { return }; let s = room.speed, n = s.gaps.count, goal = 1 / s.fps
    c.setFillColor(CGColor(gray: 0.04, alpha: 0.86)); c.fill(bounds); let mean = s.gaps.filter { $0 > 0 }; let fps = mean.isEmpty ? 0 : Float(mean.count) / mean.reduce(0, +)
    for k in 0..<n { let g = s.gaps[(s.at + k) % n], h = CGFloat(min(g / 0.05, 1)) * 56; c.setFillColor(g > goal * 1.5 ? CGColor(srgbRed: 1, green: 0.35, blue: 0.25, alpha: 1) : CGColor(srgbRed: 0.45, green: 0.85, blue: 0.6, alpha: 1)); c.fill(CGRect(x: 10 + CGFloat(k) * 1.165, y: 74 - h, width: 1, height: h)) }
    c.setFillColor(CGColor(gray: 1, alpha: 0.35)); c.fill(CGRect(x: 10, y: 74 - CGFloat(goal / 0.05) * 56, width: 280, height: 0.5))
    let lines = [String(format: "%.0f of %.0f pictures a second", fps, s.fps), String(format: "p50 %.1f   p95 %.1f   p99 %.1f ms", s.percentile(0.5), s.percentile(0.95), s.percentile(0.99)), String(format: "think %.2f   prepare %.2f   wait %.1f ms", s.think * 1000, s.prepare * 1000, s.wait * 1000), String(format: "graphics chip %.1f ms, %d draw commands", room.desk.r.gpuTime * 1000, room.desk.r.commands), "\(s.people) people in sight, \(s.walking) on their feet", String(format: "quality %@, dots x%.2f, mirror %@", s.level.name.lowercased(), s.scale, s.mirrors ? "on" : "off"), "Mac is \(s.heatName), power saving \(s.saving ? "on" : "off")\(room.desk.r.stage.isBaking ? ", working on the light" : "")"]
    for (k, l) in lines.enumerated() { (l as NSString).draw(at: NSPoint(x: 10, y: 84 + CGFloat(k) * 17.5), withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium), .foregroundColor: NSColor(white: 0.95, alpha: 1)]) }
  }
}
