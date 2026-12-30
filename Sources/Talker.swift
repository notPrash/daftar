import AVFoundation

/// The people in the meeting talk with this Mac's own voices. Nothing is sent anywhere, and nothing is used from your Claude plan.
final class Talker: ObservableObject {
  struct Line { let who: Int, text: String } // text: one sentence, as it is written
  private struct Clip { let line: Line, sound: AVAudioPCMBuffer?, loud: [Float], seconds: Double }
  @Published private(set) var who: Int? // who can be heard right now
  @Published private(set) var sentence = ""
  var on = true { didSet { if !on { stop() } } }
  var volume: Float = 0.8 { didSet { let v = volume; work.async { [self] in engine.mainMixerNode.outputVolume = v } } }
  var began: (Line, Double) -> Void = { _, _ in }, changed: () -> Void = {} // changed: somebody starts, or it is quiet again

  /// One voice each: the first of these that the Mac has. Its Hindi, Telugu, Tamil and Kannada voices read English too, with the accent people really have.
  /// All four men share one voice, so pitch (in hundredths of a half tone) and pace tell them apart.
  private static let people: [(names: [String], pitch: Float, pace: Float)] = [(["Isha", "Veena", "Lekha", "Karen"], 120, 1.06), (["Rishi", "Daniel"], 0, 1.02), (["Geeta", "Soumya", "Moira"], 0, 0.98), (["Rishi", "Daniel"], -170, 0.97), (["Rishi", "Daniel"], 210, 1.1), (["Rishi", "Daniel"], -370, 0.93), (["Vani", "Soumya", "Samantha"], -230, 0.93)]
  private static let voices: [AVSpeechSynthesisVoice?] = { let all = AVSpeechSynthesisVoice.speechVoices().sorted { $0.quality.rawValue > $1.quality.rawValue }; return people.map { p in p.names.lazy.compactMap { n in all.first { $0.name.hasPrefix(n) } }.first ?? AVSpeechSynthesisVoice(language: "en-IN") ?? all.first { $0.language.hasPrefix("en") } } }()
  private static func voice(_ k: Int, hindi: Bool) -> AVSpeechSynthesisVoice? { hindi ? AVSpeechSynthesisVoice(language: "hi-IN") : voices[k] }

  static func pitch(_ k: Int) -> Float { people[k].pitch } // for the checks
  static func voiceName(_ k: Int) -> String { voice(k, hindi: false)?.name ?? "none" }
  private let synth = AVSpeechSynthesizer(), engine = AVAudioEngine(), player = AVAudioPlayerNode(), bend = AVAudioUnitTimePitch(), place = AVAudioMixerNode(), work = DispatchQueue(label: "voices", qos: .userInitiated), format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
  private var waiting: [Line] = [], ready: [Clip] = [], round = 0, making = false, playing: Clip?, since = 0.0, fed = (who: -1, count: 0), wired = false
  var busy: Bool { playing != nil || making || !waiting.isEmpty || !ready.isEmpty }

  // ---- Words ----

  /// Cuts a text into sentences. Without `end` the last one may still grow, so it is left out.
  static func sentences(_ t: String, end: Bool) -> [String] {
    var out: [String] = []; for (k, l) in t.components(separatedBy: "\n").enumerated() { let last = k == t.components(separatedBy: "\n").count - 1; var rest = l[...]
      while let r = rest.range(of: "(?<!Mrs|Mr|Dr|No|vs|e\\.g|i\\.e|^\\d|\\s\\d)[.!?।]+[\"”’)]*(\\s+(?![a-z])|$)", options: .regularExpression) { if r.upperBound == rest.endIndex && last && !end { break }; out.append(String(rest[..<r.upperBound])); rest = rest[r.upperBound...] }
      if !rest.trimmingCharacters(in: .whitespaces).isEmpty && (!last || end) { out.append(String(rest)) } }
    return out.map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.contains { $0.isLetter || $0.isNumber } }
  }
  /// As it is said, not as it is written.
  static func said(_ t: String) -> String {
    var s = t; for (a, b) in [("https?://\\S+", "the link"), ("^\\s*([-•*+]|\\d+[.)])\\s+", ""), ("[*_`#>|]", ""), ("\\s*[→–—]\\s*", ", "), ("\\s&\\s", " and "), ("(?<=[A-Za-z])/(?=[A-Za-z])", " or "), ("[\\x{1F000}-\\x{1FAFF}\\x{2600}-\\x{27BF}]", "")] { s = s.replacingOccurrences(of: a, with: b, options: .regularExpression) }; return s.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  // ---- Talking ----

  func say(_ who: Int, _ text: String) { if on { waiting += Self.sentences(text, end: true).map { Line(who: who, text: $0) }; prepare() } }
  /// The same for an answer that is still coming in: call it again and again with all the words so far.
  func follow(_ who: Int, _ text: String, end: Bool) {
    if !on { return }; if fed.who != who { fed = (who, 0) }; let all = Self.sentences(text, end: end); if all.count > fed.count { waiting += all[fed.count...].map { Line(who: who, text: $0) }; fed.count = all.count; prepare() }; if end { fed = (-1, 0) }
  }
  func stop() { round += 1; waiting = []; ready = []; making = false; fed = (-1, 0); let was = playing != nil; playing = nil; who = nil; sentence = ""; work.async { [self] in synth.stopSpeaking(at: .immediate); player.stop() }; if was { changed() } }
  /// How far the mouth is open right now, 0 to 1.
  func mouth(_ now: Double = CACurrentMediaTime()) -> Float { guard let p = playing else { return 0 }; let k = Int((now - since) * 30); return p.loud.indices.contains(k) ? p.loud[k] : 0 }

  /// Makes the next sentence while the one before can still be heard, so there is no gap between them.
  private func prepare() {
    if making || ready.count > 1 || waiting.isEmpty { return }; making = true; let l = waiting.removeFirst(), mine = round
    make(l) { [self] all in let c = clip(l, all); DispatchQueue.main.async { [self] in guard mine == round else { return }; making = false; ready.append(c); if playing == nil { next() }; prepare() } }
  }
  /// The sound of one sentence in somebody's voice, before the pitch is changed.
  func make(_ l: Line, _ then: @escaping ([Float]) -> Void) {
    let p = Self.people[l.who], words = Self.said(l.text); work.async { [self] in
      let hindi = words.unicodeScalars.contains { (0x900...0x97f).contains($0.value) }, u = AVSpeechUtterance(string: words); u.voice = Self.voice(l.who, hindi: hindi); u.rate = AVSpeechUtteranceDefaultSpeechRate * p.pace; var all: [Float] = [], done = false
      synth.write(u) { b in
        guard let b = b as? AVAudioPCMBuffer, !done else { return }; if b.frameLength > 0 { Self.collect(b, &all) } else { done = true; then(all) }
      }
    }
  }
  /// Any format the voice uses becomes plain numbers at 44.1 kHz.
  private static func collect(_ b: AVAudioPCMBuffer, _ all: inout [Float]) {
    let n = Int(b.frameLength), step = Int(b.stride); var x = [Float](repeating: 0, count: n); if let f = b.floatChannelData { for i in 0..<n { x[i] = f[0][i * step] } } else if let s = b.int16ChannelData { for i in 0..<n { x[i] = Float(s[0][i * step]) / 32768 } } else if let s = b.int32ChannelData { for i in 0..<n { x[i] = Float(s[0][i * step]) / 2_147_483_648 } }
    let ratio = b.format.sampleRate / 44100, m = Int(Double(n) / ratio); all.reserveCapacity(all.count + m * 4); for i in 0..<m { let q = Double(i) * ratio, k = min(n - 1, Int(q)), r = Float(q - Double(k)); all.append(x[k] * (1 - r) + x[min(n - 1, k + 1)] * r) }
  }
  private func clip(_ l: Line, _ all: [Float]) -> Clip {
    guard all.count > 2000, let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(all.count)) else { return Clip(line: l, sound: nil, loud: [], seconds: 0.1) }
    b.frameLength = AVAudioFrameCount(all.count); all.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: all.count) }
    let part = 1470; var loud = stride(from: 0, to: all.count, by: part).map { i -> Float in let e = min(all.count, i + part); var s: Float = 0; for k in i..<e { s += all[k] * all[k] }; return (s / Float(e - i)).squareRoot() }; let top = max(0.01, loud.max() ?? 1); loud = loud.map { min(1, $0 / top * 1.25) }; return Clip(line: l, sound: b, loud: loud, seconds: Double(all.count) / 44100)
  }
  private func next() {
    guard !ready.isEmpty else { let was = who != nil; if !making && waiting.isEmpty { playing = nil; who = nil; sentence = ""; if was { changed() }; let mine = round; DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [self] in if mine == round && !busy { work.async { self.engine.pause() } } } } else { playing = nil }; return }
    let c = ready.removeFirst(), mine = round, p = Self.people[c.line.who], pause = playing.map { $0.line.who != c.line.who } ?? false ? 0.35 : 0.06; playing = c; since = CACurrentMediaTime() + pause; let new = who != c.line.who; who = c.line.who; sentence = c.line.text; began(c.line, c.seconds); if new { changed() }; prepare()
    func over() { if mine == round { next() } }; if Speaker.mute || c.sound == nil { DispatchQueue.main.asyncAfter(deadline: .now() + pause + c.seconds, execute: over); return }
    work.async { [self] in
      if !wired { wired = true; for n in [player, bend, place] as [AVAudioNode] { engine.attach(n) }; engine.connect(player, to: bend, format: format); engine.connect(bend, to: place, format: format); engine.connect(place, to: engine.mainMixerNode, format: format); engine.mainMixerNode.outputVolume = volume }
      if !engine.isRunning { do { try engine.start() } catch { DispatchQueue.main.asyncAfter(deadline: .now() + c.seconds, execute: over); return } }
      bend.pitch = p.pitch; place.pan = [-0.05, 0.45, -0.2, 0.3, -0.12, 0.2, 0][c.line.who]; if mine != round { return }
      let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(pause * 44100))!; silence.frameLength = silence.frameCapacity; memset(silence.floatChannelData![0], 0, Int(silence.frameLength) * 4); player.scheduleBuffer(silence); player.scheduleBuffer(c.sound!, completionCallbackType: .dataPlayedBack) { _ in DispatchQueue.main.async(execute: over) }; player.play()
    }
  }
}
