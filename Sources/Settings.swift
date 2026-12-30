import SwiftUI

/// Everything you can choose, kept between days.
struct Wish: Codable, Equatable {
  var quality: Speed.Level?, fps = 0, still = false, gauge = false // fps 0: as many as suit the moment; still: less motion than macOS asks for
  var mood = Life.Mood.normal, surprises = true, walks = true, talk = true, tongue = Tongue.english, sounds: [String: Float] = [:]
  /// What an older version saved is laid over the usual values, so a new setting never loses the others.
  static func load(_ d: Data? = UserDefaults.standard.data(forKey: "wishes")) -> Wish {
    guard let d, let old = try? JSONSerialization.jsonObject(with: d) as? [String: Any], var all = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(Wish()))) as? [String: Any] else { return Wish() }
    for (k, v) in old { let was = all[k]; all[k] = v; if (try? JSONDecoder().decode(Wish.self, from: JSONSerialization.data(withJSONObject: all))) == nil { all[k] = was } }; return (try? JSONDecoder().decode(Wish.self, from: JSONSerialization.data(withJSONObject: all))) ?? Wish()
  }
  func save() { if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: "wishes") } }
  func sound(_ l: Speaker.Layer) -> Float { min(1, max(0, sounds[l.rawValue] ?? l.usual)) }
}

struct SettingsView: View {
  @ObservedObject var desk: Desk; @ObservedObject var radio: Radio
  var body: some View { Form {
    Section { Picker("How lively it is", selection: $desk.wish.mood) { ForEach(Life.Mood.allCases, id: \.self) { Text($0.name).tag($0) } }.pickerStyle(.segmented); Toggle("People get up and walk around", isOn: $desk.wish.walks)
      Toggle(isOn: $desk.wish.surprises) { Text("Little incidents"); Text("The air conditioner gives up, a pigeon comes in. Only in the picture: nothing touches your Mac, your files or Claude.") }
      Toggle(isOn: $desk.wish.talk) { Text("People in the meeting speak aloud"); Text("With the voices of your Mac. More natural ones can be downloaded in System Settings, Accessibility, Spoken Content, System Voice.") }
      Picker("What people say", selection: $desk.wish.tongue) { ForEach(Tongue.allCases, id: \.self) { Text($0.name).tag($0) } } } header: { Text("Office") }
    Section { Picker("Quality", selection: $desk.wish.quality) { Text("Automatic").tag(Speed.Level?.none); ForEach(Speed.Level.allCases, id: \.self) { Text($0.name).tag(Speed.Level?.some($0)) } }
      Picker("Pictures a second", selection: $desk.wish.fps) { Text("Automatic").tag(0); Text("At most 30").tag(30); Text("At most 60").tag(60); if (NSScreen.main?.maximumFramesPerSecond ?? 60) > 60 { Text("At most \(NSScreen.main!.maximumFramesPerSecond)").tag(NSScreen.main!.maximumFramesPerSecond) } }
      Toggle(isOn: $desk.wish.still) { Text("Less motion"); Text("No camera flights. Also on when Reduce Motion is on in System Settings.") }; Toggle(isOn: $desk.wish.gauge) { Text("Show speed"); Text("What every picture costs, for whoever works on Daftar.") } } header: { Text("Picture") }
    Section { Slider(value: Binding(get: { Double(radio.level) }, set: { radio.level = Int($0.rounded()) }), in: 0...5, step: 1) { Text("Everything, with the radio") }
      ForEach(Speaker.Layer.allCases, id: \.self) { l in LabeledContent(l.name) { HStack(spacing: 7) { Image(systemName: desk.wish.sound(l) == 0 ? "speaker.slash.fill" : "speaker.fill").font(.system(size: 10)).foregroundStyle(.secondary).frame(width: 15); Slider(value: Binding(get: { Double(desk.wish.sound(l)) }, set: { desk.wish.sounds[l.rawValue] = Float($0) }), in: 0...1).labelsHidden().accessibilityLabel(l.name) }.frame(width: 210) } }
      Button("Usual volumes") { desk.wish.sounds = [:] } } header: { Text("Sound") } footer: { Text("While the radio plays, the office keeps its voice down.").foregroundStyle(.secondary) }
  }.formStyle(.grouped).frame(minWidth: 460, idealWidth: 500, minHeight: 420, idealHeight: 700) }
}
