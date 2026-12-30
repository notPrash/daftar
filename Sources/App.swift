import AppKit
import QuartzCore
import SwiftUI
import simd

/// The window onto the office: draws it, and turns mouse and keys into walking, looking and hitting.
final class RoomView: NSView {
  let desk: Desk; private var office: Office { desk.office }
  private let metal = CAMetalLayer(); let labels = Labels(); var testHover: Target?; let speed = Speed(); private var link: CADisplayLink?, last: CFTimeInterval = 0, touched = CACurrentMediaTime(), stir = 0.0
  private(set) var captured = false; private var wasCaptured = false, downAt: NSPoint?, dragged = false, rolled: CGFloat = 0, pointer: Target?
  private let switches: NSHostingView<Switches>, tools: NSHostingView<Tools>, shout = NSHostingView(rootView: AnyView(EmptyView())); private var panel: NSHostingView<AnyView>?, shown = Spot.seat, shoutUntil = 0.0, finder: NSHostingView<AnyView>?, sheet: NSHostingView<AnyView>?, sheetOf = ""
  let hud = Hud(); private(set) lazy var gauge: SpeedView = { let v = SpeedView(self); v.isHidden = true; addSubview(v); return v }()

  init(_ d: Desk) {
    desk = d; var stand: () -> Void = {}; switches = NSHostingView(rootView: Switches(desk: d, radio: d.radio, stand: { stand() })); tools = NSHostingView(rootView: Tools(hud: hud)); super.init(frame: NSRect(x: 0, y: 0, width: 1280, height: 800)); stand = { [unowned self] in walk() }
    metal.device = d.r.device; metal.pixelFormat = .bgra8Unorm_srgb; metal.framebufferOnly = true; metal.isOpaque = true; metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB); wantsLayer = true; layer?.addSublayer(labels.root); layerContentsRedrawPolicy = .never
    for v in [tools, switches, shout] as [NSView] { addSubview(v) }; shout.isHidden = true; tools.isHidden = true
    d.note = { [unowned self] t in say(t) }; d.toRoom = { [unowned self] in window?.makeFirstResponder(self) }; d.heeded = { [unowned self] in heed() }; DispatchQueue.main.async { [weak self] in self?.heed() }; setAccessibilityElement(true); setAccessibilityRole(.group); setAccessibilityLabel("The office. Press Command K to go to a project.")
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeInKeyWindow, .inVisibleRect, .mouseMoved, .mouseEnteredAndExited, .cursorUpdate], owner: self))
    for n in [NSApplication.didResignActiveNotification, NSApplication.didBecomeActiveNotification] { NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] n in if n.name == NSApplication.didResignActiveNotification { self?.release() }; self?.touched = CACurrentMediaTime() } }
  }
  required init?(coder: NSCoder) { fatalError() }
  override func makeBackingLayer() -> CALayer { metal }
  private func heed() { speed.wish = .init(level: desk.wish.quality, fps: desk.wish.fps); if gauge.isHidden == desk.wish.gauge { gauge.isHidden = !desk.wish.gauge } }
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
  override func viewDidMoveToWindow() {
    link?.invalidate(); guard let w = window else { link = nil; return }
    link = displayLink(target: self, selector: #selector(tick)); link?.add(to: .main, forMode: .common)
    NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: w, queue: .main) { [weak self] _ in let hidden = !w.occlusionState.contains(.visible); self?.link?.isPaused = hidden; if hidden { self?.desk.speaker.ambience([:]); self?.desk.speaker.ambience([:]) } } // nobody looks, nothing is drawn
  }

  // ---- Every picture ----

  @objc private func tick(_ l: CADisplayLink) {
    let called = CACurrentMediaTime()
    let t = l.targetTimestamp, gap = t - last, dt = Float(min(0.1, max(0.001, gap))); last = t; if bounds.width < 10 { return }
    if panel == nil && office.onFoot > 0 || office.moving { stir = t }; let front = NSApp.isActive, lively = bench != nil || captured || office.flying || t - touched < 1.5 || t - stir < 0.8, best = Float(window?.screen?.maximumFramesPerSecond ?? 60), want = bench != nil ? 60 : speed.rate(lively: lively, front: front, reading: panel != nil && office.spot != .meeting, best: best)
    if l.preferredFrameRateRange.preferred != want { l.preferredFrameRateRange = CAFrameRateRange(minimum: max(6, want / 2), maximum: want, preferred: want) }
    if bench == nil { speed.judge(gap: gap, gpu: desk.r.gpuTime, now: t, asked: want, screen: l.duration, sharpest: window?.backingScaleFactor ?? 2) }; desk.r.mirrors = speed.mirrors; desk.r.busy = bench == nil && front && (t - touched < 1.2 || desk.r.gpuTime > 0.5 / Double(want)); office.fine = speed.fine; office.most = speed.bits

    let a = CACurrentMediaTime(), m1 = marks.beginInterval("think"); desk.flicker(); desk.seatMeeting(); advance(dt); marks.endInterval("think", m1)
    let b = CACurrentMediaTime(), m2 = marks.beginInterval("prepare"), scene = office.scene(); marks.endInterval("prepare", m2); let c = CACurrentMediaTime()
    let size = CGSize(width: (bounds.width * speed.scale).rounded(), height: (bounds.height * speed.scale).rounded()); if metal.drawableSize != size { metal.drawableSize = size; metal.contentsScale = speed.scale }
    guard let d = metal.nextDrawable() else { return }; let e = CACurrentMediaTime()
    if let bench { bench.think.append(b - a); bench.prepare.append(c - b); bench.wait.append(e - c); bench.gpu.append(desk.r.gpuTime); d.addPresentedHandler { [weak bench] q in bench?.shown(q.presentedTime) } }
    speed.think = mix(speed.think, b - a, 0.1); speed.prepare = mix(speed.prepare, c - b, 0.1); speed.wait = mix(speed.wait, e - c, 0.1); (speed.people, speed.walking) = (office.inSight, office.onFoot)
    if let bench { bench.ticks.append((called, called - l.timestamp, desk.r.gpuTime, desk.r.stage.isBaking, e - called)) }; let m3 = marks.beginInterval("draw"); desk.r.draw(scene, on: d.texture) { $0.present(d, atTime: l.targetTimestamp) }; // shown at fixed moments, so the rhythm stays even on every screen
    marks.endInterval("draw", m3); bench?.draw.append(CACurrentMediaTime() - e); work = max(work, c - a); count(t)
  }
  var bench: Bench? // the test drive, when there is one
  /// With DAFTAR_LOG set, writes down how smooth it runs.
  private let logFile = ProcessInfo.processInfo.environment["DAFTAR_LOG"]; private var work = 0.0, frames = 0, slowest = 0.0, since = 0.0, before = 0.0, gpu = 0.0
  private func count(_ t: Double) {
    guard let logFile else { return }; let now = CACurrentMediaTime(); if before > 0 { slowest = max(slowest, now - before) }; before = now; frames += 1; gpu += desk.r.gpuTime; if since == 0 { since = now; frames = 0; gpu = 0; slowest = 0 }; if now - since < 2 { return }
    let l = String(format: "%.0f pictures/s, longest gap %.0f ms, longest thinking %.0f ms, gpu %.1f ms, dots x%.2f, %@, people %d, flipped %@, power saving %@\n", Double(frames) / (now - since), slowest * 1000, work * 1000, gpu / Double(max(1, frames)) * 1000, speed.scale, "\(office.spot)".prefix(12) as CVarArg, office.people.count, layer!.isGeometryFlipped ? "yes" : "no", ProcessInfo.processInfo.isLowPowerModeEnabled ? "on" : "off")
    if let h = FileHandle(forWritingAtPath: logFile) { h.seekToEndOfFile(); h.write(Data(l.utf8)); try? h.close() } else { try? l.write(toFile: logFile, atomically: false, encoding: .utf8) }; frames = 0; slowest = 0; work = 0; since = now; gpu = 0
  }
  /// One step of the office and of everything laid over it. Also used by the checks, which have no screen.
  func advance(_ dt: Float) {
    office.aspect = Float(bounds.width / max(1, bounds.height)); office.calm = desk.wish.still || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion; desk.listen(NSApp?.isActive == true)
    let c = Calendar.current.dateComponents([.hour, .minute, .second], from: Date()); office.clock = (Float(c.hour! % 12), Float(c.minute!), Float(c.second!)); office.step(dt)
    let at: V2? = captured ? V2(0, 0) : pointerAt(); let free = office.spot == .seat || office.spot == .walk; pointer = at.flatMap { free || office.spot == .meeting ? office.pick($0) : nil }
    if case .thing = pointer, office.tool != .hands { pointer = nil }; office.hover = finder != nil ? found : free && chosen != nil ? .project(chosen!) : free && office.held == nil ? pointer : nil
    if let t = testHover { office.hover = t }; if case let .project(id) = office.hover { desk.learn(id) }
    office.aside = desk.finding && bounds.width > 800 ? -Float(484 / bounds.width) : 0; layoutPanels(); hud.walking = office.spot == .walk; if hud.tool != office.tool { hud.tool = office.tool }; if hud.captured != captured { hud.captured = captured }
    labels.update(self, desk, office.hover, captured)
  }
  private func pointerAt() -> V2? {
    guard let w = window, w.isKeyWindow, bounds.width > 0 else { return nil }; let p = convert(w.mouseLocationOutsideOfEventStream, from: nil); if !bounds.contains(p) || hitTest(superview?.convert(p, from: self) ?? p) !== self { return nil }
    return V2(Float(p.x / bounds.width) * 2 - 1, 1 - Float(p.y / bounds.height) * 2)
  }
  func say(_ t: String) { shout.rootView = AnyView(Painted(text: t, size: 40, ink: 0xffd84a, shade: 0x7a1410, lines: 2).padding(10)); shout.isHidden = false; shout.alphaValue = 1; shoutUntil = office.now + 3.2 }

  // ---- Panels ----

  private var found: Target?, sizedFor = "", sized = (NSSize.zero, NSSize.zero)
  /// Shows every kind of panel once where nobody sees it. The first time costs up to 70 ms, later ones much less.
  func warm(_ done: @escaping () -> Void) {
    var all: [Spot] = [.laptop(desk.list.first?.id ?? "/"), .helper, .meeting, .letter, .radio], boards = false; func next() {
      let last = all.isEmpty; if last { if boards { done(); return }; boards = true }; guard let v = last ? AnyView(Entrance(desk: desk) { _ in }) : content(all.removeLast()) else { done(); return }; let h = NSHostingView(rootView: v); h.frame = bounds; h.alphaValue = 0; addSubview(h, positioned: .below, relativeTo: nil); h.layoutSubtreeIfNeeded(); if let r = h.bitmapImageRepForCachingDisplay(in: NSRect(x: 0, y: 0, width: 600, height: 400)) { h.cacheDisplay(in: NSRect(x: 0, y: 0, width: 600, height: 400), to: r) }; h.removeFromSuperview(); DispatchQueue.main.async(execute: next) }
    next()
  }
  private func layoutPanels() {
    let w = bounds.width, h = bounds.height, s = office.spot, there = { if case .laptop = s { return office.arrived >= 1 }; return office.arrived > 0.85 }()
    if shown != s { shown = s; if let p = panel { panel = nil; NSAnimationContext.runAnimationGroup({ $0.duration = 0.12; p.animator().alphaValue = 0 }) { p.removeFromSuperview() } }; if s == .seat || s == .walk { window?.makeFirstResponder(self); if s == .walk && wasCaptured { capture() } } }
    if panel == nil, there, let v = content(s) { let p = NSHostingView(rootView: v); p.sizingOptions = []; p.alphaValue = 0; p.setAccessibilityElement(false); addSubview(p); panel = p; place(p, s); NSAnimationContext.runAnimationGroup { $0.duration = 0.16; p.animator().alphaValue = 1 } }
    if let p = panel { place(p, s) }
    if let w = window, w.firstResponder === w { w.makeFirstResponder(self) } // a field that was closed leaves the keyboard to nobody
    let show = s == .meeting && desk.enlarged ? desk.meeting.onScreen?.sheet : nil, key2 = show?.json ?? ""
    if key2 != sheetOf { sheetOf = key2; sheet?.removeFromSuperview(); sheet = nil; if let show { let v = NSHostingView(rootView: AnyView(SheetView(sheet: show) { [weak self] in self?.desk.enlarged = false })); v.sizingOptions = []; addSubview(v); sheet = v; window?.makeFirstResponder(self) } }
    if let v = sheet, v.frame != bounds { v.frame = bounds }
    if desk.finding && finder == nil { release(); let f = NSHostingView(rootView: AnyView(Entrance(desk: desk) { [weak self] id in self?.found = id.map { .project($0) } })); f.sizingOptions = []; addSubview(f); finder = f } else if !desk.finding, let f = finder { f.removeFromSuperview(); finder = nil; found = nil; if panel == nil { window?.makeFirstResponder(self) } }
    if gauge.isHidden == false { gauge.setFrameOrigin(NSPoint(x: w - gauge.frame.width - 14, y: 40)) }
    if let f = finder { f.frame = NSRect(x: min(44, (w - 440) / 2), y: 58, width: 440, height: min(h - 170, 66 + CGFloat(max(1, desk.list.count)) * 44)) }
    let key = "\(s)\(w)\(h)\(captured)\(hud.tool)"; if key != sizedFor { sizedFor = key; sized = (switches.fittingSize, tools.fittingSize) }; let sw = sized.0; switches.frame = NSRect(x: (w - sw.width) / 2, y: h - sw.height - 14, width: sw.width, height: sw.height); switches.isHidden = captured || !(s == .seat || s == .walk || s == .radio) || w < sw.width
    let ts = sized.1; tools.isHidden = s != .walk; tools.frame = NSRect(x: 20, y: (switches.isHidden ? h : switches.frame.minY) - ts.height - 12, width: ts.width, height: ts.height)
    if !shout.isHidden { let q = shout.fittingSize; shout.frame = NSRect(x: (w - q.width) / 2, y: 54, width: q.width, height: q.height); let left = shoutUntil - office.now; shout.alphaValue = min(1, max(0, left * 2.5)); if left <= 0 { shout.isHidden = true } }
  }
  private func content(_ s: Spot) -> AnyView? {
    switch s { case .seat, .walk: return nil; case let .laptop(id): return AnyView(LaptopScreen(desk: desk, id: id, agent: desk.agent(id))); case .helper: return AnyView(HelperPanel(desk: desk, agent: desk.helper)); case .meeting: return AnyView(Register(desk: desk, meeting: desk.meeting, talker: desk.talker)); case .letter: return AnyView(Letter(desk: desk).padding(30)); case .radio: return AnyView(RadioPanel(radio: desk.radio, close: { [weak self] in self?.desk.close() })) }
  }
  private func place(_ p: NSView, _ s: Spot) {
    let w = bounds.width, h = bounds.height, wide = w / h > 1.15; var f = NSRect.zero
    switch s {
    case let .laptop(id): if let b = office.screenBox(id) { f = NSRect(x: CGFloat(b.low.x) * w, y: (1 - CGFloat(b.high.y)) * h, width: CGFloat(b.high.x - b.low.x) * w, height: CGFloat(b.high.y - b.low.y) * h) }
    case .helper: f = wide ? NSRect(x: w * 0.44, y: 26, width: min(720, w * 0.54), height: h - 48) : NSRect(x: 14, y: h * 0.3, width: w - 28, height: h * 0.7 - 14)
    case .meeting: let q = min(1240, w - 24), t = desk.whole ? h - 48 : min(h * 0.64, max(332, min(h * 0.45, 420))); f = NSRect(x: (w - q) / 2, y: h - t - 10, width: q, height: t); if !desk.whole { office.covered = Float((t - 18) / h) }
    case .letter: let q = min(w - 20, 600); f = NSRect(x: (w - q) / 2, y: max(4, (h - 640) / 2), width: q, height: min(h - 8, 640))
    case .radio: let q = min(w - 40, 740), t: CGFloat = desk.radio.station == .songs ? 340 : 152; f = NSRect(x: (w - q) / 2, y: h - t - 116, width: q, height: t)
    default: break }
    f = f.integral; if p.frame != f { p.frame = f }
  }

  // ---- Mouse ----

  private var taken = false // the real pointer is only taken while this window is in front
  func capture() { if captured { return }; captured = true; touched = CACurrentMediaTime(); if window?.isKeyWindow == true && NSApp.isActive { taken = true; CGAssociateMouseAndMouseCursorPosition(0); NSCursor.hide() } }
  func release() { if !captured { return }; captured = false; office.using = false; office.pressed = []; if taken { taken = false; CGAssociateMouseAndMouseCursorPosition(1); NSCursor.unhide() } }
  func walk() { desk.go(.walk); wasCaptured = true; capture() }
  private func open(_ t: Target) { if case .thing = t {} else { wasCaptured = captured; if t != .kettle { release() } }; desk.open(t) }

  override func mouseMoved(with e: NSEvent) { touched = CACurrentMediaTime(); chosen = nil; if captured { office.turn(Float(e.deltaX), Float(e.deltaY)) } else { (pointer == nil ? NSCursor.arrow : .pointingHand).set() } }
  override func cursorUpdate(with e: NSEvent) { (pointer == nil ? NSCursor.arrow : .pointingHand).set() }
  override func mouseDown(with e: NSEvent) {
    touched = CACurrentMediaTime(); downAt = nil; if !captured && hitTest(superview?.convert(e.locationInWindow, from: nil) ?? e.locationInWindow) !== self { return } // an empty part of a panel is not the room behind it
    window?.makeFirstResponder(self); downAt = convert(e.locationInWindow, from: nil); dragged = false
    if captured { if office.held != nil { office.drop(office.held!.b.heavy ? 10 : 15) } else if office.tool == .hands { if let t = office.pick(V2(0, 0)) { open(t) } } else { office.using = true } }
  }
  override func mouseDragged(with e: NSEvent) { touched = CACurrentMediaTime(); if captured { office.turn(Float(e.deltaX), Float(e.deltaY)); return }; if let d = downAt { let p = convert(e.locationInWindow, from: nil); if !dragged && hypot(p.x - d.x, p.y - d.y) > 4 { dragged = true }; if dragged { office.turn(Float(-e.deltaX), Float(-e.deltaY)) } } }
  override func mouseUp(with e: NSEvent) {
    office.using = false; defer { downAt = nil }; if captured || dragged || downAt == nil { return }
    switch office.spot {
    case .seat: if let t = target(e) { open(t) }
    case .walk: if let t = target(e) { open(t) } else { capture() }
    case .meeting: if desk.enlarged { desk.enlarged = false } else if let p = convertToNDC(e), !desk.meeting.minutes.entries.isEmpty { if office.onScreen(p), desk.meeting.onScreen != nil { desk.enlarged = true } else if let k = office.member(p) { desk.asking = k } }
    case .laptop, .letter, .radio, .helper: desk.close() }
  }
  private func target(_ e: NSEvent) -> Target? { let t = convertToNDC(e).flatMap { office.pick($0) }; if case .thing = t, office.tool != .hands { return nil }; return t }
  private func convertToNDC(_ e: NSEvent) -> V2? { let p = convert(e.locationInWindow, from: nil); return V2(Float(p.x / bounds.width) * 2 - 1, 1 - Float(p.y / bounds.height) * 2) }
  override func rightMouseDown(with e: NSEvent) { if captured { office.drop(2) } }
  override func scrollWheel(with e: NSEvent) { touched = CACurrentMediaTime()
    if office.spot == .seat { office.turn(Float(-e.scrollingDeltaX) * 1.4, Float(-e.scrollingDeltaY) * 1.4) } else if office.spot == .walk { rolled += e.scrollingDeltaY; if abs(rolled) > (e.hasPreciseScrollingDeltas ? 45 : 0.9) { let n = Office.Tool.allCases.count; office.choose(Office.Tool(rawValue: (office.tool.rawValue + (rolled < 0 ? 1 : n - 1)) % n)!); rolled = 0 } } }
  override func magnify(with e: NSEvent) { touched = CACurrentMediaTime(); office.zoom = clamp(office.zoom * Float(1 + e.magnification), 1, 4.5) }

  // ---- Keys ----

  /// From your chair the arrow keys go from person to person, and Return opens their laptop.
  private var chosen: String?
  private func choose(_ way: V2) {
    let all = office.people.values.compactMap { p -> (Person, V2)? in p.away ? nil : office.seen(p.top).flatMap { abs($0.x) < 0.98 && abs($0.y) < 0.98 ? (p, V2($0.x * office.aspect, $0.y)) : nil } }, from = all.first { $0.0.data.id == chosen }?.1
    let next = all.filter { $0.0.data.id != chosen }.map { q -> (Person, Float) in guard let from else { return (q.0, simd_length(q.1)) }; let d = q.1 - from, along = simd_dot(d, way); return (q.0, along < 0.012 ? .infinity : along + simd_length(d - way * along) * 2.4) }.filter { $0.1.isFinite }.min { $0.1 < $1.1 }?.0
    if let next { chosen = next.data.id; NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [.announcement: "\(next.data.name), \(labels.state(next.data))", .priority: NSAccessibilityPriorityLevel.high.rawValue]) }
  }

  private static let moves: [UInt16: String] = [13: "forward", 126: "forward", 1: "back", 125: "back", 0: "left", 123: "left", 2: "right", 124: "right"]
  override func keyDown(with e: NSEvent) {
    touched = CACurrentMediaTime(); if e.modifierFlags.contains(.command) || e.modifierFlags.contains(.control) { return super.keyDown(with: e) }; let seated = office.spot == .seat, free = seated || office.spot == .walk
    if e.keyCode == 53 { goBack(); return }
    if office.spot == .meeting, !desk.meeting.minutes.entries.isEmpty { // 1 to 7: a person; Return: the floor; arrows: turn the page
      let t = desk.meeting.turns, at = desk.meeting.shown.flatMap { s in t.firstIndex { $0.id == s.id } } ?? t.count
      if let n = e.characters?.first?.wholeNumberValue, (1...7).contains(n) { desk.asking = n - 1; return }; if e.keyCode == 36, desk.asking >= 0 { let k = desk.asking; desk.asking = -1; desk.meeting.give(k, k == Meeting.chair && !desk.meeting.heard.isEmpty ? .conclude : .floor); return }
      if e.keyCode == 123, at > 0 { desk.meeting.reading = t[at - 1].id; return }; if e.keyCode == 124 { desk.meeting.reading = at + 1 < t.count ? t[at + 1].id : nil; return }
    }
    if seated, (123...126).contains(e.keyCode) { choose([V2(-1, 0), V2(1, 0), V2(0, -1), V2(0, 1)][Int(e.keyCode) - 123]); return }
    if seated, let id = chosen, e.keyCode == 36 || e.keyCode == 49 { chosen = nil; open(.project(id)); return }
    if free, let m = Self.moves[e.keyCode] { if seated { if e.isARepeat || e.keyCode > 100 { return }; walk() }; office.pressed.insert(m); return }; if e.isARepeat { return }
    if office.spot == .walk, let c = e.characters?.first, let n = c.wholeNumberValue, let t = Office.Tool(rawValue: n - 1) { office.choose(t); return }
    switch e.charactersIgnoringModifiers?.lowercased() {
    case "e" where office.spot == .walk: if office.held != nil { office.drop(2) } else if let t = office.pick(captured ? V2(0, 0) : pointerAt() ?? V2(0, 0)) { open(t) }
    case "n" where free: open(.letter); case "c" where free: open(.helper); case "m" where free: open(.meeting); case "r" where free: open(.radio); case "t" where free: desk.open(.kettle); case "x" where office.spot == .walk: release(); desk.go(.seat)
    default: super.keyDown(with: e) }
  }
  override func keyUp(with e: NSEvent) { if let m = Self.moves[e.keyCode] { office.pressed.remove(m) } }
  override func flagsChanged(with e: NSEvent) { if e.modifierFlags.contains(.shift) { office.pressed.insert("run") } else { office.pressed.remove("run") }; if e.modifierFlags.contains(.command) { office.pressed = [] } } // macOS never reports keys going up while Command is held
  /// Esc in a text field means the same as Esc in the room.
  static func leave(from v: NSView) { var q: NSView? = v; while let x = q { if let r = x as? RoomView { r.goBack(); return }; q = x.superview } }
  /// To the next text field of the same panel. SwiftUI does not link our own fields.
  static func next(after v: NSView) {
    var top = v; while let s = top.superview, !(s is RoomView) { top = s }; var all: [NSView] = []; func look(_ x: NSView) { if x is Writing.Field || (x as? NSTextField)?.isEditable == true { all.append(x) }; x.subviews.forEach(look) }; look(top)
    if let i = all.firstIndex(of: v), all.count > 1 { v.window?.makeFirstResponder(all[(i + 1) % all.count]) }
  }
  func goBack() { touched = CACurrentMediaTime(); if desk.finding { desk.finding = false } else if captured { release() } else if chosen != nil { chosen = nil } else if office.spot == .walk { desk.go(.seat) } else if office.spot == .meeting && desk.stepBack() {} else if office.spot != .seat { desk.close() } else { office.zoom = 1 } }
}

final class Hud: ObservableObject { @Published var tool = Office.Tool.hands; @Published var captured = false; var walking = false }
/// What you can hold while you walk.
struct Tools: View { @ObservedObject var hud: Hud
  var body: some View { VStack(alignment: .leading, spacing: 5) {
    ForEach(Office.Tool.allCases, id: \.self) { t in HStack(spacing: 7) { Text("\(t.rawValue + 1)").font(words(12, true)).opacity(0.75).frame(width: 12); Text(t.name).font(sign(hud.tool == t ? 23 : 17)).foregroundStyle(hud.tool == t ? Color(0xffd84a) : .white) } }
    Text(hud.captured ? (hud.tool == .hands ? "Click anyone to see their laptop. Esc frees the mouse." : "Click to use it, E to talk. Esc frees the mouse.") : "Click the floor to look around again").font(words(12)).padding(.top, 4)
  }.foregroundStyle(.white).shadow(color: .black, radius: 2, x: 0, y: 1).fixedSize() } }

/// Text in the middle of its bubble; plain text layers write it at the top.
final class Bubble: CATextLayer {
  var drop: CGFloat = 0
  override init() { super.init() }
  override init(layer: Any) { super.init(layer: layer); drop = (layer as? Bubble)?.drop ?? 0 }
  required init?(coder: NSCoder) { fatalError() }
  override func draw(in c: CGContext) { c.saveGState(); c.translateBy(x: 0, y: contentsAreFlipped() ? drop : -drop); super.draw(in: c); c.restoreGState() }
}
/// Name plates and speech bubbles, as plain layers so that moving them costs nothing.
final class Labels {
  let root = CALayer(); private var pool: [Bubble] = [], plate = CALayer(), status = Bubble(), dot = CALayer(), key = "", plates: [String: CGImage] = [:]
  private let font = NSFont(name: bookFont, size: 13) ?? .boldSystemFont(ofSize: 13)
  init() { root.addSublayer(plate); root.addSublayer(status); root.addSublayer(dot); root.zPosition = 1; status.contentsScale = 2; status.drop = 2; status.alignmentMode = .center; status.backgroundColor = CGColor(srgbRed: 0.05, green: 0.04, blue: 0.04, alpha: 0.86); dot.backgroundColor = .white; dot.cornerRadius = 2.5; dot.shadowOpacity = 0.8; dot.shadowRadius = 1.5; dot.shadowOffset = .zero }
  /// Words broken into lines here, because a text layer breaks them differently from how they are measured.
  private var cuts: [String: (text: NSAttributedString, size: CGSize)] = [:]
  private func broken(_ words: String, attributes a: [NSAttributedString.Key: Any]) -> (text: NSAttributedString, size: CGSize) {
    let f = a[.font] as! NSFont, key = "\((f.pointSize * 4).rounded())\((a[.foregroundColor] as! NSColor).hash)\(words)"; if let c = cuts[key] { return c }
    let all = NSAttributedString(string: words, attributes: a), t = CTTypesetterCreateWithAttributedString(all); var i = 0, lines: [String] = []
    while i < all.length { let n = max(1, CTTypesetterSuggestLineBreak(t, i, 210)); lines.append((words as NSString).substring(with: NSRange(location: i, length: n)).trimmingCharacters(in: .whitespacesAndNewlines)); i += n }
    let text = NSAttributedString(string: lines.joined(separator: "\n"), attributes: a), wide = lines.map { NSAttributedString(string: $0, attributes: a).size().width }.max() ?? 0, size = CGSize(width: ceil(wide), height: ceil(text.size().height)); if cuts.count > 300 { cuts = [:] }; cuts[key] = (text, size); return (text, size)
  }
  static let short: [Noun: (String, String)] = [.helper: ("Assistant", "Ask Claude anything"), .meeting: ("Meeting room", "Talk an idea through with seven people"), .letter: ("New project", "Write an appointment letter"), .radio: ("Radio", "Play some music"), .kettle: ("Chai", "Tea for everyone")]
  enum Noun { case helper, meeting, letter, radio, kettle }
  func state(_ p: Project) -> String { p.needsYou ? "waiting for your yes or no" : p.trouble != nil ? "stopped: \(p.trouble!.prefix(44))" : p.status == .working ? "typing now" : p.newHire ? "waiting for a first task" : p.status == .asleep ? "asleep since \(ago(p.last))" : "last worked \(ago(p.last))" }
  private func picture(_ name: String) -> CGImage { if let i = plates[name] { return i }; let c = CGContext(data: nil, width: 486, height: 160, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!; shopBoard(name, c, CGRect(x: 0, y: 0, width: 486, height: 160)); let i = c.makeImage()!; plates[name] = i; return i }

  func update(_ v: NSView, _ desk: Desk, _ hover: Target?, _ captured: Bool) {
    CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }; let o = desk.office, w = v.bounds.width, h = v.bounds.height; root.frame = v.bounds
    func at(_ p: V3) -> CGPoint? { o.seen(p).map { CGPoint(x: CGFloat($0.x + 1) / 2 * w, y: CGFloat(1 - $0.y) / 2 * h) } }
    dot.isHidden = !captured; dot.frame = CGRect(x: w / 2 - 2.5, y: h / 2 - 2.5, width: 5, height: 5)

    // Whoever you point at, however far away: their board, big enough to read.
    var name = "", line = "", spot: V3?
    switch hover { case let .project(id): if let p = o.people[id], o.now >= p.quiet { name = p.data.name; line = state(p.data); spot = p.top }
    case .helper: (name, line) = Self.short[.helper]!; spot = o.helper.top; case .meeting: (name, line) = Self.short[.meeting]!; spot = Place.meetingTable + V3(0, 1.5, 0); case .letter: (name, line) = Self.short[.letter]!; spot = o.padAt + V3(0, 0.05, 0); case .radio: (name, line) = Self.short[.radio]!; spot = Place.radio + V3(0, 0.35, 0); case .kettle: (name, line) = Self.short[.kettle]!; spot = V3(4.55, 1.15, 9.18)
    case let .thing(k): if o.things.indices.contains(k) { name = ""; line = "Pick up the \(o.things[k].name)"; spot = o.things[k].b.at + V3(0, 0.15, 0) }; case nil: break }
    if let s = spot, let p = at(s) { let size = CGSize(width: 170, height: 56), y = min(max(p.y - 14, name.isEmpty ? 30 : 88), h - 30), x = min(max(p.x, 95), w - 95); plate.isHidden = name.isEmpty; if !name.isEmpty { plate.contents = picture(name); plate.frame = CGRect(x: x - size.width / 2, y: y - size.height - 21, width: size.width, height: size.height) }
      let text = NSAttributedString(string: line, attributes: [.font: NSFont(name: bookFont, size: 12) ?? font, .foregroundColor: NSColor.white]); if key != line { key = line; status.string = text }; let l = max(name.isEmpty ? 0 : 170, text.size().width + 14); status.frame = CGRect(x: x - l / 2, y: y - 21, width: l, height: 20); status.isHidden = false } else { plate.isHidden = true; status.isHidden = true; key = "" }

    // What people say.
    var n = 0, taken: [CGRect] = []
    func bubble(_ words: String, _ p: V3, asks: Bool = false, stuck: Bool = false) {
      let d = simd_length(p - o.cam.at); guard var q = at(p) ?? (asks || stuck ? CGPoint(x: w - 120, y: 90) : nil) else { return }; if asks || stuck { q.x = min(max(q.x, 90), w - 90); q.y = min(max(q.y, 74), h - 120) } else if q.x < -40 || q.x > w + 40 || q.y < 0 || q.y > h { return }
      if n == pool.count { let t = Bubble(); t.drop = 4.5; t.contentsScale = 2; t.isWrapped = true; t.alignmentMode = .center; t.cornerRadius = 9; t.shadowOpacity = 0.35; t.shadowRadius = 4; t.shadowOffset = CGSize(width: 0, height: 2); root.insertSublayer(t, at: 0); pool.append(t) }
      let t = pool[n]; n += 1; let size = CGFloat(clamp(17 - d * 0.35, 11.5, 14)), s = NSMutableParagraphStyle(); s.alignment = .center; let a = broken(words, attributes: [.font: font.withSize(size), .foregroundColor: stuck ? NSColor.white : asks ? NSColor(srgbRed: 0.1, green: 0.07, blue: 0.03, alpha: 1) : NSColor(srgbRed: 0.08, green: 0.08, blue: 0.1, alpha: 1), .paragraphStyle: s])
      let wide = a.size.width + 18, tall = a.size.height + 9; if (t.string as? NSAttributedString) !== a.text { t.string = a.text }; t.backgroundColor = stuck ? CGColor(srgbRed: 0.7, green: 0.15, blue: 0.12, alpha: 1) : asks ? CGColor(srgbRed: 1, green: 0.77, blue: 0.24, alpha: 1) : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.95); t.isHidden = false; var f = CGRect(x: q.x - wide / 2, y: q.y - tall - 6, width: wide, height: tall); f.origin.x = min(max(f.minX, 6), w - wide - 6); for _ in 0..<6 { guard let x = taken.first(where: { $0.insetBy(dx: -2, dy: -2).intersects(f) }) else { break }; f.origin.y = x.minY - tall - 4 }; if f.minY < 2 { t.isHidden = true } else { taken.append(f); t.frame = f }
    }
    let quiet = !(o.spot == .seat || o.spot == .walk)
    if !quiet { for p in o.everyone.filter({ $0.seen }).sorted(by: { simd_length($0.b.at - o.cam.at) < simd_length($1.b.at - o.cam.at) }) {
      let d = p.data, far = simd_length(p.b.at - o.cam.at), speaks = o.now < p.quiet; if hover == .project(d.id) && !speaks { continue }; if n > 9 { break }
      if !speaks && !d.needsYou && !d.finished && d.trouble == nil && d.doing == nil && far > 5.5 { continue }; if !d.needsYou && (d.trouble == nil || speaks) && (speaks && far > 17 || o.place.hidden(o.cam.at, p.top)) { continue } // too far to hear, or behind a wall
      if speaks { bubble(p.words, p.top) } else if d.needsYou { bubble("\(d.name): yes or no?", p.top, asks: true) } else if d.trouble != nil { bubble("\(d.name) is stuck. Come and look.", p.top, stuck: true) } else if d.finished { bubble("Done. Come and look.", p.top) } else if let x = d.doing, far < 14 { bubble(x, p.top) } else if far < 5.5 && p.mode == .sitting && (p.doing == .asleep || p.isProject && d.status == .asleep && o.now > p.wake) { bubble("z z z", p.top) } } }
    if o.spot == .meeting && !desk.enlarged { let m = desk.meeting, free = m.floor == nil; for (k, p) in o.team.enumerated().sorted(by: { o.now < $0.1.quiet && o.now >= $1.1.quiet }) { if o.now < p.quiet { bubble(p.words, p.top) } else if p.thinking && desk.talker.who == nil { bubble(m.looking != nil ? "looking it up…" : "hmm…", p.top) } else if free || p.hasFloor || k == desk.asking { bubble(Meeting.team[k].name, p.top) } } }
    for t in pool.dropFirst(n) { t.isHidden = true }
  }
}

/// What you see while the office is being built.
struct Opening: View { @State private var since = Date()
  var body: some View { GeometryReader { g in ZStack { VStack(spacing: 0) { Color(0xe9dfc8).frame(height: g.size.height * 0.58); Color(0x6b2a22).frame(height: 5); Color(0x5c7f6d) }
    VStack(spacing: 26) { TimelineView(.animation(minimumInterval: 1 / 30)) { t in Canvas { c, s in c.translateBy(x: s.width / 2, y: s.height / 2); c.rotate(by: .radians(t.date.timeIntervalSince(since) * 4)); for _ in 0..<3 { c.rotate(by: .degrees(120)); c.fill(Path(roundedRect: CGRect(x: 14, y: -9, width: 62, height: 18), cornerRadius: 5), with: .color(Color(0x6d4a30))) }; c.fill(Path(ellipseIn: CGRect(x: -17, y: -17, width: 34, height: 34)), with: .color(Color(0x3f2a1c))) } }.frame(width: 160, height: 160); Painted(text: "DAFTAR", size: 58, ink: 0xb3261e, shade: 0xf6d9a0, lines: 1); Text("Opening the office").font(words(15, true)).foregroundStyle(Color(0xf5efdf)) } } }.accessibilityLabel("Daftar is opening") } }

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
  private(set) var desk: Desk!, room: RoomView!, window: NSWindow!
  func makeWindow(_ v: NSView) { window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 800), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false); window.title = "Daftar"; window.titleVisibility = .hidden; window.titlebarAppearsTransparent = true; window.minSize = NSSize(width: 760, height: 540); window.contentView = v; window.collectionBehavior = .fullScreenPrimary; window.delegate = self; window.isReleasedWhenClosed = false; window.appearance = NSAppearance(named: .darkAqua); window.backgroundColor = .black; window.acceptsMouseMovedEvents = true }
  /// Everything at once, for the checks.
  func build() { desk = Desk(); room = RoomView(desk); makeWindow(room) }
  func applicationDidFinishLaunching(_ n: Notification) {
    let curtain = NSHostingView(rootView: Opening()); curtain.sizingOptions = []; makeWindow(curtain); menus(); if !window.setFrameUsingName("office") { window.center() }; window.setFrameAutosaveName("office"); window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
    DispatchQueue.global(qos: .userInitiated).async { let d = Desk(); d.firstLight(); DispatchQueue.main.async { [self] in // the window is there at once; the office is built behind this curtain
      desk = d; room = RoomView(d); let whole = NSView(frame: curtain.frame); window.contentView = whole; for v in [room!, curtain] as [NSView] { v.frame = whole.bounds; v.autoresizingMask = [.width, .height]; whole.addSubview(v) }; d.begin()
      room.warm { [self] in window.makeFirstResponder(room); NSAnimationContext.runAnimationGroup({ $0.duration = 0.45; curtain.animator().alphaValue = 0 }) { curtain.removeFromSuperview() } } } }
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
  func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply {
    guard desk != nil else { return .terminateNow }
    var who = desk.busyNames; if desk.helper.busy { who.append("Your assistant") }; if desk.meeting.busy { who.append("The meeting") }; if who.isEmpty { return .terminateNow }
    room.release(); let q = NSAlert(); q.messageText = who.count == 1 ? "\(who[0]) is still working" : "\(who.count) are still working"; q.informativeText = "Closing the office stops \(who.prefix(4).joined(separator: ", ")). What they changed so far stays, and you can go on with the conversation later."; q.addButton(withTitle: "Keep working"); q.addButton(withTitle: "Close anyway"); return q.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
  }
  func applicationWillTerminate(_ n: Notification) { room?.release(); desk?.leave() }

  @objc func newProject(_ s: Any?) { room.release(); desk.open(.letter) }
  @objc func goTo(_ s: Any?) { desk.finding.toggle() }
  @objc func assistant(_ s: Any?) { room.release(); desk.open(.helper) }
  @objc func meeting(_ s: Any?) { room.release(); desk.open(.meeting) }
  @objc func radio(_ s: Any?) { room.release(); desk.open(.radio) }
  @objc func playPause(_ s: Any?) { desk.radio.toggle() }
  @objc func chai(_ s: Any?) { desk.open(.kettle) }
  @objc func gauge(_ s: Any?) { desk.wish.gauge.toggle() }
  private var settings: NSWindow?
  @objc func settings(_ s: Any?) {
    room.release(); if settings == nil { let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(desk: desk, radio: desk.radio))); w.title = "Settings"; w.styleMask = [.titled, .closable, .resizable]; w.isReleasedWhenClosed = false; w.setContentSize(NSSize(width: 500, height: 700)); w.center(); settings = w }; settings!.makeKeyAndOrderFront(nil)
  }
  @objc func walk(_ s: Any?) { room.walk() }
  @objc func sit(_ s: Any?) { room.release(); desk.go(.seat) }
  func validateMenuItem(_ i: NSMenuItem) -> Bool { if room == nil { return false }; if i.action == #selector(playPause) { i.title = desk.radio.playing ? "Pause the Radio" : "Play the Radio" }; return true }
  private func menus() {
    let bar = NSMenu(); func menu(_ t: String, _ items: [(String, Selector?, String, NSEvent.ModifierFlags)]) { let m = NSMenu(title: t), i = NSMenuItem(); for (n, a, k, f) in items { if n.isEmpty { m.addItem(.separator()) } else { let x = m.addItem(withTitle: n, action: a, keyEquivalent: k); x.keyEquivalentModifierMask = f } }; i.submenu = m; bar.addItem(i); if t == "Window" { NSApp.windowsMenu = m } }
    let c = NSEvent.ModifierFlags.command, cs: NSEvent.ModifierFlags = [.command, .shift], line: (String, Selector?, String, NSEvent.ModifierFlags) = ("", nil, "", c)
    menu("Daftar", [("About Daftar", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "", c), line, ("Settings…", #selector(settings(_:)), ",", c), line, ("Hide Daftar", #selector(NSApplication.hide(_:)), "h", c), line, ("Quit Daftar", #selector(NSApplication.terminate(_:)), "q", c)])
    menu("Office", [("New Project", #selector(newProject), "n", c), ("Go to a Project", #selector(goTo), "k", c), line, ("Ask the Assistant", #selector(assistant), "a", cs), ("Meeting Room", #selector(meeting), "m", cs), line, ("Radio", #selector(radio), "r", cs), ("Play the Radio", #selector(playPause), "p", cs), ("Chai for Everyone", #selector(chai), "t", cs), line, ("Walk Around", #selector(walk), "", c), ("Sit Down", #selector(sit), "", c)])
    menu("Edit", [("Undo", Selector(("undo:")), "z", c), ("Redo", Selector(("redo:")), "z", cs), line, ("Cut", #selector(NSText.cut(_:)), "x", c), ("Copy", #selector(NSText.copy(_:)), "c", c), ("Paste", #selector(NSText.paste(_:)), "v", c), ("Select All", #selector(NSText.selectAll(_:)), "a", c)])
    menu("Window", [("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m", c), ("Zoom", #selector(NSWindow.performZoom(_:)), "", c), ("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]), ("Show Speed", #selector(gauge(_:)), "p", [.command, .option]), ("Close", #selector(NSWindow.performClose(_:)), "w", c)]); NSApp.mainMenu = bar
  }
}
