import Foundation
import simd

/// The light outside at a certain hour, for a town in the middle of India. West is the left wall, south is behind your desk.
struct Light: Equatable {
  var sun = V3(0, 1, 0), sunColor = V3(), skyTop = V3(), skyLow = V3(), ground = V3()
  var exposure: Float = 1, stars: Float = 0, haze: Float = 0.004
  var isDay: Bool { sun.y > 0.02 }

  init(hour: Float, day: Int) {
    let tilt = 0.409 * sin(2 * .pi * Float(284 + day) / 365), h = (hour - 12.2) * .pi / 12, north: Float = 0.39
    let up = sin(north) * sin(tilt) + cos(north) * cos(tilt) * cos(h), flat = sqrt(max(0, 1 - up * up))
    let west = atan2(sin(h), cos(h) * sin(north) - tan(tilt) * cos(north))
    sun = simd_normalize(V3(-sin(west) * flat, up, cos(west) * flat))
    let d = smooth(-0.12, 0.3, up), low = smooth(0.02, 0.35, up), dusk = max(0, 1 - abs(up - 0.03) / 0.22)
    sunColor = mix(V3(3.2, 1.25, 0.38), V3(4.4, 3.9, 3.1), low) * smooth(0, 0.12, up)
    skyTop = mix(V3(0.004, 0.007, 0.018), mix(V3(0.35, 0.42, 0.75), V3(0.42, 0.75, 1.35), low), d)
    skyLow = mix(V3(0.022, 0.017, 0.020), mix(V3(1.5, 0.86, 0.5), V3(1.35, 1.55, 1.7), low), d) + V3(0.75, 0.24, 0.05) * dusk * 0.5
    ground = mix(V3(0.012, 0.010, 0.009), V3(0.42, 0.38, 0.32), d)
    stars = 1 - smooth(-0.2, 0, up)
    exposure = mix(1.6, 1.2, d)
  }
}
