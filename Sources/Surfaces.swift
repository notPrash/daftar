import AppKit
import simd

/// The five surfaces that repeat. Order matters: the floor shader reads the first three by number.
struct Surfaces { let mosaic, tiles, lime, teak, brick: Int
  init(_ p: Pictures) {
    var d = Dice("floor")
    func r(_ a: CGFloat, _ b: CGFloat) -> CGFloat { CGFloat(d.between(Float(a), Float(b))) }
    mosaic = p.page { c, s in // chips of marble in cement, polished: 25 cm tiles
      let t = s / 4
      for i in 0..<4 { for j in 0..<4 {
        let box = CGRect(x: CGFloat(i) * t, y: CGFloat(j) * t, width: t, height: t), shade = r(-0.035, 0.035)
        c.saveGState(); c.clip(to: box); c.fill(box, CGColor(srgbRed: 0.70 + shade, green: 0.665 + shade, blue: 0.59 + shade, alpha: 1))
        for _ in 0..<520 {
          let x = box.minX + r(0, t), y = box.minY + r(0, t), big = r(1.5, 9), n = Int(r(3, 6.9)), turn = r(0, 6)
          c.setFillColor(paint(d.pick([0xf3ecdc, 0xe9dfc8, 0x3a3632, 0x5b5148, 0x8c6a48, 0xb58b52, 0x7d8478, 0xa39c8d]), 0.92))
          for k in 0..<n { let a = turn + CGFloat(k) / CGFloat(n) * 2 * .pi, q = CGPoint(x: x + cos(a) * big * r(0.6, 1.1), y: y + sin(a) * big * r(0.5, 1)); if k == 0 { c.move(to: q) } else { c.addLine(to: q) } }
          c.fillPath()
        }
        c.restoreGState(); c.setStrokeColor(paint(0x57503f, 0.75)); c.setLineWidth(2.4); c.stroke(box)
      } }
    }
    tiles = p.page { c, s in // pressed cement tiles: a star in each, a flower where four meet
      let t = s / 4, wine: UInt32 = 0x7c2f27, ochre: UInt32 = 0xc08a3c, cream: UInt32 = 0xddd2b8, pine: UInt32 = 0x2b4a41
      for i in 0..<4 { for j in 0..<4 {
        let box = CGRect(x: CGFloat(i) * t, y: CGFloat(j) * t, width: t, height: t), m = CGPoint(x: box.midX, y: box.midY)
        c.saveGState(); c.clip(to: box); c.fill(box, paint(cream))
        for k in 0..<4 { let q = CGPoint(x: k & 1 == 0 ? box.minX : box.maxX, y: k & 2 == 0 ? box.minY : box.maxY)
          for (rad, col) in [(t * 0.42, wine), (t * 0.33, cream), (t * 0.27, pine), (t * 0.13, ochre)] { c.setFillColor(paint(col)); c.fillEllipse(in: CGRect(x: q.x - rad, y: q.y - rad, width: rad * 2, height: rad * 2)) } }
        func star(_ out: CGFloat, _ inn: CGFloat, _ col: UInt32, _ turn: CGFloat) { c.setFillColor(paint(col)); for k in 0..<16 { let a = CGFloat(k) / 16 * 2 * .pi + turn, l = k % 2 == 0 ? out : inn, q = CGPoint(x: m.x + cos(a) * l, y: m.y + sin(a) * l); if k == 0 { c.move(to: q) } else { c.addLine(to: q) } }; c.closePath(); c.fillPath() }
        star(t * 0.40, t * 0.2, ochre, 0); star(t * 0.29, t * 0.14, pine, .pi / 8); star(t * 0.15, t * 0.08, cream, 0)
        for _ in 0..<26 { c.setFillColor(paint(d.pick([0xffffff, 0x1c1512]), 0.045)); let w = r(14, 90); c.fillEllipse(in: CGRect(x: box.minX + r(-20, t), y: box.minY + r(-20, t), width: w, height: w * r(0.3, 1))) } // years of feet
        c.restoreGState(); c.setStrokeColor(paint(0x3a2f26, 0.6)); c.setLineWidth(2); c.stroke(box)
      } }
    }
    lime = p.page { c, s in // lime wash: brush strokes that dried unevenly, and a little damp
      c.fill(CGRect(x: 0, y: 0, width: s, height: s), paint(0xf6f6f6))
      func soft(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ col: UInt32, _ a: CGFloat) {
        let g = CGGradient(colorsSpace: nil, colors: [paint(col, a), paint(col, a * 0.7), paint(col, 0)] as CFArray, locations: [0, 0.55, 1])!
        for (dx, dy) in [(0, 0), (s, 0), (-s, 0), (0, s), (0, -s)] as [(CGFloat, CGFloat)] { c.saveGState(); c.translateBy(x: x + dx, y: y + dy); c.scaleBy(x: w, y: h); c.drawRadialGradient(g, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: []); c.restoreGState() }
      }
      for _ in 0..<90 { soft(r(0, s), r(0, s), r(50, 210), r(40, 160), d.pick([0xffffff, 0xd2cfc8, 0xc9c6bf]), 0.16) }
      for _ in 0..<420 { soft(r(0, s), r(0, s), r(30, 120), r(3, 10), d.pick([0xffffff, 0xbdbab4]), 0.13) }
      for _ in 0..<3 { let x = r(0, s), y = r(0, s); for _ in 0..<9 { soft(x + r(-120, 120), y + r(-70, 70), r(50, 130), r(30, 90), 0xb5ad9c, 0.06) } }
      for _ in 0..<60 { c.setStrokeColor(paint(0x8f8a80, r(0.05, 0.2))); c.setLineWidth(r(0.5, 1.6)); let x = r(0, s), y = r(0, s); c.move(to: CGPoint(x: x, y: y)); c.addLine(to: CGPoint(x: x + r(-40, 40), y: y + r(-12, 12))); c.strokePath() }
    }
    teak = p.page { c, s in
      c.fill(CGRect(x: 0, y: 0, width: s, height: s), paint(0xe6e0da))
      for _ in 0..<700 { let y = r(0, s), a = r(2, 14), k = CGFloat(Int(r(1, 3.9))), off = r(0, 6); c.setStrokeColor(paint(d.pick([0x7a5a40, 0xffffff, 0x4d3424]), r(0.05, 0.2))); c.setLineWidth(r(0.6, 5))
        c.move(to: CGPoint(x: 0, y: y + sin(off) * a)); for x in stride(from: CGFloat(16), through: s, by: 16) { c.addLine(to: CGPoint(x: x, y: y + sin(off + x / s * 2 * .pi * k) * a)) }; c.strokePath() }
    }
    brick = p.page { c, s in
      c.fill(CGRect(x: 0, y: 0, width: s, height: s), paint(0xb9b0a2)); let h = s / 16, w = s / 5
      for j in 0..<16 { for i in -1..<5 { c.fill(CGRect(x: CGFloat(i) * w + (j % 2 == 0 ? 0 : w / 2) + 4, y: CGFloat(j) * h + 4, width: w - 8, height: h - 8), paint(d.pick([0xa5563a, 0x9a4c33, 0xb0634a, 0x8f4a36]))) } }
    }
  }
}

/// The colours a project is painted in, on its desk and in its panels. They come from its name, so they never change.
struct Board { let ground, letters, shade, line, text: UInt32 // text: small words on the ground
  init(_ name: String) {
    var d = Dice(name); let (a, b, c, e, f) = d.pick([(0x1d4f9c, 0xffffff, 0xe03b26, 0xffd23f, 0xffffff), (0xf5c518, 0xb01e1e, 0xffffff, 0x1c3d7a, 0x2b1a05), (0xb3261e, 0xffd84a, 0x2a0a08, 0xfff3d6, 0xfff1dc), (0x0f6b4f, 0xfff6df, 0x062a20, 0xffc83d, 0xf3f7ee), (0xf4efe2, 0x1b3f8b, 0xf0a51e, 0xc22f22, 0x22304f), (0xe8702a, 0xfffbef, 0x5b1d08, 0x1d3f73, 0x2a0f03), (0x34205c, 0xffcf4a, 0xd43a5c, 0xffffff, 0xf1eafc)] as [(UInt32, UInt32, UInt32, UInt32, UInt32)])
    (ground, letters, shade, line, text) = (a, b, c, e, f) } }

/// A desk sign, painted the way shop boards are: two tones and a shadow. Long names go on two lines.
func shopBoard(_ name: String, _ c: CGContext, _ r: CGRect) {
  var d = Dice(name + "dust"); let b = Board(name), (ground, letters, shade, line) = (b.ground, b.letters, b.shade, b.line)
  c.fill(r, paint(ground))
  c.setStrokeColor(paint(line)); c.setLineWidth(r.height * 0.028); c.stroke(r.insetBy(dx: r.height * 0.055, dy: r.height * 0.055))
  let words = name.split(separator: " ").map(String.init); var lines = [name]
  if name.count > 15, words.count > 1 { let cut = (1..<words.count).min { a, b in func off(_ k: Int) -> Int { max(words[..<k].joined(separator: " ").count, words[k...].joined(separator: " ").count) }; return off(a) < off(b) }!; lines = [words[..<cut].joined(separator: " "), words[cut...].joined(separator: " ")] }
  var size = r.height * (lines.count > 1 ? 0.44 : 0.66); let room = r.width * 0.9
  size *= min(1, room / (lines.map { width($0, font(signFont, size)) }.max() ?? 1))
  let f = font(signFont, size), step = size * 0.98
  for (i, l) in lines.enumerated() {
    let y = r.midY - size * 0.34 + (CGFloat(lines.count - 1) / 2 - CGFloat(i)) * step
    for k in stride(from: 5, to: 0, by: -1) { c.text(l, f, paint(shade), x: r.midX + CGFloat(k) * size * 0.012, y: y - CGFloat(k) * size * 0.012, middle: true) }
    c.text(l, f, paint(letters), x: r.midX, y: y, middle: true)
  }
  for _ in 0..<30 { c.setFillColor(paint(d.pick([0xffffff, 0x000000]), 0.05)); let w = CGFloat(d.between(4, 40)); c.fillEllipse(in: CGRect(x: CGFloat(d.next()) * r.width, y: CGFloat(d.next()) * r.height, width: w, height: w * 0.4)) }
}

/// Red light dots, like the token display in a bank. Each part has its own brightness.
func dotBoard(_ text: String, _ c: CGContext, _ r: CGRect, rows: Int = 22) {
  c.fill(r, paint(0x0d0708))
  let step = r.height / CGFloat(rows), cols = Int(r.width / step); var size = CGFloat(rows) * 0.86
  size *= min(1, CGFloat(cols) * 0.95 / width(text, font("OctoberCondensedDL-Heavy", size))); let f = font("OctoberCondensedDL-Heavy", size)
  let small = CGContext(data: nil, width: cols, height: rows, bitsPerComponent: 8, bytesPerRow: cols, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
  small.setShouldAntialias(true); small.text(text, f, CGColor(gray: 1, alpha: 1), x: CGFloat(cols) / 2, y: CGFloat(rows) / 2 - size * 0.34, middle: true)
  let p = small.data!.bindMemory(to: UInt8.self, capacity: cols * rows)
  for y in 0..<rows { for x in 0..<cols { let on = CGFloat(p[(rows - 1 - y) * cols + x]) / 255 > 0.42; c.setFillColor(paint(on ? 0xff3a1c : 0x2a1210)); c.fillEllipse(in: CGRect(x: CGFloat(x) * step + step * 0.12, y: CGFloat(y) * step + step * 0.12, width: step * 0.76, height: step * 0.76)) } }
}

/// This month's page, with today ringed in pen.
func calendarPage(_ now: Date, _ c: CGContext, _ r: CGRect) {
  let cal = Calendar.current, f = DateFormatter(); f.dateFormat = "MMMM yyyy"
  c.fill(r, paint(0xfbf6ea)); c.fill(CGRect(x: 0, y: r.height * 0.8, width: r.width, height: r.height * 0.2), paint(0xb3261e))
  c.text(f.string(from: now).uppercased(), font(signFont, r.height * 0.13), paint(0xfff3d6), x: r.midX, y: r.height * 0.855, middle: true)
  let first = cal.date(from: cal.dateComponents([.year, .month], from: now))!, lead = cal.component(.weekday, from: first) - 1, days = cal.range(of: .day, in: .month, for: now)!.count, w = r.width / 7, h = r.height * 0.78 / 7, today = cal.component(.day, from: now)
  for (i, d) in ["S", "M", "T", "W", "T", "F", "S"].enumerated() { c.text(d, font(bookFont, h * 0.5), paint(i == 0 ? 0xb3261e : 0x444444), x: (CGFloat(i) + 0.5) * w, y: r.height * 0.8 - h * 0.75, middle: true) }
  for d in 1...days { let k = lead + d - 1, x = (CGFloat(k % 7) + 0.5) * w, y = r.height * 0.8 - h * (CGFloat(k / 7) + 1.8); c.text("\(d)", font("OctoberCondensedDL-Heavy", h * 0.86), paint(k % 7 == 0 ? 0xb3261e : 0x22242c), x: x, y: y, middle: true)
    if d == today { c.setStrokeColor(paint(0x1f4fa3)); c.setLineWidth(h * 0.08); c.strokeEllipse(in: CGRect(x: x - w * 0.46, y: y - h * 0.24, width: w * 0.92, height: h * 1.05)) } }
}

/// What a laptop shows from a distance: somebody's half-finished code.
func codeScreen(_ c: CGContext, _ r: CGRect) {
  var d = Dice("code"); c.fill(r, paint(0x14181f)); c.fill(CGRect(x: 0, y: r.height - 12, width: r.width, height: 12), paint(0x2a303a)); c.fill(CGRect(x: 0, y: 0, width: 58, height: r.height - 12), paint(0x1b2028))
  for k in 0..<13 { c.fill(CGRect(x: 8, y: r.height - 28 - CGFloat(k) * 13, width: CGFloat(d.between(18, 42)), height: 4), paint(0x5b6675)) }
  var step: CGFloat = 0; for k in 0..<15 { var x = 70 + step * 14; for _ in 0..<Int(d.between(1, 4.9)) { let w = CGFloat(d.between(14, 58)); c.fill(CGRect(x: x, y: r.height - 28 - CGFloat(k) * 11.5, width: w, height: 5), paint(d.pick([0x7fd1b9, 0xf0c674, 0xcf8dfb, 0x9fb4c7, 0xe88a6b, 0xc9d1d9]))); x += w + 6 }; step = max(0, min(4, step + CGFloat(Int(d.between(-1.9, 1.9))))) }
}
func badgePicture(_ c: CGContext, _ r: CGRect) {
  c.fill(r, paint(0xfbfaf5)); c.fill(CGRect(x: 0, y: r.height * 0.8, width: r.width, height: r.height * 0.2), paint(0x1f4fa3)); c.text("DAFTAR", font(signFont, 24), paint(0xffffff), x: r.midX, y: r.height * 0.845, middle: true)
  c.fill(CGRect(x: r.midX - 22, y: r.height * 0.36, width: 44, height: 54), paint(0xbcd3e6)); c.setFillColor(paint(0x9a6844)); c.fillEllipse(in: CGRect(x: r.midX - 11, y: r.height * 0.52, width: 22, height: 26)); c.fill(CGRect(x: r.midX - 17, y: r.height * 0.36, width: 34, height: 20), paint(0x4a6a8a))
  for (y, w) in [(0.24, 60.0), (0.15, 44), (0.07, 52)] { c.fill(CGRect(x: r.midX - w / 2, y: r.height * y, width: w, height: 5), paint(0x55585e)) }
}

/// Slips of paper with what really happened lately.
func noticeBoard(_ items: [(project: String, words: String, when: String)], _ c: CGContext, _ r: CGRect) {
  var d = Dice("cork"); c.fill(r, paint(0xb98a52)); for _ in 0..<900 { c.setFillColor(paint(d.pick([0x8f6434, 0xd8ab70, 0x6f4a24]), 0.5)); let w = CGFloat(d.between(1, 4)); c.fillEllipse(in: CGRect(x: CGFloat(d.next()) * r.width, y: CGFloat(d.next()) * r.height, width: w, height: w)) }
  for (k, i) in items.prefix(8).enumerated() {
    let w = r.width / 4 - 14, h = r.height / 2 - 18; c.saveGState(); c.translateBy(x: (CGFloat(k % 4) + 0.5) * r.width / 4, y: r.height - (CGFloat(k / 4) + 0.5) * r.height / 2); c.rotate(by: CGFloat(d.between(-0.05, 0.05)))
    c.setShadow(offset: CGSize(width: 1, height: -3), blur: 4, color: paint(0, 0.4)); c.fill(CGRect(x: -w / 2, y: -h / 2, width: w, height: h), paint(d.pick([0xfdfaf0, 0xfff6c9, 0xe6f0f7, 0xfbe4e0]))); c.setShadow(offset: .zero, blur: 0, color: nil)
    c.saveGState(); c.clip(to: CGRect(x: -w / 2 + 5, y: -h / 2, width: w - 10, height: h)); c.text(i.project, font(signFont, 19), paint(Board(i.project).ground == 0xf5c518 || Board(i.project).ground == 0xf4efe2 ? 0x1b3f8b : Board(i.project).ground), x: -w / 2 + 7, y: h / 2 - 26)
    var line = "", y = h / 2 - 45; for word in i.words.split(separator: " ") { let next = line.isEmpty ? String(word) : line + " " + word; if width(next, font(bookFont, 12)) > w - 14 { c.text(line, font(bookFont, 12), paint(0x26262a), x: -w / 2 + 7, y: y); y -= 15; line = String(word); if y < -h / 2 + 26 { line += "…"; break } } else { line = next } }; c.text(line, font(bookFont, 12), paint(0x26262a), x: -w / 2 + 7, y: y)
    c.text(i.when, font(bookFont, 10), paint(0x77716a), x: -w / 2 + 7, y: -h / 2 + 7); c.restoreGState()
    c.setFillColor(paint(d.pick([0xc22f22, 0x1d4f9c, 0x0f6b4f]))); c.fillEllipse(in: CGRect(x: -5, y: h / 2 - 9, width: 10, height: 10)); c.restoreGState()
  }
}
/// The topic of the meeting, in marker.
func markerBoard(_ words: String, _ c: CGContext, _ r: CGRect) {
  c.fill(r, paint(0xf6f8f7)); var d = Dice("wiped"); for _ in 0..<26 { c.setStrokeColor(paint(0x9fb4c4, 0.13)); c.setLineWidth(CGFloat(d.between(8, 26))); let x = CGFloat(d.next()) * r.width, y = CGFloat(d.next()) * r.height; c.move(to: CGPoint(x: x, y: y)); c.addCurve(to: CGPoint(x: x + 150, y: y + 10), control1: CGPoint(x: x + 50, y: y + 34), control2: CGPoint(x: x + 100, y: y - 34)); c.strokePath() }
  if words.isEmpty { return }; var size: CGFloat = 46, lines: [String] = []
  repeat { size -= 3; lines = []; var line = ""; for w in words.split(whereSeparator: \.isWhitespace) { let n = line.isEmpty ? String(w) : line + " " + w; if width(n, font("BradleyHandITCTT-Bold", size)) > r.width - 60 { lines.append(line); line = String(w) } else { line = n } }; lines.append(line) } while CGFloat(lines.count) * size * 1.25 > r.height - 70 && size > 15
  for (k, l) in lines.prefix(Int((r.height - 60) / (size * 1.25))).enumerated() { c.text(l, font("BradleyHandITCTT-Bold", size), paint(0x1b3f8b), x: 30, y: r.height - 40 - size - CGFloat(k) * size * 1.25) }
}
func radioFace(_ words: String, _ on: Bool, _ c: CGContext, _ r: CGRect) {
  c.fill(r, paint(on ? 0xffb454 : 0x3a2616)); let ink = paint(on ? 0x4a1f06 : 0x8a6a48)
  for k in 0..<21 { c.fill(CGRect(x: 14 + CGFloat(k) * 11.4, y: 12, width: 2, height: k % 5 == 0 ? 16 : 9), ink) }; var s: CGFloat = 40; while width(words, font(signFont, s)) > r.width - 24 && s > 14 { s -= 2 }; c.text(words, font(signFont, s), ink, x: r.midX, y: 44, middle: true); c.fill(CGRect(x: on ? 150 : 60, y: 6, width: 3, height: 28), paint(0xc22f22))
}

/// The meeting room's screen when nobody shows anything.
func screenIdle(_ c: CGContext, _ r: CGRect) {
  c.fill(r, paint(0x24434a)); c.fill(CGRect(x: 0, y: 0, width: r.width, height: 8), paint(0xd9b45b)); c.text("DAFTAR", font(signFont, 120), paint(0xf0e6d0), x: r.midX, y: r.midY - 10, middle: true); c.text("MEETING ROOM", font(signFont, 44), paint(0xd9b45b), x: r.midX, y: r.midY - 74, middle: true)
}
