import Foundation
import simd

/// Lets small things go wrong and sends people to deal with them. All of it is theatre:
/// nothing here can reach a file, a project, the Mac's battery or Claude. One at a time, and everything is put back at the end.
final class Director {
  struct Incident { let name: String, weight: Float, rest: Double, big: Bool, can: (Director) -> Bool, run: (Director) -> Void
    init(_ name: String, _ weight: Float, rest: Double, big: Bool = false, can: @escaping (Director) -> Bool = { _ in true }, _ run: @escaping (Director) -> Void) { (self.name, self.weight, self.rest, self.big, self.can, self.run) = (name, weight, rest, big, can, run) } }
  unowned let o: Office, life: Life; var on = true
  private(set) var current: String?, began = 0.0, notices: [(text: String, when: Date)] = [], count = 0
  private var next = 240.0, last: [String: Double] = [:], undo: [() -> Void] = [], later: [(at: Double, of: Int, run: () -> Void)] = [] // of: which incident it belongs to, 0 for none
  var posted: () -> Void = {}

  // What can be seen of it
  var air: Float = 1, airOn = true, dip = -9.0, frozen: Person?, bird: Bird?, mouse: Mouse?
  init(_ o: Office, _ l: Life) { (self.o, life) = (o, l) }
  /// Lights go out for a second in a pretended power cut.
  var power: Float { let t = o.now - dip; return t > 1.6 || t < 0 ? 1 : t < 0.9 ? 0 : sin(t * 55) > 0 ? 1 : 0.1 }
  private var now: Double { o.now }

  // ---- Choosing ----

  func think() {
    let due = later.filter { now > $0.at }.sorted { $0.at < $1.at }; if !due.isEmpty { later.removeAll { now > $0.at }; for l in due where l.of == 0 || current != nil && l.of == count { l.run() } } // one of them may end the incident, so the list is not touched while they run
    if let b = bird, b.leaving { _ = b.at(now); if b.gone { bird = nil } }
    if current != nil && (now - began > 170 || o.inMeeting && now - began > 90) { end() } // never for ever
    if !on || life.still || current != nil || now < next || o.people.count < 4 { return }
    let ok = Self.all.filter { now - (last[$0.name] ?? -9999) > $0.rest * (life.mood == .chaotic ? 0.3 : 1) && !(life.mood == .calm && $0.big) && $0.can(self) }; guard !ok.isEmpty else { next = now + 20; return }
    var x = Float.random(in: 0..<ok.reduce(0) { $0 + $1.weight }); for i in ok { x -= i.weight; if x < 0 { begin(i); break } }
  }
  func begin(_ i: Incident) { if current != nil { end() }; current = i.name; began = now; last[i.name] = now; count += 1; i.run(self) }
  /// Everything back to normal, whatever state it was in.
  func end() { if current == nil { return }; current = nil; undo.reversed().forEach { $0() }; undo = []; later.removeAll { $0.of != 0 }; for p in o.everyone where !p.isTeam && !life.isTalking(p) { p.facing = nil }; next = now + Double.random(in: [1500...3000, 700...1500, 60...150][life.mood.rawValue]) }
  private func atEnd(_ f: @escaping () -> Void) { undo.append(f) }
  private func after(_ s: Double, _ f: @escaping () -> Void) { later.append((now + s, current == nil ? 0 : count, f)) }
  /// A slip on the notice board.
  func post(_ s: Say) { notices.insert((life.tongue == .hinglish ? s.hi : s.en, Date()), at: 0); if notices.count > 3 { notices.removeLast() }; posted() }

  // ---- People for the job ----

  private var joseph: Person { o.team[3] }
  /// Joseph if he can be spared, otherwise whoever is close.
  private func fixer(_ at: V3, but: Person? = nil) -> Person? { life.isFree(joseph) && joseph !== but && !o.inMeeting ? joseph : life.near(at, 40, but: but) }
  private func free(_ at: V3, _ n: Int, _ far: Float = 9, but: Person? = nil) -> [Person] { Array(o.everyone.filter { $0 !== but && life.isFree($0) && $0.mode == .sitting && simd_length($0.floor - at) < far }.sorted { simd_length($0.floor - at) < simd_length($1.floor - at) }.prefix(n)) }
  private func send(_ p: Person, _ at: V3, _ look: V3, _ acts: [Act], hurry: Float = 1.15) { p.hurry = hurry; life.start(p, "an incident", life.leave(p) + [.go(at), .turn(look)] + acts + life.home(p)) }
  private func stay(_ p: Person, _ acts: [Act]) { life.start(p, "an incident", acts) }
  /// People around turn their heads, and the closest say something.
  private func heads(_ at: V3, _ far: Float, _ lines: [Say], _ d: Doing = .rest, _ seconds: Double = 3.5) { for (k, p) in free(at, 5, far).enumerated() { p.facing = at; after(seconds + Double(k) * 0.4) { p.facing = nil }; if k < lines.count { let l = lines[k]; after(0.6 + Double(k) * 1.7) { [self] in if life.isFree(p) || p.busyWith == "an incident" { life.say(p, l) } } }; if d != .rest { stay(p, [.be(d, seconds)]) } } }
  private func behind(_ p: Person) -> V3 { V3(p.home.x + (p.home.x > 0 ? -1.12 : 1.12), 0, p.home.z - 0.05) }
  private func someone(_ ok: (Person) -> Bool = { _ in true }) -> Person? { o.everyone.filter { $0.isProject && life.isFree($0) && $0.mode == .sitting && ok($0) }.randomElement() }

  /// The one happy thing that is always true: a project really got a new commit.
  func celebrate(_ p: Person, _ message: String) {
    if !on || p.away { return }; p.cheer = now + 3.2; o.say(p, "Committed: \(message.prefix(70))", 5); o.sound(.clap); o.burst(p.top, [0xffc53d, 0xe8318a, 0x2fae6a, 0x2a6fdb], 16, 1.9)
    for (k, q) in free(p.floor, 3, 7, but: p).enumerated() { q.facing = p.top; after(3) { q.facing = nil }; after(0.5 + Double(k) * 0.5) { [self] in if life.isFree(q) { q.cheer = now + 1.8 } }; if k == 0 { after(1.4) { [self] in life.say(q, Say("Party! Samosas on you!", "Party! Samose tumhari taraf se!")) } } }
  }

  // ---- The library ----

  static let all: [Incident] = [
    Incident("the air conditioner", 1.2, rest: 2400, big: true) { d in // stops, everybody suffers, Joseph hits it in the right place
      let at = Life.air.at, unit = V3(-9.1, 2.6, 1.65); d.airOn = false; d.atEnd { d.airOn = true }; d.o.sound(.fanDying(0.8)); d.heads(at, 14, [Say("Why is it so quiet?", "Itni shaanti kyun hai?"), Say("The AC is dead.", "AC gaya."), Say("It was alive?", "Chal bhi raha tha?")])
      d.after(5) { d.post(Say("AC not working. Joseph is informed.", "AC band hai. Joseph ko bataya gaya hai.")); for p in d.free(at, 3, 16) { d.stay(p, [.take(.file), .be(.fan, 14), .take(nil)]) } }
      d.after(7) { guard let j = d.fixer(at) else { d.end(); return }; d.send(j, at, unit, [.be(.lookUp, 2), .say(Say("It only needs to know who is boss.", "Isko bas batana padta hai boss kaun hai.")), .take(.spanner), .be(.fix, 7), .run { _ in d.o.sound(.thud(5)) }, .be(.hipHand, 1.2), .run { _ in d.airOn = true; d.o.sound(.whoosh); d.post(Say("AC working. Do not touch it.", "AC chal raha hai. Haath mat lagana.")) }, .take(nil), .say(Say("There. Nobody touch it now.", "Ho gaya. Ab koi haath mat lagana.")), .run { _ in d.after(4) { d.end() } }]) }
    },
    Incident("a ceiling fan", 1.5, rest: 1500) { d in // grinds, slows down and stops; somebody pushes it on again
      guard let p = d.someone({ $0.fan > 0.8 && !$0.fanBroken }) else { d.end(); return }; d.atEnd { p.fanBroken = false }; d.o.sound(.fanDying(1 / (1 + simd_length(p.floor - d.o.cam.at) * 0.2))); p.fanBroken = true; let up = p.home + V3(0, 2.7, 0.3)
      d.after(2.5) { d.stay(p, [.be(.lookUp, 2.4), .say(Say("No. No no no. Not today.", "Nahi. Nahi nahi. Aaj nahi.")), .be(.lookUp, 2)]) }; d.after(5) { d.heads(p.floor, 5, [Say("Nobody maintains anything here.", "Yahan koi cheez theek nahi hoti."), Say("It worked since 1994.", "1994 se chal raha tha.")]) }
      d.after(9) { guard let j = d.fixer(p.floor, but: p) else { d.end(); return }; d.send(j, d.behind(p), up, [.be(.lookUp, 2), .take(.spanner), .be(.point, 1.5), .say(Say("Switch it off. Now on. Now off.", "Band karo. Chalu. Band.")), .be(.fix, 4), .run { _ in p.fanBroken = false; d.o.sound(.click) }, .be(.lookUp, 2.5), .take(nil), .say(Say("It was tired. We all are.", "Thak gaya tha. Hum bhi.")), .run { _ in d.after(3) { d.end() } }]) }
    },
    Incident("the power", 1, rest: 1800, big: true) { d in // only pretend: the real battery has its own message
      d.dip = d.now; d.o.sound(.buzz); d.heads(V3(0, 0, -6), 20, [Say("Save your work!", "Save karo sab!"), Say("Is it only us?", "Sirf humara gaya?")], .lookUp, 2.6); d.after(3.4) { d.dip = d.now; d.o.sound(.click) }; d.after(6) { d.heads(V3(0, 0, -4), 20, [Say("The inverter remembered us.", "Inverter ne sambhaal liya."), Say("Every day at this time.", "Roz isi time.")]) }; d.after(12) { d.end() }
    },
    Incident("the printer", 1.6, rest: 1200) { d in // paper, and then more paper
      let c = Life.copier; guard let p = d.life.near(c.at, 40), let q = d.life.near(c.at, 40, but: p) else { d.end(); return }; let paper = V3(6.6, 0, 8.55)
      d.send(p, c.at, c.look, [.run { _ in d.o.sound(.jam) }, .be(.fix, 3), .say(Say("It says: paper jam in tray 9.", "Likha hai: tray 9 mein paper jam.")), .be(.fix, 2.5), .run { _ in d.o.papers(paper, 5); d.o.sound(.paper) }, .be(.fix, 2.5), .run { _ in d.o.papers(paper, 8); d.o.sound(.paper) }, .say(Say("There is no tray 9!", "Tray 9 hai hi nahi!")), .be(.fix, 2.5), .run { _ in d.o.papers(paper, 12); d.o.sound(.paper) }, .be(.despair, 3), .wait(20) { _ in d.now - d.began > 32 }, .be(.fix, 3), .run { _ in d.o.clean(paper, 2) }, .say(Say("It printed my horoscope. In 2011.", "Isne mera horoscope print kiya. 2011 ka."))])
      d.after(9) { d.life.give(Life.tea[1], to: q); d.send(q, Life.tea[1].at, c.look, [.be(.crossed, 2), .say(Say("Did you try turning it upside down?", "Ulta karke dekha?")), .be(.crossed, 3), .say(Say("My cousin has the same one.", "Mere cousin ke paas bhi yahi hai.")), .be(.point, 1.5), .run { _ in d.after(12) { d.end() } }]) }
    },
    Incident("a frozen laptop", 1.6, rest: 1200) { d in // an office laptop in a play: the project behind it is never touched
      guard let p = d.someone({ $0.data.status == .awake && $0.desk != nil }) else { d.end(); return }; p.broken = true; d.frozen = p; d.atEnd { p.broken = false; d.frozen = nil }; d.o.sound(.buzz)
      d.stay(p, [.be(.startled, 1), .say(Say("It went blue! I touched nothing!", "Neela ho gaya! Maine kuch nahi kiya!")), .be(.despair, 5), .say(Say("Joseph! JOSEPH!", "Joseph! JOSEPH!")), .be(.wave, 3), .wait(45) { _ in !p.broken }, .say(Say("How did you do that?", "Yeh kaise kiya?")), .be(.laugh, 1.6)])
      d.after(8) { guard let j = d.fixer(p.floor, but: p) else { d.end(); return }; d.send(j, d.behind(p), p.home + V3(0, 0.9, 0.6), [.be(.crossed, 1.6), .say(Say("Did you turn it off and on?", "Band karke chalu kiya?")), .be(.fix, 4.5), .say(Say("Look away. It is shy.", "Udhar dekho. Sharmaata hai.")), .be(.fix, 3), .run { _ in p.broken = false; d.o.sound(.click) }, .be(.hipHand, 1.5), .say(Say("Off and on. Always off and on.", "Band, chalu. Hamesha band, chalu.")), .run { _ in d.after(3) { d.end() } }], hurry: 1.35) }
    },
    Incident("spilled tea", 1.7, rest: 900) { d in
      guard let p = d.someone({ $0.desk != nil }) else { d.end(); return }; let on = p.home + V3(0.34, 0.7755, 0.5); d.o.sound(.clink); d.o.spill(on, 0x9a5a2c); d.o.spill(p.home + V3(0.75, 0, 0.1), 0x9a5a2c); d.atEnd { d.o.clean(on, 1.4) }
      d.stay(p, [.be(.startled, 1.2), .say(Say("Not on the keyboard!", "Keyboard pe nahi!")), .be(.despair, 3), .wait(24) { _ in d.current != "spilled tea" }]); d.heads(p.floor, 5, [Say("There goes the good tea.", "Achhi wali chai gayi.")])
      d.after(3) { guard let q = d.life.near(p.floor, 20, but: p) else { d.end(); return }; d.send(q, d.behind(p), on, [.take(.file), .be(.fix, 4), .run { _ in d.o.clean(on, 1.4) }, .say(Say("Clean. It smells better than before.", "Saaf. Pehle se achhi khushboo hai.")), .take(nil), .run { _ in d.end() }], hurry: 1.4) }
    },
    Incident("the stuck cupboard", 1.1, rest: 1300) { d in
      let c = d.life.cupboard(Int.random(in: 0..<4)); guard let p = d.life.near(c.at, 40) else { d.end(); return }
      d.send(p, c.at, c.look, [.run { _ in d.o.sound(.cupboard) }, .be(.fix, 3), .say(Say("It opened yesterday.", "Kal toh khul rahi thi.")), .run { _ in d.o.sound(.thud(3)) }, .be(.fix, 3), .run { _ in guard let q = d.life.near(c.at, 40, but: p) else { return }; d.send(q, c.at + V3(c.at.x > 0 ? -0.75 : 0.75, 0, 0.1), c.look, [.say(Say("Pull and lift. Pull. And lift.", "Kheench ke upar. Kheench ke. Upar.")), .be(.point, 2), .be(.fix, 3)]) }, .wait(16) { _ in d.now - d.began > 30 }, .run { _ in d.o.sound(.thud(5)); d.o.sound(.cupboard) }, .take(.file), .say(Say("We needed the other cupboard.", "Doosri almirah chahiye thi.")), .run { _ in d.after(4) { d.end() } }])
    },
    Incident("a flickering tube light", 1.1, rest: 1000) { d in
      guard let p = d.someone({ $0.lamp > 0.8 }) else { d.end(); return }; let was = d.o.flickering; d.o.flickering = p.seat; d.atEnd { d.o.flickering = was }; d.o.sound(.buzz); d.stay(p, [.be(.lookUp, 2.2), .say(Say("Free disco.", "Free disco.")), .be(.lookUp, 1.5)])
      d.after(12) { d.heads(p.floor, 5, [Say("Hit the switch twice.", "Switch do baar dabao.")]); d.stay(p, [.be(.point, 1.4), .run { _ in d.o.sound(.click); d.o.flickering = was }, .be(.lookUp, 1.5), .run { _ in d.end() }]) }
    },
    Incident("a pigeon", 1.6, rest: 1100, can: { $0.o.hour > 6 && $0.o.hour < 18.5 }) { d in
      let k = Int.random(in: 0..<4), w = d.life.window(k), e: Float = k % 2 == 0 ? -1 : 1, b = Bird(from: V3(10.4 * e, 2.0, w.at.z), window: V3(8.6 * e, 2.1, w.at.z)); d.bird = b; d.atEnd { d.bird?.leave(d.now) }; let seat = Office.home([1, 0, 7, 6][k]); b.fly(to: [V3(5.5 * e, 2.35, w.at.z - 1), seat + V3(0.6, 0.79, 0.95)], d.now); d.o.sound(.bird(0.8))
      d.after(5) { d.heads(seat, 6, [Say("We have a new colleague.", "Naya staff aa gaya."), Say("Don't give it a login.", "Isko login mat dena.")], .rest, 6) }
      d.after(14) { guard let p = d.life.near(seat, 30) else { d.end(); return }; d.send(p, V3(seat.x + (seat.x > 0 ? -1.2 : 1.2), 0, seat.z), seat, [.be(.point, 1.2), .say(Say("Shoo! Out! No visitors!", "Hush! Bahar! Visitors mana hai!")), .run { _ in d.bird?.leave(d.now); d.o.sound(.bird(1)) }, .be(.wave, 2.2), .say(Say("It left something on my file.", "File pe kuch chhod gaya.")), .run { _ in d.after(3) { d.end() } }]) }
    },
    Incident("heavy rain", 1.1, rest: 3600, big: true) { d in
      d.o.rainUntil = d.now + Double.random(in: 150...260); d.after(4) { d.heads(V3(-8, 0, -4), 12, [Say("It is raining!", "Baarish!"), Say("My clothes are on the roof!", "Chhat pe kapde hain!")]) }; let w = d.life.window(Int.random(in: 0..<4)); if let p = d.life.near(w.at, 30) { d.send(p, w.at, w.look, [.be(.behindBack, 6), .say(Say("Now we need pakoras.", "Ab pakode chahiye.")), .be(.behindBack, 6)]) }; d.after(20) { d.end() } // the rain goes on by itself
    },
    Incident("a missing file", 1.2, rest: 1500) { d in
      let list = d.free(V3(0, 0, -5), 3, 30); guard list.count == 3 else { d.end(); return }; let (a, b, c) = (list[0], list[1], list[2]), k = Int.random(in: 0..<3), x = d.life.cupboard(k), y = d.life.cupboard(k + 1)
      d.send(a, x.at, x.look, [.say(Say("The Sharma file is gone.", "Sharma wali file gayab hai.")), .run { _ in d.o.sound(.cupboard) }, .be(.fix, 5), .be(.despair, 2), .wait(25) { _ in d.now - d.began > 34 }, .say(Say("Don't tell the boss.", "Boss ko mat batana."))])
      d.after(3) { d.send(b, y.at, y.look, [.run { _ in d.o.sound(.cupboard) }, .be(.fix, 6), .say(Say("Not here. But I found a mango.", "Yahan nahi hai. Aam mila hai.")), .be(.hipHand, 2)]) }
      d.after(12) { let t = Life.tea[0]; d.life.give(t, to: c); d.send(c, t.at, t.look, [.be(.fix, 3), .take(.file), .be(.laugh, 1.6), .say(Say("Found it! Under the kettle!", "Mil gayi! Kettle ke neeche!")), .run { _ in d.after(6) { d.end() } }], hurry: 1.4) }
    },
    Incident("a forgotten lunch", 0.9, rest: 5400, can: { $0.o.hour > 12.3 && $0.o.hour < 14.5 }) { d in
      guard let p = d.someone({ $0.desk != nil }), let q = d.life.near(p.floor, 12, but: p), q.desk != nil else { d.end(); return }; d.stay(p, [.be(.despair, 3), .say(Say("My lunch is at home. On the table.", "Mera tiffin ghar pe. Table pe.")), .be(.despair, 14), .be(.laugh, 2), .take(.tiffin), .be(.sip, 10), .take(nil)])
      d.after(5) { q.hurry = 1.2; d.life.start(q, "an incident", d.life.leave(q) + [.take(.tiffin), .go(d.behind(p)), .turn(p.floor), .say(Say("Half is yours. The bigger half.", "Aadha tumhara. Bada wala aadha.")), .be(.point, 1.5), .take(nil), .run { _ in d.after(5) { d.end() } }] + d.life.home(q)) }
    },
    Incident("slow internet", 1.1, rest: 1500) { d in // only inside the play: the Mac's real connection is never judged here
      let list = d.free(V3(0, 0, -3), 4, 16); guard list.count > 1 else { d.end(); return }; for (k, p) in list.enumerated() { d.stay(p, [.be(.rest, Double(k) * 1.4), .say([Say("Is it slow for you too?", "Tumhara bhi slow hai?"), Say("Mine is at 3 percent.", "Mera 3 percent pe hai."), Say("Who is watching videos?", "Video kaun dekh raha hai?"), Say("Not me!", "Main nahi!")][k]), .be([.chin, .despair, .crossed, .startled][k], 5)]) }
      d.after(9) { let n = Life.notice[0]; guard let j = d.fixer(n.at) else { d.end(); return }; d.send(j, V3(8.4, 0, 3.0), V3(8.9, 0, 3.6), [.be(.fix, 2.5), .run { _ in d.o.sound(.click) }, .say(Say("I count to ten. Slowly.", "Dus tak ginti. Aaram se.")), .be(.crossed, 4), .run { _ in d.o.sound(.click) }, .say(Say("Back. You are welcome.", "Aa gaya. Shukriya baad mein.")), .run { _ in d.after(3) { d.end() } }]) }
    },
    Incident("a loud chair", 1.2, rest: 700) { d in
      guard let p = d.someone() else { d.end(); return }; for k in 0..<4 { d.after(Double(k) * 1.1) { d.o.sound(.creak(1.6 / (1 + simd_length(p.floor - d.o.cam.at) * 0.25))); p.shove += V3(k % 2 == 0 ? 0.9 : -0.9, 0, 0.3) } }; d.after(2) { d.heads(p.floor, 5, [Say("Oil it, please.", "Isme tel daalo."), Say("It sings.", "Gaati hai.")]) }; d.after(4.6) { d.stay(p, [.say(Say("It was the chair!", "Kursi thi!")), .be(.rest, 2), .run { _ in d.end() }]) }
    },
    Incident("a delivery", 1.3, rest: 1300, can: { $0.o.hour > 8 && $0.o.hour < 20 }) { d in
      guard let p = d.someone({ $0.desk != nil }) else { d.end(); return }; let g = d.o.guest(0); g.carry = .parcel; let at = d.behind(p); d.atEnd { d.o.dismiss(g) }
      d.life.start(g, "an incident", [.go(V3(6.2, 0, 4.7)), .say(Say("Parcel! Who is Project?", "Parcel! Project kaun hai?")), .be(.rest, 1.6), .go(at), .turn(p.floor), .say(Say("Sign here. And here. And here.", "Yahan sign. Yahan bhi. Yahan bhi.")), .be(.point, 2.5), .take(nil), .be(.wave, 1.4), .go(Ways.stairs[1]), .hide(1), .run { _ in d.end() }])
      d.after(1) { d.stay(p, [.wait(60) { _ in simd_length(g.floor - at) < 0.4 }, .be(.wave, 1.5), .wait(8) { _ in g.carry == nil }, .take(.parcel), .be(.laugh, 1.4), .say(Say("I ordered this in March!", "Yeh March mein mangaya tha!")), .be(.rest, 3), .take(nil)]) }
    },
    Incident("sweets for everyone", 1.2, rest: 2400) { d in
      guard let p = d.someone({ $0.desk != nil }) else { d.end(); return }; let list = d.free(p.floor, 5, 14, but: p).filter { $0.desk != nil }; var acts: [Act] = d.life.leave(p) + [.take(.sweets), .say(Say("Sweets! My sister got engaged!", "Mithai! Behen ki sagai ho gayi!"))]
      for (k, q) in list.enumerated() { acts += [.go(d.behind(q)), .turn(q.floor), .run { _ in q.facing = p.top; d.life.say(q, [Say("Congratulations!", "Badhai ho!"), Say("Only one? I take two.", "Bas ek? Do toh banti hain."), Say("I am on a diet. Give me three.", "Diet pe hoon. Teen do."), Say("So sweet!", "Kya baat hai!"), Say("Again soon!", "Phir jaldi!")][k % 5]); d.after(2.5) { q.facing = nil } }, .be(.rest, 1.8)] }
      p.hurry = 1.15; d.life.start(p, "an incident", acts + [.take(nil), .run { _ in d.end() }] + d.life.home(p))
    },
    Incident("a mouse", 1.3, rest: 1300) { d in
      let side: Float = Bool.random() ? -1 : 1, z = Float.random(in: -8 ... -3), m = Mouse(path: [V3(8.95 * side, 0, z - 4), V3(8.7 * side, 0, z), V3(6 * side, 0, z + 0.9), V3(3.2 * side, 0, z + 0.4), V3(3.3 * side, 0, 1.6), V3(8.9 * side, 0, 1.3), V3(9.0 * side, 0, -2.4)], d.now); d.mouse = m; d.atEnd { d.mouse = nil }
      for k in 0..<3 { d.after(1.2 + Double(k) * 1.3) { for p in d.o.everyone where p.mode == .sitting && d.life.isFree(p) && simd_length(p.floor - m.at(d.now).0) < 2.4 { d.stay(p, [.be(.startled, 1.6), .say([Say("Something touched my foot!", "Pair pe kuch laga!"), Say("MOUSE!", "CHOOHA!"), Say("Not the computer kind!", "Computer wala nahi!")][k])]) } } }
      d.after(8) { if let p = d.life.near(m.at(d.now).0, 20) { d.send(p, V3(6 * side, 0, 1.75), V3(9 * side, 0, 1.3), [.be(.point, 1.4), .say(Say("It has gone behind the cupboard. It works there now.", "Almirah ke peeche gaya. Ab wahin kaam karega.")), .be(.hipHand, 2), .run { _ in d.end() }], hurry: 1.6) } else { d.end() } }
    },
    Incident("an inspection", 0.7, rest: 5400, big: true, can: { $0.o.hour > 9 && $0.o.hour < 18 }) { d in
      let g = d.o.guest(1); g.carry = .file; d.atEnd { d.o.dismiss(g) }; let far = -1.85 - 3 * Float(min(3, d.o.place.rows - 1)); d.post(Say("Inspection today. Look normal.", "Aaj inspection hai. Normal dikho."))
      d.after(0.5) { for p in d.o.everyone where p.isProject && p.mode == .sitting && p.doing == .asleep { d.stay(p, [.be(.startled, 0.8), .be(.rest, 25)]) }; for p in d.o.people.values where p.data.status == .asleep && p.mode == .sitting && simd_length(p.floor) < 13 { p.wake = d.now + 50 }; d.heads(V3(0, 0, -2), 8, [Say("Inspection! Sit straight!", "Inspection! Seedhe baitho!"), Say("Hide the biscuits!", "Biscuit chhupao!")]) }
      d.life.start(g, "an incident", [.go(V3(0, 0, 1.75)), .be(.read, 3), .go(V3(0, 0, far)), .be(.behindBack, 2.5), .say(Say("Hmm.", "Hmm.")), .be(.read, 3), .go(V3(-5.85, 0, far)), .be(.lookUp, 2.5), .say(Say("Interesting.", "Interesting.")), .go(V3(-5.85, 0, 1.75)), .run { d.life.give(Life.tea[0], to: $0) }, .go(Life.tea[0].at), .turn(Life.tea[0].look), .take(.glass), .be(.sip, 7), .say(Say("Good tea. Passed.", "Chai achhi hai. Pass.")), .take(.file), .go(Ways.stairs[1]), .hide(1), .run { _ in d.heads(V3(0, 0, -2), 9, [Say("We are safe until next year.", "Agle saal tak bach gaye.")]); d.after(4) { d.end() } }])
    },
    Incident("a light switched off", 1, rest: 900) { d in
      guard let p = d.someone({ $0.desk != nil && $0.lamp > 0.8 }), let q = d.life.near(p.floor, 9, but: p) else { d.end(); return }; d.atEnd { p.lightOff = false }
      d.send(q, d.behind(p), p.home + V3(0, 1.2, 1), [.run { _ in p.lightOff = true; d.o.sound(.click) }, .be(.laugh, 1.6), .say(Say("Saving electricity.", "Bijli bachao.")), .be(.hipHand, 2)]); d.after(1) { d.stay(p, [.wait(20) { _ in p.lightOff }, .be(.startled, 1), .say(Say("Hey! I was not even sleeping!", "Arre! Abhi toh aankh khuli thi!")), .be(.point, 2), .run { _ in p.lightOff = false; d.o.sound(.click) }, .be(.laugh, 1.4), .run { _ in d.after(2) { d.end() } }]) }
    },
    Incident("a dropped stack of files", 1.2, rest: 800) { d in
      let c = d.life.cupboard(Int.random(in: 0..<4)); guard let p = d.life.near(c.at, 40) else { d.end(); return }
      d.send(p, c.at, c.look, [.run { _ in d.o.sound(.cupboard) }, .be(.fix, 2.5), .take(.stack), .run { q in d.after(Double.random(in: 2.2...4)) { d.life.trip(q); d.after(12) { d.o.clean(q.floor, 2.5); d.end() } } }])
    },
  ]
}

/// A pigeon that comes in through the grille, sits where it should not, and leaves again.
final class Bird {
  private let from, window: V3; private var path: [V3], start = 0.0, sits = false; private(set) var gone = false, leaving = false
  init(from: V3, window: V3) { (self.from, self.window) = (from, window); path = [from] }
  func fly(to: [V3], _ now: Double) { path = [from, window] + to; start = now }
  func leave(_ now: Double) { if leaving { return }; path = [at(now).0, mix(at(now).0, window, 0.5) + V3(0, 0.5, 0), window, from]; start = now; leaving = true }
  /// Where it is, which way it looks and how much it flaps.
  func at(_ now: Double) -> (V3, Float, Float) {
    var left = Float(now - start) * 3.4; for (a, b) in zip(path, path.dropFirst()) { let d = simd_length(b - a); if left < d { let u = left / max(d, 0.01), p = mix(a, b, u) + V3(0, sin(u * .pi) * 0.12, 0); return (p, atan2(b.x - a.x, b.z - a.z), 1) }; left -= d }
    if leaving { gone = true }; let t = Float(now.truncatingRemainder(dividingBy: 100)); return (path.last!, 2.4 + sin(t * 0.7) * 0.9, 0)
  }
}
/// Runs along the wall with little stops.
struct Mouse { let path: [V3], start: Double; init(path: [V3], _ now: Double) { (self.path, start) = (path, now) }
  func at(_ now: Double) -> (V3, Float) { let t = now - start, run = t - (sin(t * 2.2) + 1) * 0.35; var left = Float(max(0, run)) * 2.3; for (a, b) in zip(path, path.dropFirst()) { let d = simd_length(b - a); if left < d { return (mix(a, b, left / d), atan2(b.x - a.x, b.z - a.z)) }; left -= d }; return (path.last! + V3(0, -1, 0), 0) } }
