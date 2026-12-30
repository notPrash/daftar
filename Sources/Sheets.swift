import AppKit
import CoreText

/// What somebody puts on the screen in a meeting. Every word and number comes from Claude's answer; the app only draws it.
struct Sheet: Codable, Equatable {
  enum Kind: String, Codable, CaseIterable { case ideas, research, design, system, plan, risks, decision
    var name: String { ["idea cards", "research sheet", "design board", "plan of the system", "strategy sheet", "risk board", "decision sheet"][Self.allCases.firstIndex(of: self)!] }
    /// What Claude is asked to write, so that it can be drawn.
    var shape: String { switch self {
      case .ideas: return #"{"title": "at most 6 words", "cards": [{"name": "at most 4 words", "line": "what it does, at most 16 words", "first": "the smallest way to try it, at most 10 words"}]} with 2 to 4 cards"#
      case .research: return #"{"title": "at most 6 words", "rows": [{"name": "a real product you found", "good": "what it does well, at most 12 words", "gap": "where it leaves people unhappy, at most 12 words", "url": "the page you found it on"}], "payer": "who would really pay or use this, at most 20 words"} with 2 to 4 rows"#
      case .design: return ##"{"title": "at most 6 words", "wide": true for a computer or false for a phone, "screens": [{"name": "at most 3 words", "parts": [{"kind": "bar, title, text, image, button, input, list, cards or tabs", "label": "the real words on it, at most 5"}]}], "feel": "the one thing that must feel great, at most 14 words", "skip": "what to leave out, at most 14 words", "colors": ["#RRGGBB"]} with 1 to 3 screens of 3 to 6 parts each, top to bottom, and 2 to 4 colors"##
      case .system: return #"{"title": "at most 6 words", "boxes": [{"id": "a", "name": "at most 3 words", "note": "what it is made with, at most 5 words", "row": 0}], "arrows": [{"from": "a", "to": "b", "label": "at most 3 words"}], "week": ["what the first week builds, at most 8 words"], "hard": "the hardest part and how to handle it, at most 20 words"} with 3 to 7 boxes in at most 4 rows, from the person who uses it in row 0 down to where things are stored"#
      case .plan: return #"{"title": "at most 6 words", "line": "the one line that makes them stop, at most 12 words", "who": "at most 14 words", "where": ["an exact place, at most 8 words"], "steps": [{"when": "Day 1", "do": "at most 10 words"}]} with 2 to 4 places and 2 to 5 steps"#
      case .risks: return #"{"title": "at most 6 words", "risks": [{"name": "at most 6 words", "bad": 1 to 3, "likely": 1 to 3, "fix": "at most 12 words"}], "keep": "what is good and must stay, at most 14 words"} with 2 to 5 risks, the worst first"#
      case .decision: return #"{"title": "at most 6 words", "recommend": "the main recommendation, one sentence", "talked": ["what was discussed, at most 10 words"], "other": ["another way we talked about, at most 12 words"], "disagree": ["who disagrees with whom about what, at most 14 words"], "risks": ["a technical risk, at most 12 words"], "costs": ["a cost or a limit, at most 12 words"], "next": ["a step, at most 12 words"], "name": "a short project name", "brief": "two or three sentences a developer could start from"} with at most 4 entries in each list"# } }
  }
  let kind: Kind, who: Int, json: String

  /// Splits an answer into the spoken words and the drawing. A drawing that cannot be read is left out, never guessed.
  static func split(_ answer: String, _ kind: Kind, who: Int, sources: Set<String> = []) -> (words: String, sheet: Sheet?) {
    let words = spoken(answer), rest = answer.dropFirst(min(answer.count, words.count))
    guard let a = rest.firstIndex(of: "{"), let b = rest.lastIndex(of: "}"), a < b else { return (words, nil) }
    let raw = String(rest[a...b]), tries = [raw, raw.replacingOccurrences(of: ",\\s*([}\\]])", with: "$1", options: .regularExpression)]
    for t in tries { guard var o = (try? JSONSerialization.jsonObject(with: Data(t.utf8))) as? [String: Any] else { continue }
      if kind == .research { o["rows"] = o.items("rows", 4).map { r -> [String: Any] in var r = r; if !sources.contains(key(r.text("url", 400))) { r["url"] = nil }; return r } } // only links the search really returned
      guard let d = try? JSONSerialization.data(withJSONObject: o, options: .sortedKeys) else { continue }; let s = Sheet(kind: kind, who: who, json: String(decoding: d, as: UTF8.self)); return (words, s.worth ? s : nil) }
    return (words, nil)
  }
  /// The words before the drawing. While an answer is still coming in, this is what is shown.
  static func spoken(_ t: String) -> String {
    var s = t; for m in ["\n---", "\n```", "\n{"] { if let r = s.range(of: m) { s = String(s[..<r.lowerBound]) } }; if s.hasPrefix("---") || s.hasPrefix("{") { s = "" }
    return s.replacingOccurrences(of: "\n-{0,2}$", with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
  }
  /// The same page, however its address is written.
  static func key(_ url: String) -> String { var s = url.lowercased(); for p in ["https://", "http://", "www."] where s.hasPrefix(p) { s.removeFirst(p.count) }; if let q = s.firstIndex(where: { $0 == "?" || $0 == "#" }) { s = String(s[..<q]) }; while s.hasSuffix("/") { s.removeLast() }; return s }

  var data: [String: Any] { (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:] }
  var title: String { let t = data.text("title", 60); return t.isEmpty ? kind.name.prefix(1).uppercased() + kind.name.dropFirst() : t }
  private var worth: Bool { let d = data; switch kind { case .ideas: return !d.items("cards", 4).isEmpty; case .research: return !d.items("rows", 4).isEmpty; case .design: return d.items("screens", 3).contains { !$0.items("parts", 7).isEmpty }; case .system: return d.items("boxes", 9).count > 1; case .plan: return !d.text("line").isEmpty || !d.items("steps", 5).isEmpty; case .risks: return !d.items("risks", 5).isEmpty; case .decision: return !d.text("recommend").isEmpty || !d.texts("next", 5).isEmpty } }
  var links: [(name: String, url: URL)] { data.items("rows", 4).compactMap { r in URL(string: r.text("url", 400)).flatMap { $0.scheme?.hasPrefix("http") == true ? (r.text("name", 40), $0) : nil } } }
  /// Everything on it as text, for people who listen instead of look.
  var aloud: String { func flat(_ v: Any) -> [String] { if let s = v as? String { return s.hasPrefix("#") || s.hasPrefix("http") ? [] : [s] }; if let l = v as? [Any] { return l.flatMap(flat) }; if let o = v as? [String: Any] { let first = ["when", "name", "recommend", "line", "note", "label", "good", "gap", "do", "fix"]; return o.keys.sorted { (first.firstIndex(of: $0) ?? 99, $0) < (first.firstIndex(of: $1) ?? 99, $1) }.filter { !["id", "kind", "title", "brief", "from", "to", "bad", "likely", "row"].contains($0) }.flatMap { flat(o[$0]!) } }; return [] }; return ([title] + flat(data)).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ". ")) }.joined(separator: ". ") + "." }

  func picture(_ wide: Int) -> CGImage? { let high = wide * 640 / 1024; guard let c = CGContext(data: nil, width: wide, height: high, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }; draw(c, CGRect(x: 0, y: 0, width: wide, height: high)); return c.makeImage() }

  // ---- Drawing. Laid out on a page of 1024 by 640, measured from the top left. ----

  private static let ink: UInt32 = 0x22303a, soft: UInt32 = 0x6b7174, rule: UInt32 = 0xd3c9b2, paper: UInt32 = 0xfaf5e8, plain = "KohinoorDevanagari-Regular"
  func draw(_ c: CGContext, _ r: CGRect) {
    c.saveGState(); c.translateBy(x: r.minX, y: r.minY); c.scaleBy(x: r.width / 1024, y: r.height / 640); defer { c.restoreGState() }
    let m = Meeting.team[who], own = m.ink, d = data; c.fill(CGRect(x: 0, y: 0, width: 1024, height: 640), paint(Self.paper)); c.fill(CGRect(x: 0, y: 0, width: 12, height: 640), paint(own))
    para(c, title, signFont, 42, Self.ink, at(44, 26, 760, 54), least: 24); let n = width(m.name, font(signFont, 24)); c.text(m.name, font(signFont, 24), paint(own), x: 980 - n, y: 640 - 62); c.fill(at(44, 90, 936, 2), paint(Self.rule))
    switch kind { case .ideas: ideas(c, d); case .research: research(c, d); case .design: design(c, d, own); case .system: system(c, d, own); case .plan: plan(c, d, own); case .risks: risks(c, d); case .decision: decision(c, d, own) }
  }
  private func at(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x, y: 640 - y - h, width: w, height: h) }
  private func round(_ c: CGContext, _ b: CGRect, _ r: CGFloat, fill: UInt32? = nil, line: UInt32? = nil, _ w: CGFloat = 2) { let p = CGPath(roundedRect: b, cornerWidth: min(r, b.width / 2, b.height / 2), cornerHeight: min(r, b.width / 2, b.height / 2), transform: nil); if let fill { c.setFillColor(paint(fill)); c.addPath(p); c.fillPath() }; if let line { c.setStrokeColor(paint(line)); c.setLineWidth(w); c.addPath(p); c.strokePath() } }
  /// A small heading with its text or its points below. Returns where it ended.
  @discardableResult private func block(_ c: CGContext, _ head: String, _ lines: [String], _ own: UInt32, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, size: CGFloat = 17, numbers: Bool = false) -> CGFloat {
    if lines.isEmpty || h < 40 { return y }; c.text(head, font(signFont, 21), paint(own), x: x, y: 640 - y - 19); var q = y + 30
    for (k, l) in lines.enumerated() { let left = y + h - q; if left < size { break }; let mark: CGFloat = lines.count > 1 || numbers ? (numbers ? 22 : 15) : 0; if mark > 0 { c.text(numbers ? "\(k + 1)" : "•", font(numbers ? signFont : bookFont, size + (numbers ? 1 : 0)), paint(own), x: x, y: 640 - q - size * 0.98) }; q += para(c, l, Self.plain, size, Self.ink, at(x + mark, q, w - mark, left)) + 7 }
    return q + 12
  }

  /// A coloured strip at the bottom: one word, and what goes with it, both in the middle of its height.
  private func strip(_ c: CGContext, _ head: String, _ text: String, _ b: CGRect, _ ground: UInt32, _ own: UInt32) {
    c.fill(b, paint(ground)); let f = font(signFont, 24), x = b.minX + 16 + width(head, f) + 16; c.text(head, f, paint(own), x: b.minX + 16, y: b.midY - 8.5); let s: CGFloat = width(text, font(bookFont, 18)) < b.maxX - x - 14 ? 18 : 16, h = s == 18 ? CGFloat(25) : 48; para(c, text, bookFont, s, Self.ink, CGRect(x: x, y: b.midY - h / 2, width: b.maxX - x - 14, height: h))
  }
  private func ideas(_ c: CGContext, _ d: [String: Any]) {
    let cards = d.items("cards", 4), n = CGFloat(cards.count), w = min(300, (936 - 26 * (n - 1)) / n), x0 = 44 + (936 - w * n - 26 * (n - 1)) / 2; var q = Dice(json)
    for (k, i) in cards.enumerated() { let h: CGFloat = 430; c.saveGState(); c.translateBy(x: x0 + (w + 26) * CGFloat(k) + w / 2, y: 640 - 128 - h / 2 - CGFloat(q.between(0, 14))); c.rotate(by: CGFloat(q.between(-0.025, 0.025))); let b = CGRect(x: -w / 2, y: -h / 2, width: w, height: h)
      c.setShadow(offset: CGSize(width: 2, height: -5), blur: 9, color: paint(0, 0.3)); c.fill(b, paint([0xf6dd94, 0xcfe0c3, 0xf2c8ad, 0xc9d8e6][k % 4])); c.setShadow(offset: .zero, blur: 0, color: nil); c.setFillColor(paint(0xb3261e)); c.fillEllipse(in: CGRect(x: -7, y: h / 2 - 22, width: 14, height: 14))
      let used = para(c, i.text("name", 60), signFont, 34, Self.ink, CGRect(x: b.minX + 20, y: b.maxY - 130, width: w - 40, height: 92), least: 20); let first = i.text("first", 110); para(c, i.text("line", 200), bookFont, 20, Self.ink, CGRect(x: b.minX + 20, y: b.minY + (first.isEmpty ? 20 : 118), width: w - 40, height: h - 38 - used - 14 - (first.isEmpty ? 20 : 118)))
      if !first.isEmpty { c.fill(CGRect(x: b.minX + 20, y: b.minY + 104, width: w - 40, height: 1.5), paint(Self.ink, 0.35)); para(c, "Try it with: " + first, Self.plain, 16.5, Self.ink, CGRect(x: b.minX + 20, y: b.minY + 14, width: w - 40, height: 82)) }; c.restoreGState() }
  }
  private func research(_ c: CGContext, _ d: [String: Any]) {
    let rows = d.items("rows", 4), payer = d.text("payer", 200), high = (payer.isEmpty ? 490 : 410) / CGFloat(rows.count), cols: [(CGFloat, CGFloat)] = [(44, 230), (296, 320), (640, 340)]; for (k, t) in ["", "Does well", "Leaves people unhappy"].enumerated() { c.text(t, font(bookFont, 15), paint(Self.soft), x: cols[k].0, y: 640 - 118) }
    for (k, r) in rows.enumerated() { let y = 130 + CGFloat(k) * min(high, 132), h = min(high, 132) - 14; if k > 0 { c.fill(at(44, y - 6, 936, 1.5), paint(Self.rule)) }; let used = para(c, r.text("name", 50), signFont, 28, Self.ink, at(44, y + 4, 230, 62), least: 18), host = URL(string: r.text("url", 400))?.host?.replacingOccurrences(of: "www.", with: "") ?? "no source found"; para(c, host, Self.plain, 13, Self.soft, at(44, y + 8 + used, 230, 18), least: 9)
      para(c, r.text("good", 160), Self.plain, 18, Self.ink, at(cols[1].0, y + 4, cols[1].1, h)); para(c, r.text("gap", 160), Self.plain, 18, Self.ink, at(cols[2].0, y + 4, cols[2].1, h)) }
    if !payer.isEmpty { strip(c, "Who pays", payer, at(44, 548, 936, 66), 0xe9e2cd, Meeting.team[who].ink) }
  }
  private func design(_ c: CGContext, _ d: [String: Any], _ own: UInt32) {
    let wide = d["wide"] as? Bool ?? false, shots = d.items("screens", 3).filter { !$0.items("parts", 7).isEmpty }, colours = d.texts("colors", 4).compactMap(Self.hex), accent = colours.first { Self.dark($0) } ?? own, size = wide ? CGSize(width: shots.count == 1 ? 520 : 298, height: shots.count == 1 ? 350 : 226) : CGSize(width: 196, height: 404)
    for (k, s) in shots.enumerated() { let x = 44 + CGFloat(k) * (size.width + 21), y: CGFloat = 138; para(c, s.text("name", 40), signFont, 21, Self.ink, at(x, y - 32, size.width, 26), least: 13)
      c.setShadow(offset: CGSize(width: 0, height: -3), blur: 7, color: paint(0, 0.22)); round(c, at(x, y, size.width, size.height), wide ? 9 : 22, fill: 0xffffff); c.setShadow(offset: .zero, blur: 0, color: nil); round(c, at(x, y, size.width, size.height), wide ? 9 : 22, line: Self.ink, 2.5)
      let parts = s.items("parts", 7), pad: CGFloat = 13, top: CGFloat = wide ? 13 : 22, weights = parts.map { ["image": 3.0, "list": 2.7, "cards": 2.2, "text": 1.3][$0.text("kind")] ?? 1.0 }, free = size.height - top * 2 - 8 * CGFloat(parts.count - 1), unit = min(46, free / CGFloat(weights.reduce(0, +))); var py = y + top
      for (i, p) in parts.enumerated() { let h = unit * CGFloat(weights[i]); part(c, p.text("kind"), p.text("label", 44), at(x + pad, py, size.width - pad * 2, h), accent); py += h + 8 } }
    let nx = wide ? 44 : 44 + CGFloat(shots.count) * 217 + 12, ny: CGFloat = wide ? 138 + size.height + 26 : 128, nw = wide ? 440 : 980 - nx; let y1 = block(c, "Must feel great", [d.text("feel", 160)].filter { !$0.isEmpty }, own, nx, ny, nw, wide ? 120 : 190, size: 18); block(c, "Leave out", [d.text("skip", 160)].filter { !$0.isEmpty }, own, wide ? 520 : nx, wide ? ny : y1 + 6, nw, wide ? 120 : 170, size: 18)
    for (k, h) in colours.enumerated() { let x = (wide ? 44 : nx) + CGFloat(k) * (wide ? 116 : 62), y: CGFloat = wide ? 574 : 540; round(c, at(x, y, 50, 34), 5, fill: h, line: Self.ink, 1.5); c.text(String(format: "#%06X", h), font(Self.plain, 11), paint(Self.soft), x: x, y: 640 - y - 47) }
  }
  /// One piece of a screen, sketched.
  private func part(_ c: CGContext, _ kind: String, _ label: String, _ b: CGRect, _ accent: UInt32) {
    let grey: UInt32 = 0xe7e4dc, line: UInt32 = 0x9aa0a2; func words(_ t: String, _ q: CGRect, _ ink: UInt32, _ f: String = bookFont, _ s: CGFloat = 14, middle: Bool = false) { let h = min(q.height, s * 1.45); para(c, t, f, s, ink, CGRect(x: q.minX, y: q.midY - h / 2, width: q.width, height: h), middle: middle, least: 8) }
    switch kind {
    case "bar": round(c, b, 4, fill: accent); words(label, b.insetBy(dx: 9, dy: 2), 0xffffff)
    case "title": words(label, b, Self.ink, signFont, min(25, b.height * 0.8))
    case "button": round(c, b.insetBy(dx: 0, dy: max(0, (b.height - 38) / 2)), 8, fill: accent); words(label, b.insetBy(dx: 8, dy: 2), 0xffffff, middle: true)
    case "input": round(c, b.insetBy(dx: 1, dy: max(1, (b.height - 34) / 2)), 5, fill: 0xffffff, line: line, 1.5); words(label, b.insetBy(dx: 10, dy: 2), Self.soft, Self.plain, 13)
    case "image": round(c, b, 5, fill: grey); c.setStrokeColor(paint(line, 0.6)); c.setLineWidth(1.2); c.move(to: CGPoint(x: b.minX, y: b.minY)); c.addLine(to: CGPoint(x: b.maxX, y: b.maxY)); c.move(to: CGPoint(x: b.minX, y: b.maxY)); c.addLine(to: CGPoint(x: b.maxX, y: b.minY)); c.strokePath(); let w = min(b.width - 10, width(label, font(bookFont, 13)) + 14); round(c, CGRect(x: b.midX - w / 2, y: b.midY - 11, width: w, height: 22), 4, fill: 0xffffff); words(label, CGRect(x: b.midX - w / 2 + 5, y: b.midY - 11, width: w - 10, height: 22), Self.ink, bookFont, 13, middle: true)
    case "list": for k in 0..<3 { let h = b.height / 3, y = b.maxY - h * CGFloat(k + 1), s = min(h - 8, 20); round(c, CGRect(x: b.minX, y: y + (h - s) / 2, width: s, height: s), 4, fill: k == 0 ? accent : grey); if k == 0 { words(label, CGRect(x: b.minX + s + 9, y: y, width: b.width - s - 9, height: h), Self.ink, bookFont, 13) } else { round(c, CGRect(x: b.minX + s + 9, y: y + h / 2 - 3, width: (b.width - s - 9) * (k == 1 ? 0.8 : 0.6), height: 6), 3, fill: grey) } }
    case "cards": let n = b.width > 240 ? 3 : 2, w = (b.width - 8 * CGFloat(n - 1)) / CGFloat(n); for k in 0..<n { let q = CGRect(x: b.minX + (w + 8) * CGFloat(k), y: b.minY, width: w, height: b.height); round(c, q, 5, fill: grey); if k == 0 { words(label, q.insetBy(dx: 6, dy: 4), Self.ink, bookFont, 12.5, middle: true) } }
    case "tabs": c.fill(CGRect(x: b.minX, y: b.maxY - 1.5, width: b.width, height: 1.5), paint(line)); let t = label.split(whereSeparator: { ",/|·".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.prefix(4), n = max(1, t.count); for (k, l) in t.enumerated() { let w = b.width / CGFloat(n); words(l, CGRect(x: b.minX + w * CGFloat(k), y: b.minY, width: w, height: b.height - 3), k == 0 ? accent : Self.soft, bookFont, 11.5, middle: true) }
    default: let h = para(c, label, Self.plain, 13, Self.ink, b, least: 9); var y = b.maxY - h - 9; while y > b.minY + 4 { round(c, CGRect(x: b.minX, y: y, width: b.width * 0.85, height: 5), 2.5, fill: grey); y -= 12 } }
  }
  private func system(_ c: CGContext, _ d: [String: Any], _ own: UInt32) {
    var boxes = d.items("boxes", 8); let week = d.texts("week", 5), hard = d.text("hard", 220), side = !week.isEmpty || !hard.isEmpty, w: CGFloat = side ? 610 : 936; let levels = Array(Set(boxes.map { $0.number("row") })).sorted().prefix(4); if levels.count == 1 { for k in boxes.indices { boxes[k]["row"] = k * 3 / max(1, boxes.count) } }
    let rows = Array(Set(boxes.map { $0.number("row") })).sorted(), high = 490 / CGFloat(max(1, rows.count)); let arrows = d.items("arrows", 14); var level: [String: Int] = [:]; for b in boxes { level[b.text("id", 40)] = b.number("row") }; var place: [String: CGRect] = [:]
    for (i, r) in rows.enumerated() { let mine = boxes.filter { $0.number("row") == r }, n = CGFloat(mine.count), beside = arrows.contains { (a: [String: Any]) -> Bool in level[a.text("from", 40)] == r && level[a.text("to", 40)] == r && !a.text("label").isEmpty }; let gap: CGFloat = beside && n > 1 ? max(24, min(104, (w - n * 180) / (n - 1))) : 24, gaps: CGFloat = gap * (n - 1), bw: CGFloat = min(220, (w - gaps) / n), bh: CGFloat = min(88, high - 38), x0: CGFloat = 44 + (w - bw * n - gaps) / 2; for (k, b) in mine.enumerated() { place[b.text("id", 40)] = at(x0 + (bw + gap) * CGFloat(k), 112 + high * CGFloat(i) + (high - bh) / 2 - 6, bw, bh) } }
    var labels: [(String, CGPoint)] = []
    for a in arrows { guard let f = place[a.text("from", 40)], let t = place[a.text("to", 40)], f != t else { continue }
      let down = t.maxY < f.minY - 1, up = t.minY > f.maxY + 1, shift: CGFloat = up ? 16 : 0, p = down ? CGPoint(x: f.midX, y: f.minY) : up ? CGPoint(x: f.midX + shift, y: f.maxY) : CGPoint(x: t.midX > f.midX ? f.maxX : f.minX, y: f.midY), q = down ? CGPoint(x: t.midX, y: t.maxY) : up ? CGPoint(x: t.midX + shift, y: t.minY) : CGPoint(x: t.midX > f.midX ? t.minX : t.maxX, y: t.midY)
      let l = hypot(q.x - p.x, q.y - p.y), u = CGPoint(x: (q.x - p.x) / max(1, l), y: (q.y - p.y) / max(1, l)); c.setStrokeColor(paint(Self.ink)); c.setFillColor(paint(Self.ink)); c.setLineWidth(2.2); c.move(to: p); c.addLine(to: CGPoint(x: q.x - u.x * 9, y: q.y - u.y * 9)); c.strokePath(); c.move(to: q); for e: CGFloat in [-1, 1] { c.addLine(to: CGPoint(x: q.x - u.x * 12 - u.y * 5.5 * e, y: q.y - u.y * 12 + u.x * 5.5 * e)) }; c.closePath(); c.fillPath(); if !a.text("label").isEmpty { let t = a.text("label", 26), flat = !down && !up, tight = flat && width(t, font(bookFont, 13)) + 14 > l; var y: CGFloat = (p.y + q.y) / 2; if tight { y = f.maxY + 11 } else if flat { y += 13 }; labels.append((t, CGPoint(x: (p.x + q.x) / 2, y: y))) } }
    for b in boxes { guard let r = place[b.text("id", 40)] else { continue }; let first = b.number("row") == rows.first; round(c, r, first ? 40 : 7, fill: first ? own : 0xffffff, line: first ? own : Self.ink, 2.2); let ink: UInt32 = first ? 0xffffff : Self.ink, note = b.text("note", 60); para(c, b.text("name", 40), signFont, 23, ink, CGRect(x: r.minX + 10, y: note.isEmpty ? r.midY - 16 : r.midY - 4, width: r.width - 20, height: 30), middle: true, least: 13); if !note.isEmpty { para(c, note, Self.plain, 14.5, first ? 0xffffff : Self.soft, CGRect(x: r.minX + 10, y: r.minY + 8, width: r.width - 20, height: r.height / 2 - 8), middle: true, least: 10) } }
    for (t, p) in labels { let f = font(bookFont, 13), l = width(t, f) + 12; round(c, CGRect(x: p.x - l / 2, y: p.y - 10, width: l, height: 20), 4, fill: Self.paper); c.text(t, f, paint(own), x: p.x, y: p.y - 4.5, middle: true) }
    if side { c.fill(at(684, 112, 1.5, 496), paint(Self.rule)); let y = block(c, "First week", week, own, 708, 112, 272, hard.isEmpty ? 490 : 320, numbers: true); block(c, "The hard part", [hard].filter { !$0.isEmpty }, own, 708, max(y + 4, 380), 272, 230) }
  }
  private func plan(_ c: CGContext, _ d: [String: Any], _ own: UInt32) {
    let line = d.text("line", 140), steps = d.items("steps", 5), long = d.texts("where", 4).joined().count + d.text("who", 160).count + steps.map { $0.text("do", 130).count + 25 }.reduce(0, +), s: CGFloat = long < 330 ? 23 : long < 460 ? 20.5 : 18
    var y: CGFloat = 112; if !line.isEmpty { y += para(c, line, signFont, 60, own, at(44, y, 936, 136), least: 26) + 30 }; let y1 = block(c, "Who", [d.text("who", 160)].filter { !$0.isEmpty }, own, 44, y, 420, 150, size: s); block(c, "Where they are", d.texts("where", 4), own, 44, y1 + 8, 420, 610 - y1, size: s)
    if steps.isEmpty { return }; c.text("What to do", font(signFont, 21), paint(own), x: 510, y: 640 - y - 19); var q = y + 34; for i in steps { let h = min(84, (606 - q)); if h < 24 { break }; para(c, i.text("when", 20), signFont, s + 2, Self.ink, at(510, q, 104, 34), least: 13); let used = para(c, i.text("do", 130), Self.plain, s, Self.ink, at(624, q + 1, 356, h)); q += max(28, used) + 18; c.fill(at(510, q - 9, 470, 1.2), paint(Self.rule)) }
  }
  private func risks(_ c: CGContext, _ d: [String: Any]) {
    let list = d.items("risks", 5), x0: CGFloat = 84, y0: CGFloat = 118, s: CGFloat = 122, keep = d.text("keep", 160); let warm: [UInt32] = [0xd8e3c8, 0xecdfae, 0xf0c793, 0xe6a07a, 0xd2705a]; var full: [Int: Int] = [:]
    for i in 0..<3 { for j in 0..<3 { c.fill(at(x0 + CGFloat(i) * s, y0 + CGFloat(2 - j) * s, s - 4, s - 4), paint(warm[i + j])) } }
    c.text("how likely", font(bookFont, 15), paint(Self.soft), x: x0 + s * 1.5, y: 640 - y0 - 3 * s - 20, middle: true); c.saveGState(); c.translateBy(x: x0 - 14, y: 640 - y0 - 1.5 * s); c.rotate(by: .pi / 2); c.text("how bad", font(bookFont, 15), paint(Self.soft), x: 0, y: 0, middle: true); c.restoreGState()
    func number(_ k: Int, _ p: CGPoint) { c.setFillColor(paint(Self.ink)); c.fillEllipse(in: CGRect(x: p.x - 17, y: p.y - 17, width: 34, height: 34)); c.text("\(k + 1)", font(signFont, 23), paint(0xffffff), x: p.x, y: p.y - 7.5, middle: true) }
    var y: CGFloat = 114; let each = min(112, (keep.isEmpty ? 490 : 420) / CGFloat(list.count))
    for (k, r) in list.enumerated() { let i = clamp(r.number("likely"), 1, 3) - 1, j = clamp(r.number("bad"), 1, 3) - 1, n = full[i * 3 + j, default: 0]; full[i * 3 + j] = n + 1; number(k, CGPoint(x: x0 + CGFloat(i) * s + s / 2 - 2 + CGFloat([0, 32, -32, 0, 0][n]), y: 640 - y0 - CGFloat(2 - j) * s - s / 2 + 2 + CGFloat([0, 0, 0, 34, -34][n])))
      number(k, CGPoint(x: 506, y: 640 - y - 18)); let used = para(c, r.text("name", 80), signFont, 25, Self.ink, at(536, y + 2, 444, 32), least: 15); para(c, r.text("fix", 160), Self.plain, 17, Self.ink, at(536, y + used + 5, 444, each - used - 12)); y += each }
    if !keep.isEmpty { strip(c, "Keep", keep, at(488, 548, 492, 66), 0xd8e3c8, 0x2f6b45) }
  }
  private func decision(_ c: CGContext, _ d: [String: Any], _ own: UInt32) {
    let long = ["next", "other", "disagree", "risks", "costs"].map { d.texts($0, 4).joined().count + d.texts($0, 4).count * 16 }.reduce(0, +), size: CGFloat = long < 520 ? 22 : long < 760 ? 19.5 : 17
    let used = para(c, d.text("recommend", 260), signFont, 36, own, at(44, 106, 936, 120), least: 20), y = 106 + used + 26, h = 612 - y; block(c, "Next steps", d.texts("next", 4), own, 44, y, 296, h, size: size, numbers: true)
    func column(_ x: CGFloat, _ a: (String, String), _ b: (String, String)) { let e = block(c, a.0, d.texts(a.1, 4), own, x, y, 288, d.texts(b.1, 4).isEmpty ? h : h * 0.55, size: size - 1); block(c, b.0, d.texts(b.1, 4), own, x, e + 4, 288, 612 - e - 4, size: size - 1) }
    column(370, ("Also possible", "other"), ("Not agreed", "disagree")); column(690, ("Technical risks", "risks"), ("Costs and limits", "costs"))
  }
  static func hex(_ s: String) -> UInt32? { let t = s.trimmingCharacters(in: CharacterSet(charactersIn: "# ")); return t.count == 6 ? UInt32(t, radix: 16) : nil }
  private static func dark(_ c: UInt32) -> Bool { Double(c >> 16 & 255) * 0.3 + Double(c >> 8 & 255) * 0.59 + Double(c & 255) * 0.11 < 150 }
}

/// Reading what a model wrote, which may miss things or have the wrong type.
extension Dictionary where Key == String, Value == Any {
  func text(_ k: String, _ most: Int = 160) -> String { let s = (self[k] as? String) ?? (self[k] as? NSNumber)?.stringValue ?? "", t = s.replacingOccurrences(of: "[*_`]{1,2}(?=\\S)|(?<=\\S)[*_`]{1,2}", with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines); return t.count > most ? t.prefix(most) + "…" : t }
  func items(_ k: String, _ most: Int) -> [[String: Any]] { Array(((self[k] as? [Any]) ?? []).compactMap { ($0 as? [String: Any]) ?? ($0 as? String).map { ["name": $0] } }.prefix(most)) }
  func texts(_ k: String, _ most: Int) -> [String] { if let s = self[k] as? String, !s.isEmpty { return [text(k)] }; return Array(((self[k] as? [Any]) ?? []).compactMap { ["x": $0].text("x") }.filter { !$0.isEmpty }.prefix(most)) }
  func number(_ k: String) -> Int { (self[k] as? NSNumber)?.intValue ?? Int(text(k)) ?? 0 }
}

/// Words in a box, broken into lines from its top. They get smaller if they don't fit, and end in dots if even that is not enough. Returns how high they came out.
@discardableResult
func para(_ c: CGContext, _ t: String, _ name: String, _ size: CGFloat, _ ink: UInt32, _ box: CGRect, middle: Bool = false, least: CGFloat = 12) -> CGFloat {
  if t.isEmpty || box.width < 8 || box.height < 6 { return 0 }; var size = size, words = t
  func set() -> (CTFramesetter, CGFloat) {
    let p = NSMutableParagraphStyle(); p.alignment = middle ? .center : .natural; p.lineSpacing = 0; p.maximumLineHeight = size * 1.24
    let f = CTFramesetterCreateWithAttributedString(NSAttributedString(string: words, attributes: [.font: font(name, size), NSAttributedString.Key(kCTForegroundColorAttributeName as String): paint(ink), .paragraphStyle: p]))
    return (f, ceil(CTFramesetterSuggestFrameSizeWithConstraints(f, CFRange(), nil, CGSize(width: box.width, height: 5000), nil).height)) }
  var (f, high) = set(); while high > box.height && size > least { size -= 1; (f, high) = set() }
  while high > box.height && words.count > 6 { words = String(words.prefix(words.count * 9 / 10)).trimmingCharacters(in: .whitespaces) + "…"; (f, high) = set() }
  CTFrameDraw(CTFramesetterCreateFrame(f, CFRange(), CGPath(rect: CGRect(x: box.minX, y: box.maxY - max(box.height, high), width: box.width, height: max(box.height, high)), transform: nil), nil), c); return min(high, box.height)
}
