import AVFoundation
import AppKit

/// Every sound of the office, made here from noise and sines, so there are no files to load.
final class Speaker {
  /// Starting the sound hardware can take 50 ms and every sound 10, so none of it happens where the picture is made.
  let queue = DispatchQueue(label: "sound", qos: .userInitiated); private var waiting = 0
  private let engine = AVAudioEngine(), format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!, fx = AVAudioMixerNode(), hall = AVAudioUnitReverb()
  private(set) var made: [String: AVAudioPCMBuffer] = [:]; private var players: [AVAudioPlayerNode] = [], turn = 0, sleep: DispatchWorkItem?
  let drone = AVAudioPlayerNode(), strings = AVAudioPlayerNode(), music = AVAudioMixerNode()
  var keepAwake = false { didSet { queue.async { [self] in rest() } } }
  var volume: Float = 0.6 { didSet { let v = volume; queue.async { [self] in fx.outputVolume = v; music.outputVolume = v } } }

  init() {
    for n in [fx, music, hall, drone, strings] as [AVAudioNode] { engine.attach(n) }; hall.loadFactoryPreset(.mediumHall); hall.wetDryMix = 34
    for _ in 0..<8 { let p = AVAudioPlayerNode(); engine.attach(p); engine.connect(p, to: fx, format: format); players.append(p) }
    engine.connect(fx, to: engine.mainMixerNode, format: format); engine.connect(drone, to: music, format: format); engine.connect(strings, to: music, format: format); engine.connect(music, to: hall, format: format); engine.connect(hall, to: engine.mainMixerNode, format: nil)
    queue.async { [self] in build(); buildMore(); for b in made.values { level(b) } }
    NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in self?.queue.async { if self?.keepAwake == true { try? self?.engine.start(); self?.drone.play(); self?.strings.play() } } } // headphones plugged in or out
  }
  func buffer(_ seconds: Float, _ f: (Float) -> Float) -> AVAudioPCMBuffer { let n = Int(seconds * 44100), b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n))!; b.frameLength = AVAudioFrameCount(n); let d = b.floatChannelData![0]; for i in 0..<n { d[i] = f(Float(i) / 44100) }; return b }
  private func hiss(_ seconds: Float, _ pitch: Float, _ fade: Float = 2) -> AVAudioPCMBuffer { var low: Float = 0, a = 1 - exp(-2 * .pi * pitch / 44100); a = min(1, a); return buffer(seconds) { t in low += a * (.random(in: -1...1) - low); return low * pow(1 - t / seconds, fade) * min(1, t * 900) * (1 + (1 - a) * 2.2) } }
  private func build() {
    let two = Float.pi * 2; func sweep(_ a: Float, _ b: Float, _ s: Float) -> (Float) -> Float { var ph: Float = 0; return { t in ph += two * a * pow(b / a, t / s) / 44100; return sin(ph) * pow(max(0, 1 - t / s), 1.6) } }
    let boom = sweep(150, 45, 0.18), body = hiss(0.18, 700); made["thud"] = buffer(0.18) { t in boom(t) * 0.75 + body.floatChannelData![0][min(Int(t * 44100), Int(body.frameLength) - 1)] * 0.6 }
    for k in 0..<4 { let h = hiss(0.03, 4200 + Float(k) * 700, 3), f = 1900 + Float(k) * 230; made["key\(k)"] = buffer(0.03) { t in h.floatChannelData![0][min(Int(t * 44100), Int(h.frameLength) - 1)] * 0.7 + sin(two * f * t) * exp(-t * 260) * 0.25 } }
    made["step"] = hiss(0.07, 420); made["whoosh"] = { let h = hiss(0.2, 1500, 1); return buffer(0.2) { t in h.floatChannelData![0][min(Int(t * 44100), Int(h.frameLength) - 1)] * sin(t / 0.2 * .pi) } }(); made["splash"] = hiss(0.16, 6500, 1)
    let up = sweep(620, 1500, 0.08), down = sweep(1400, 760, 0.11); made["squeak"] = buffer(0.2) { t in t < 0.08 ? up(t) * 0.5 : down(t - 0.08) * 0.5 }
    made["ting"] = buffer(1.6) { t in [(2093, 1, 2.2), (4210, 0.5, 3.6), (6630, 0.32, 5.5), (2101, 0.7, 2.4), (9200, 0.12, 9)].reduce(Float(0)) { $0 + sin(two * Float($1.0) * t) * Float($1.1) * exp(-t * Float($1.2)) } * 0.24 } // desk bell
    let snap = hiss(0.09, 5200, 4); made["crack"] = buffer(0.12) { t in (t < 0.089 ? snap.floatChannelData![0][Int(t * 44100)] : 0) + sin(two * 420 * t) * exp(-t * 60) * 0.7 + sin(two * 910 * t) * exp(-t * 90) * 0.4 } // willow on leather
    made["click"] = buffer(0.02) { t in sin(two * 2600 * t) * exp(-t * 420) * 0.8 }; made["buzz"] = buffer(0.9) { t in (sin(two * 100 * t) + sin(two * 300 * t) * 0.6 + sin(two * 500 * t) * 0.4) * 0.16 * (sin(t * 47) + sin(t * 31) > 0.2 ? 1 : 0.1) * (1 - t / 0.9) }
  }
  // ---- Layers: what makes a noise, each with its own volume ----

  enum Layer: String, CaseIterable { case hands, typing, moves, phones, fans, murmur, street, rain, voice, talk
    var name: String { ["What you do", "Typing", "Steps, chairs and cups", "Telephones", "Fans", "People talking", "Street and birds", "Rain", "Announcements", "Voices in the meeting"][Self.allCases.firstIndex(of: self)!] }
    var usual: Float { [0.8, 0.6, 0.6, 0.5, 0.35, 0.25, 0.35, 0.5, 0.5, 0.9][Self.allCases.firstIndex(of: self)!] } }
  var layers = Dictionary(uniqueKeysWithValues: Layer.allCases.map { ($0, $0.usual) })
  static var mute = false // the checks run silently
  private func layer(_ n: Noise) -> Layer { switch n { case .key: return .typing; case .foot, .creak, .cupboard, .clink, .paper, .jam, .clap: return .moves; case .ring: return .phones; case .motor, .fanDying: return .fans; case .bird, .horn, .sparrow: return .street; case .thunder: return .rain; case .announce: return .voice; default: return .hands } }

  func play(_ n: Noise) {
    let own = layer(n), level = (layers[own] ?? own.usual) / own.usual; if volume <= 0 || level <= 0 || Self.mute { return }; let name: String, v: Float
    switch n { case let .thud(p): (name, v) = ("thud", min(1, 0.25 + p * 0.1)); case let .key(l): (name, v) = ("key\(Int.random(in: 0..<4))", 0.16 * l); case .step: (name, v) = ("step", 0.3); case .squeak: (name, v) = ("squeak", 0.4); case .whoosh: (name, v) = ("whoosh", 0.35); case let .splash(l): (name, v) = ("splash", 0.2 * l); case .ting: (name, v) = ("ting", 0.7); case .crack: (name, v) = ("crack", 0.7); case .click: (name, v) = ("click", 0.4); case .buzz: (name, v) = ("buzz", 0.8); case .clap: (name, v) = ("clap", 0.5); case let .foot(l, shoe): (name, v) = (shoe ? "step" : "slap", 0.3 * l); case let .creak(l): (name, v) = ("creak", 0.3 * l); case .cupboard: (name, v) = ("cupboard", 0.3); case .clink: (name, v) = ("clink", 0.3); case .paper: (name, v) = ("paper", 0.3); case let .ring(l): (name, v) = ("ring", 0.3 * l); case let .bird(l): (name, v) = ("wings", 0.35 * l); case let .motor(l): (name, v) = ("motor", 0.35 * l); case let .fanDying(l): (name, v) = ("grind", 0.45 * l); case .jam: (name, v) = ("jam", 0.3); case .thunder: (name, v) = ("thunder", 0.55); case let .horn(l): (name, v) = ("horn", 0.13 * l); case let .sparrow(l): (name, v) = ("sparrow", 0.12 * l); case let .announce(words): announce(words); return }
    let loud = v * level * (keepAwake && own != .hands ? 0.5 : 1); if loud < 0.004 || waiting > 5 { return }; waiting += 1 // too many at once are only noise, and the radio comes first
    queue.async { [self] in if let b = made[name], wake() { turn = (turn + 1) % players.count; let p = players[turn]; p.stop(); p.volume = min(1, loud); p.scheduleBuffer(b); p.play(); rest() }; DispatchQueue.main.async { self.waiting -= 1 } }
  }

  /// What the room sounds like without anybody doing anything. Fades towards what is wanted; silence stops it, so it costs nothing.
  private var loops: [Layer: (node: AVAudioPlayerNode, now: Float)] = [:], wanted: [Layer: Float] = [:]
  func ambience(_ want: [Layer: Float]) {
    let quiet: Float = keepAwake ? 0.3 : 1, off = Self.mute || volume <= 0, now = want.reduce(into: [Layer: Float]()) { let v = $1.value * (layers[$1.key] ?? 0) * quiet; if v > 0.004 && !off { $0[$1.key] = v } }; if now.isEmpty && !humming { return }
    humming = true; queue.async { [self] in wanted = now; var any = false
      for l in [Layer.fans, .street, .rain, .murmur] { let goal = wanted[l] ?? 0; guard let b = made["~" + l.rawValue] else { continue }
        if loops[l] == nil { if goal <= 0 || !wake() { continue }; let p = AVAudioPlayerNode(); engine.attach(p); engine.connect(p, to: fx, format: format); loops[l] = (p, 0) }; let (p, v) = loops[l]!; let next = v + (goal - v) * 0.22
        if goal <= 0 && next < 0.004 { if p.isPlaying { p.stop() }; loops[l]!.now = 0; continue }; any = true; if !p.isPlaying, wake() { p.scheduleBuffer(b, at: nil, options: .loops); p.play() }; p.volume = next; loops[l]!.now = next }
      steady = any; if !any { rest(); DispatchQueue.main.async { self.humming = false } } }
  }
  private var humming = false, steady = false
  var running: Bool { queue.sync { engine.isRunning } }; var looping: Int { queue.sync { loops.values.filter { $0.node.isPlaying }.count } } // for the checks
  private lazy var speech = AVSpeechSynthesizer()
  /// The loudspeaker in the corner: a chime, then one short sentence in the Mac's own Indian English voice.
  private func announce(_ words: String) {
    let v = volume * (layers[.voice] ?? 0); let u = AVSpeechUtterance(string: words); u.voice = AVSpeechSynthesisVoice(language: "en-IN"); u.rate = 0.44; u.volume = min(1, v * 1.4); u.preUtteranceDelay = 1.2
    queue.async { [self] in if let b = made["chime"], wake() { let p = players[0]; p.stop(); p.volume = v * 0.5; p.scheduleBuffer(b); p.play(); rest() } }; speech.speak(u)
  }

  /// No sound may be so loud that it crackles.
  private func level(_ b: AVAudioPCMBuffer) { let d = b.floatChannelData![0], n = Int(b.frameLength); var top: Float = 0; for i in 0..<n { if !d[i].isFinite { d[i] = 0 }; top = max(top, abs(d[i])) }; if top > 0.9 { for i in 0..<n { d[i] *= 0.9 / top } } }
  /// The rest of the office's noises, made once.
  private func buildMore() {
    let two = Float.pi * 2; func noise() -> Float { .random(in: -1...1) }
    func low(_ f: Float) -> (Float) -> Float { let a = 1 - exp(-two * f / 44100); var y: Float = 0; return { x in y += a * (x - y); return y } }
    func ringing(_ f: Float, _ q: Float) -> (Float) -> Float { let r = exp(-Float.pi * f / q / 44100), a = 2 * r * cos(two * f / 44100), b = -r * r; var y1: Float = 0, y2: Float = 0; return { x in let y = x * (1 - r) + a * y1 + b * y2; y2 = y1; y1 = y; return y } } // rings at one pitch when noise goes in
    func bells(_ s: Float, _ l: [(Float, Float, Float)]) -> (Float) -> Float { { t in l.reduce(Float(0)) { $0 + sin(two * $1.0 * t) * $1.1 * exp(-t * $1.2) } * min(1, t * 2000) } }
    do { let a = low(1300), b = low(240); made["slap"] = buffer(0.08) { t in let n = noise(); return (a(n) * exp(-t * 90) * 1.6 + b(n) * exp(-t * 45) * 1.8) } }
    do { let a = ringing(640, 9), b = ringing(1480, 12); var ph: Float = 0; made["creak"] = buffer(0.42) { t in ph += (75 + 90 * t / 0.42 + 14 * sin(t * 40)) / 44100; let p: Float = ph >= 1 ? 1 : 0; if ph >= 1 { ph -= 1 }; return (a(p * 34) + b(p * 22) * 0.7) * sin(t / 0.42 * .pi) } }
    do { let b = bells(0.5, [(182, 0.5, 9), (411, 0.35, 11), (763, 0.25, 14), (1130, 0.18, 18), (1816, 0.1, 25)]), n = low(2200); made["cupboard"] = buffer(0.5) { t in b(t) * 0.7 + n(noise()) * exp(-t * 60) * 1.1 + (t > 0.09 ? b(t - 0.09) * 0.35 : 0) } }
    made["clink"] = { let b = bells(0.35, [(2890, 0.5, 13), (4710, 0.3, 20), (7130, 0.15, 30)]); return buffer(0.35) { t in b(t) * 0.7 + (t > 0.07 ? b(t - 0.07) * 0.35 : 0) } }()
    do { let a = low(1800); var rub: Float = 0; made["paper"] = buffer(0.38) { t in if Float.random(in: 0...1) < 0.004 { rub = .random(in: 0.2...1) }; rub *= 0.9993; let n = noise(); return (n - a(n)) * rub * sin(t / 0.38 * .pi) * 0.5 } }
    do { let b = [1040, 1312, 2610, 3170].map { Float($0) }; made["ring"] = buffer(1.5) { t in let on: Float = (t < 0.42 || t > 0.62 && t < 1.04) ? 1 : exp(-(t < 0.62 ? t - 0.42 : t - 1.04) * 9), hammer = 0.55 + 0.45 * sin(two * 21 * t); return b.enumerated().reduce(Float(0)) { $0 + sin(two * $1.element * t) / Float($1.offset + 1) } * on * hammer * 0.3 } }
    do { let a = low(900); made["wings"] = buffer(0.7) { t in let n = noise(), beat = pow(max(0, sin(two * 11 * t)), 3); return (a(n) * beat * 1.5 + sin(two * (430 + 25 * sin(t * 9)) * t) * (0.5 + 0.5 * sin(two * 21 * t)) * 0.12) * sin(min(1, t / 0.7) * .pi) } }
    made["sparrow"] = buffer(0.62) { t in for (at, f) in [(0.0, 3900), (0.16, 4300), (0.4, 4050)] as [(Float, Float)] { let u = t - at; if u >= 0 && u < 0.075 { return sin(two * (f * u + 9000 * u * u - 60000 * u * u * u)) * sin(u / 0.075 * .pi) * 0.6 } }; return 0 }
    do { let a = low(420); made["motor"] = buffer(2.2) { t in let up = min(1, t * 1.6) * min(1, (2.2 - t) * 2); return (sin(two * 50 * t) * 0.4 + sin(two * 100 * t) * 0.35 + sin(two * 150 * t) * 0.15 + a(noise()) * 0.7) * up * (1 + 0.2 * sin(two * 13 * t)) } }
    do { let a = low(700), b = ringing(320, 7); var ph: Float = 0; made["grind"] = buffer(2.6) { t in let r = 1 - t / 2.6; ph += (3 + 12 * r) / 44100; let k = ph.truncatingRemainder(dividingBy: 1), n = noise(); return (a(n) * (0.25 + 0.75 * exp(-k * 9)) * 0.9 + b(n * exp(-k * 14)) * 3) * r * min(1, t * 30) } }
    do { let a = low(1500); made["jam"] = buffer(1.6) { t in let k = t.truncatingRemainder(dividingBy: 0.4), whirr = sin(two * (190 + 260 * k) * t) * 0.3 + a(noise()) * 0.5; return whirr * sin(min(1, k / 0.33) * .pi) * (t < 1.2 ? 1 : 0) + (t > 1.22 ? sin(two * 95 * t) * exp(-(t - 1.22) * 30) * 0.9 + a(noise()) * exp(-(t - 1.22) * 40) * 0.6 : 0) } }
    do { let a = low(85), b = low(300); made["thunder"] = buffer(4) { t in let n = noise(), roll = exp(-t * 0.9) * (0.6 + 0.4 * sin(t * 5.1) * sin(t * 2.3)); return (a(n) * 5 + b(n) * exp(-t * 3) * 1.8) * roll * min(1, t * 7) * min(1, (4 - t) * 2) } }
    do { let a = ringing(1150, 2.2), hits = (0..<17).map { _ in Float.random(in: 0...1.25) }; made["clap"] = buffer(1.5) { t in a(noise() * hits.reduce(Float(0)) { let u = t - $1; return $0 + (u >= 0 && u < 0.05 ? exp(-u * 95) : 0) }) * 2.4 } }
    do { let a = low(1500); made["horn"] = buffer(0.5) { t in let on: Float = t < 0.16 || t > 0.24 && t < 0.46 ? 1 : 0; return a((sin(two * 392 * t) > 0 ? 0.3 : -0.3) + (sin(two * 494 * t) > 0 ? 0.3 : -0.3)) * on } }
    made["chime"] = buffer(1.6) { t in sin(two * 659 * t) * exp(-t * 3) * 0.4 + (t > 0.45 ? sin(two * 523 * (t - 0.45)) * exp(-(t - 0.45) * 2.6) * 0.4 : 0) }
    // The loops: a little longer than they last, so that the end can melt into the beginning.
    func loop(_ l: Layer, _ s: Float, _ f: @escaping (Float) -> Float) { let over: Float = 0.4, b = buffer(s + over, f), n = Int(s * 44100), m = Int(over * 44100), d = b.floatChannelData![0]; for i in 0..<m { let u = Float(i) / Float(m); d[i] = d[i] * u.squareRoot() + d[n + i] * (1 - u).squareRoot() }; b.frameLength = AVAudioFrameCount(n); made["~" + l.rawValue] = b }
    do { let a = low(170), b = low(900), c = low(2600); loop(.fans, 4) { t in let n = noise(), blade = 0.5 + 0.5 * sin(two * 11 * t), turn = 0.85 + 0.15 * sin(two * 3.75 * t); return (a(n) * 1.9 + (c(n) - b(n)) * 0.16 * blade * blade) * turn + sin(two * 100 * t) * 0.012 + sin(two * 200 * t) * 0.006 } }
    do { let a = low(260), b = low(700), pass: [(Float, Float, Float)] = [(2.2, 0.55, 74), (6.1, 0.8, 58), (8.6, 0.4, 91)]; loop(.street, 11) { t in let n = noise(); var v = a(n) * 0.8 * (0.8 + 0.2 * sin(two * t / 5.5)); let m = b(n); for (at, wide, f) in pass { let u = (t - at) / wide, e = exp(-u * u); if e > 0.004 { let x = f * (1 - 0.05 * u) * t; v += (m * 0.9 + (x - x.rounded(.down) - 0.5) * 0.16) * e } }; return v } }
    do { let a = low(1500), b = low(7000); var drop: Float = 0, f: Float = 2000, at: Float = 0; loop(.rain, 6) { t in let n = noise(); if Float.random(in: 0...1) < 0.0012 { drop = .random(in: 0.05...0.25); f = .random(in: 1400...4200); at = t }; let u = t - at; return (b(n) - a(n)) * 0.42 + sin(two * f * u) * drop * exp(-u * 190) } }
    do { var all: [(Float) -> Float] = []; for (f0, x) in [(118, 0.0), (196, 2.1), (149, 4.4)] as [(Float, Float)] { var ph: Float = 0, gate: Float = 0, open: Float = 0, until: Float = x, pitch = f0; let f1 = ringing(480, 5), f2 = ringing(1050, 7), dull = low(850)
        all.append { t in if t > until { if open > 0 { open = 0; until = t + (Float.random(in: 0...1) < 0.13 ? .random(in: 0.5...1.6) : .random(in: 0.03...0.08)) } else { open = .random(in: 0.4...1); until = t + .random(in: 0.08...0.24); pitch = f0 * .random(in: 0.88...1.16) } }; gate += (open - gate) * 0.0035; ph += pitch / 44100; let p: Float = ph >= 1 ? 1 : 0; if ph >= 1 { ph -= 1 }; let g = p * 26 * gate; return dull(f1(g) + f2(g) * 0.5) } }
      loop(.murmur, 13) { t in all.reduce(Float(0)) { $0 + $1(t) } * 0.8 } }
  }
  @discardableResult func wake() -> Bool { if !engine.isRunning { do { try engine.start() } catch { return false } }; return true }
  private func rest() { sleep?.cancel(); if keepAwake || steady { return }; let w = DispatchWorkItem { [weak self] in self?.engine.pause() }; sleep = w; queue.asyncAfter(deadline: .now() + 8, execute: w) } // silence should not cost battery

  // ---- The raga of the hour ----

  /// Indian classical music gives every part of the day its own scale. Notes are semitones above Sa.
  static func raga(_ hour: Int) -> (name: String, notes: [Int], home: [Int]) {
    switch hour { case 4..<9: return ("Ahir Bhairav", [0, 1, 4, 5, 7, 9, 10], [5, 0]); case 9..<12: return ("Todi", [0, 1, 3, 6, 8, 11], [8, 3]); case 12..<16: return ("Bhimpalasi", [0, 2, 3, 5, 7, 9, 10], [5, 0]); case 16..<18: return ("Puriya Dhanashree", [0, 1, 4, 6, 7, 8, 11], [7, 4]); case 18..<21: return ("Yaman", [0, 2, 4, 6, 7, 9, 11], [4, 11]); case 21..<24: return ("Bageshri", [0, 2, 3, 5, 9, 10], [5, 9]); default: return ("Malkauns", [0, 3, 5, 8, 10], [5, 0]) }
  }
  static let sa: Float = 146.83 // D
  /// Four strings of a tanpura, plucked round and round, with the slow shimmer its bridge gives.
  func tanpura(_ fifth: Bool) -> AVAudioPCMBuffer {
    let long: Float = 6, b = buffer(long) { _ in 0 }, d = b.floatChannelData![0], n = Int(b.frameLength), notes: [Float] = [fifth ? Self.sa * 0.75 : Self.sa * 2 / 3, Self.sa, Self.sa * 1.0015, Self.sa / 2]
    for (k, f) in notes.enumerated() { for h in 1...22 { let w = 2 * Float.pi * f * Float(h) * (1 + 0.00004 * Float(h * h)) / 44100, amp = 0.05 / pow(Float(h), 0.62), fade = 0.32 + 0.035 * Float(h), rate = 2 * Float.pi * (0.11 + 0.055 * Float(h % 7)), off = Float(h * 37 % 11); let at = Int(Float(k) * 1.45 * 44100); if w > 1.6 { break }
      for i in 0..<n * 2 { let t = Float(i) / 44100, e = exp(-t * fade) * min(1, t * 60); if e < 0.004 && t > 1 { break }; d[(at + i) % n] += sin(w * Float(i)) * amp * e * (0.6 + 0.4 * sin(rate * t + off)) } } }
    return b
  }
  /// One plucked string: a short burst of noise going round a loop that softens it.
  func pluck(_ f: Float, _ from: Float, _ seconds: Float, _ loud: Float) -> AVAudioPCMBuffer {
    let size = 2048; var ring = [Float](repeating: 0, count: size), w = 0, low: Float = 0; let first = Int(44100 / from); var x: Float = 0; for i in 0..<first { x += 0.55 * (.random(in: -1...1) - x); ring[(w - first + i + size * 2) % size] = x }
    var body1: Float = 0, body2: Float = 0
    return buffer(seconds) { t in
      let slide = from + (f - from) * min(1, max(0, (t - 0.03) / 0.09)), shake = 1 + 0.004 * sin(t * 33) * min(1, max(0, (t - 0.35) * 2)), back = 44100 / (slide * shake) - 0.5, i = Int(back), r = back - Float(i) // glides in from the note before, then trembles
      let a = ring[(w - i + size * 2) % size], b = ring[(w - i - 1 + size * 2) % size], s = a + (b - a) * r; low = 0.5 * s + 0.5 * low; let y = low * 0.4 + s * 0.6; ring[w] = y * 0.9968; w = (w + 1) % size; body1 += 0.05 * (y - body1); body2 += 0.3 * (y - body2)
      return (y * 0.55 + body2 * 0.5 + body1 * 0.6) * loud * min(1, (seconds - t) * 5)
    }
  }
}

/// The radio on the shelf: the raga of the hour, Akashvani live, your own songs, or Spotify.
final class Radio: ObservableObject {
  enum Station: Int, CaseIterable, Codable { case raga, akashvani, songs, spotify; var name: String { ["Raga of the hour", "Akashvani live", "My songs", "Spotify"][rawValue] } }
  struct Song: Identifiable, Equatable { var id: String { path }; let path: String, title: String, artist: String }
  @Published private(set) var station = Station(rawValue: UserDefaults.standard.integer(forKey: "station")) ?? .raga
  @Published private(set) var playing = false
  @Published private(set) var title = ""
  @Published private(set) var trouble = ""
  @Published private(set) var songs: [Song] = []
  @Published private(set) var current = 0
  /// The fan regulator next to the switches: 0 is off, 5 is loud.
  @Published var level = UserDefaults.standard.object(forKey: "level") as? Int ?? 3 { didSet { UserDefaults.standard.set(level, forKey: "level"); apply() } }
  /// Turned down while somebody in the meeting speaks.
  var quiet = false { didSet { if quiet != oldValue { apply() } } }
  let speaker: Speaker; private var player: AVPlayer?, watch: [NSObjectProtocol] = [], check: NSKeyValueObservation?, poll: Timer?, scale = Speaker.raga(12), round = 0, last = 0
  static let live = URL(string: "https://air.pc.cdn.bitgravity.com/air/live/pbaudio001/playlist.m3u8")!
  static var hasSpotify: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client") != nil }
  init(_ s: Speaker) { speaker = s; apply() }
  private func apply() { let v = Float(level) / 5, low: Float = quiet ? 0.2 : 1; speaker.volume = v * v * 0.9 * (quiet && playing ? 0.35 : 1); player?.volume = v * low }

  func choose(_ s: Station) { let was = playing; halt(); station = s; UserDefaults.standard.set(s.rawValue, forKey: "station"); trouble = ""; title = ""; if s == .songs { find() }; if was || s != .songs { play() } }
  func toggle() { playing ? halt() : play() }
  func play(_ k: Int? = nil) {
    trouble = ""; if let k { current = k; if station != .songs { halt(); station = .songs } }; halt(); round += 1
    switch station {
    case .raga: scale = Speaker.raga(Calendar.current.component(.hour, from: Date())); title = "Raga \(scale.name)"; playing = true; let mine = round, notes = scale.notes
      DispatchQueue.global(qos: .utility).async { let d = self.speaker.tanpura(!notes.contains(7)); DispatchQueue.main.async { if mine != self.round { return }; self.speaker.keepAwake = true; self.last = 0; self.phrase(mine); let s = self.speaker; s.queue.async { if s.wake() { s.drone.scheduleBuffer(d, at: nil, options: .loops); s.drone.volume = 0.8; s.drone.play(); s.strings.play() } } } }
    case .akashvani: title = "Akashvani, live"; start(Self.live)
    case .songs: if songs.isEmpty { find(thenPlay: true); return }; let s = songs[current % songs.count]; title = s.artist.isEmpty ? s.title : "\(s.title), \(s.artist)"; start(URL(fileURLWithPath: s.path)); let mine = round
      watch.append(NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: player?.currentItem, queue: .main) { [weak self] _ in if self?.round == mine { self?.next() } })
    case .spotify: spotify("play") }
  }
  private func start(_ u: URL) {
    let item = AVPlayerItem(url: u), p = AVPlayer(playerItem: item); p.volume = Float(level) / 5; player = p; playing = true; p.play()
    check = item.observe(\.status) { [weak self] i, _ in if i.status == .failed { DispatchQueue.main.async { self?.playing = false; self?.trouble = u.isFileURL ? "This file does not play." : "No signal. Check the internet and try again." } } }
  }
  var seconds: Double { player?.currentTime().seconds ?? 0 }
  func halt() {
    if station == .spotify && playing { spotify("pause") }; round += 1; playing = false; player?.pause(); player = nil; check = nil; watch.forEach(NotificationCenter.default.removeObserver); watch = []; poll?.invalidate(); poll = nil
    let s = speaker; s.keepAwake = false; s.queue.async { s.drone.stop(); s.strings.stop() }
  }
  func next(_ by: Int = 1) { switch station { case .songs: if !songs.isEmpty { current = (current + by + songs.count) % songs.count; play() }; case .spotify: spotify(by > 0 ? "next track" : "previous track"); default: if playing { play() } } }

  /// A phrase wanders through the scale in small steps, rests on the raga's home notes, then breathes.
  private func phrase(_ mine: Int) {
    if mine != round || station != .raga { return }; let n = scale.notes.count, count = Int.random(in: 3...8); var wait = 0.0
    for k in 0..<count {
      let end = k == count - 1, step = [-2, -1, -1, -1, 1, 1, 1, 2].randomElement()!; var to = last + step; if to > n + 3 { to -= 3 }; if to < -4 { to += 3 }
      if end { let goal = scale.home.randomElement()!, i = scale.notes.firstIndex(of: goal) ?? 0; to = i + Int((Double(to - i) / Double(n)).rounded()) * n }
      func hz(_ i: Int) -> Float { let o = Int((Double(i) / Double(n)).rounded(.down)); return Speaker.sa * 2 * pow(2, Float(scale.notes[i - o * n] + 12 * o) / 12) }
      let long = end ? Double.random(in: 1.6...2.6) : [0.28, 0.42, 0.42, 0.6, 0.85].randomElement()!, a = hz(last), b = hz(to), glide = abs(step) == 1 && Bool.random(), loud = Float.random(in: 0.22...0.36); last = to
      DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + wait) { if mine != self.round { return }; let s = self.speaker.pluck(b, glide ? a : b, Float(long) + 1.1, loud); DispatchQueue.main.async { if mine == self.round { let p = self.speaker; p.queue.async { if p.strings.isPlaying { p.strings.scheduleBuffer(s, at: nil, options: .interrupts) } } } } }
      wait += long
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + wait + Double.random(in: 0.8...2.8)) { self.phrase(mine) }
  }

  /// Songs on this Mac, from Music, Downloads and the folder you picked. Short sounds are left out by their size.
  func find(thenPlay: Bool = false) {
    let dirs = [(Projects.home + "/Music", 6), (Projects.home + "/Downloads", 2)] + (UserDefaults.standard.string(forKey: "songs").map { [($0, 6)] } ?? [])
    DispatchQueue.global(qos: .userInitiated).async {
      var out: [Song] = [], seen = Set<String>()
      func walk(_ d: String, _ deep: Int) { for f in Projects.list(d) { let p = d + "/" + f.name; if f.folder { if deep > 0 { walk(p, deep - 1) }; continue }
        let kind = (f.name as NSString).pathExtension.lowercased(), least = ["mp3": 900_000, "m4a": 900_000, "aac": 900_000, "flac": 4_000_000, "wav": 9_000_000, "aiff": 9_000_000][kind]; guard let least, let size = (try? FileManager.default.attributesOfItem(atPath: p))?[.size] as? Int, size >= least, seen.insert(p).inserted else { continue }
        var title = (f.name as NSString).deletingPathExtension, artist = ""; let done = DispatchSemaphore(value: 0); Task { if let m = try? await AVURLAsset(url: URL(fileURLWithPath: p)).load(.commonMetadata) { for i in m { if i.commonKey == .commonKeyTitle, let v = try? await i.load(.stringValue), !v.isEmpty { title = v }; if i.commonKey == .commonKeyArtist, let v = try? await i.load(.stringValue) { artist = v } } }; done.signal() }; _ = done.wait(timeout: .now() + 2)
        out.append(Song(path: p, title: title, artist: artist)) } }
      for (d, n) in dirs { walk(d, n) }; out.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
      DispatchQueue.main.async { self.songs = out; if out.isEmpty && self.station == .songs { self.trouble = "No songs found in Music or Downloads. Add a folder that has some." } else if thenPlay && self.station == .songs { self.play() } }
    }
  }
  func addFolder() { let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.prompt = "Use these songs"; if p.runModal() == .OK, let u = p.url { UserDefaults.standard.set(u.path, forKey: "songs"); find() } }

  private func spotify(_ command: String) {
    if !Self.hasSpotify { trouble = "Spotify is not on this Mac."; return }; if command == "play" { title = "Spotify"; playing = true }; let mine = round
    DispatchQueue.global(qos: .userInitiated).async {
      let ask = "tell application \"Spotify\"\n\(command)\ndelay 0.4\nreturn (name of current track) & \", \" & (artist of current track)\nend tell", said = Projects.run("/usr/bin/osascript", ["-e", command == "pause" ? "tell application \"Spotify\" to pause" : ask], limit: 25)
      DispatchQueue.main.async { if command == "pause" || mine != self.round { return }; if let said, !said.isEmpty { self.title = said; self.follow() } else { self.playing = false; self.trouble = "Spotify did not answer. Open it once, start a song, and allow Daftar to control it when macOS asks." } }
    }
  }
  private func follow() { // the song changes by itself in Spotify
    poll?.invalidate(); poll = Timer.scheduledTimer(withTimeInterval: 6, repeats: true) { [weak self] _ in DispatchQueue.global(qos: .utility).async { let s = Projects.run("/usr/bin/osascript", ["-e", "if application \"Spotify\" is running then tell application \"Spotify\" to return (player state as text) & \"|\" & (name of current track) & \", \" & (artist of current track)"], limit: 5); DispatchQueue.main.async { if let self, self.station == .spotify, let p = s?.split(separator: "|", maxSplits: 1), p.count == 2 { self.title = String(p[1]); self.playing = p[0] == "playing" } } } }
  }
}
