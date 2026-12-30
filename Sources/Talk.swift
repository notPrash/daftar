import Foundation

/// What people say, in English and in Hinglish. Never about a project's real state: that comes only from facts.
struct Say { let en, hi: String; init(_ en: String, _ hi: String) { (self.en, self.hi) = (en, hi) } }
enum Tongue: String, CaseIterable, Codable { case english, hinglish, minimal
  var name: String { ["English", "Hinglish", "Hardly any words"][Self.allCases.firstIndex(of: self)!] } }

/// Who somebody is. Decided by the project's folder, so it never changes.
struct Nature {
  enum Kind: Int, CaseIterable { case chatty, lazy, tidy, nervous, foodie, grumpy, cheerful, proud }
  let kind: Kind, pace, bounce, stoop, swing: Float, leg: Bool, seated: Doing, standing: Doing, tea, chat, files, nap, window: Float
  init(_ kind: Kind, pace: Float, bounce: Float, stoop: Float = 0.02, swing: Float = 1, leg: Bool = false, seated: Doing = .rest, standing: Doing = .rest, tea: Float = 1, chat: Float = 1, files: Float = 1, nap: Float = 0.3, window: Float = 1) {
    (self.kind, self.pace, self.bounce, self.stoop, self.swing, self.leg, self.seated, self.standing, self.tea, self.chat, self.files, self.nap, self.window) = (kind, pace, bounce, stoop, swing, leg, seated, standing, tea, chat, files, nap, window)
  }
  init(_ seed: String) {
    var d = Dice(seed + "nature"); for _ in 0..<4 { _ = d.next() }; let k = Kind.allCases[Int(d.next() * 8)], v = d.between(0.94, 1.08), shakes = d.next() < 0.3
    switch k {
    case .chatty: self.init(k, pace: 1.15 * v, bounce: 0.6, swing: 1.25, leg: shakes, seated: .rest, standing: .hipHand, tea: 1.3, chat: 2.6, files: 0.6, nap: 0.1)
    case .lazy: self.init(k, pace: 0.82 * v, bounce: 0.1, stoop: 0.07, swing: 0.7, leg: shakes, seated: .behindHead, standing: .behindBack, tea: 1.2, chat: 0.8, files: 0.2, nap: 2.4)
    case .tidy: self.init(k, pace: 1.1 * v, bounce: 0.3, swing: 0.9, seated: .rest, standing: .behindBack, tea: 0.8, chat: 0.7, files: 2.4, nap: 0.05)
    case .nervous: self.init(k, pace: 1.32 * v, bounce: 0.8, stoop: 0.05, swing: 0.6, leg: true, seated: .chin, standing: .crossed, tea: 1, chat: 0.7, files: 1.3, nap: 0.05, window: 1.4)
    case .foodie: self.init(k, pace: 0.98 * v, bounce: 0.4, swing: 1, leg: shakes, seated: .sip, standing: .rest, tea: 2.6, chat: 1.2, files: 0.6, nap: 0.7)
    case .grumpy: self.init(k, pace: 0.95 * v, bounce: 0.05, stoop: 0.05, swing: 0.8, seated: .chin, standing: .crossed, tea: 1, chat: 0.9, files: 1, nap: 0.4)
    case .cheerful: self.init(k, pace: 1.2 * v, bounce: 1, stoop: 0, swing: 1.4, leg: shakes, seated: .rest, standing: .rest, tea: 1.2, chat: 1.8, files: 0.8, nap: 0.1, window: 1.3)
    case .proud: self.init(k, pace: 0.92 * v, bounce: 0.2, stoop: -0.05, swing: 1.05, seated: .behindHead, standing: .behindBack, tea: 0.9, chat: 1, files: 0.8, nap: 0.3, window: 1.6) }
  }
  /// Ritu, Imran, Shalini, Joseph, Harpreet, Banerjee, Mrs. Iyer, then the assistant.
  static let team: [Nature] = [
    Nature(.cheerful, pace: 1.3, bounce: 1, stoop: 0, swing: 1.4, standing: .rest, tea: 1.2, chat: 2, window: 1.4), Nature(.tidy, pace: 1.05, bounce: 0.3, seated: .chin, standing: .behindBack, chat: 0.8, files: 2.2, nap: 0.05), Nature(.proud, pace: 1.1, bounce: 0.4, stoop: -0.02, standing: .crossed, chat: 1.2, window: 2),
    Nature(.nervous, pace: 1.25, bounce: 0.4, swing: 0.9, leg: true, standing: .hipHand, tea: 1.6, chat: 0.8, nap: 0.1), Nature(.chatty, pace: 1.2, bounce: 0.6, swing: 1.3, seated: .behindHead, standing: .hipHand, tea: 1.4, chat: 2.4), Nature(.grumpy, pace: 0.86, bounce: 0.05, stoop: 0.07, seated: .chin, standing: .behindBack, tea: 1.4, chat: 1, nap: 0.6),
    Nature(.proud, pace: 0.8, bounce: 0.05, stoop: -0.03, swing: 0.6, standing: .behindBack, tea: 0.8, chat: 0.6, files: 0.6, nap: 0, window: 1.2), Nature(.tidy, pace: 1.1, bounce: 0.4, standing: .rest, tea: 0.8, chat: 0.6, files: 1.6, nap: 0)]
}

enum Speech {
  /// Small conversations. The first line belongs to whoever came over.
  static let chats: [[Say]] = [
    [Say("Tea?", "Chai?"), Say("You have to ask?", "Yeh bhi koi poochne ki baat hai?")],
    [Say("Who made this tea? There is no ginger in it.", "Yeh chai kisne banayi? Adrak hi nahi hai."), Say("There is no tea in it either.", "Chai bhi kahan hai isme.")],
    [Say("Who put the fan on five?", "Fan paanch pe kisne kiya?"), Say("Who put it on two?", "Do pe kisne kiya tha?"), Say("Leave it. The regulator is only for show.", "Chhodo. Regulator sirf dikhane ke liye hai.")],
    [Say("What is in your tiffin today?", "Aaj tiffin mein kya hai?"), Say("Same as yesterday. Want to swap?", "Kal wala hi. Badalna hai?"), Say("Mine is also yesterday.", "Mera bhi kal ka hi hai.")],
    [Say("You are late.", "Late ho gaye?"), Say("The traffic was early.", "Traffic jaldi aa gaya tha.")],
    [Say("Did you see the last over?", "Last over dekha kal?"), Say("I heard the whole building see it.", "Dekha nahi, poori building se suna.")],
    [Say("Where is my stapler?", "Mera stapler kahan hai?"), Say("Where is my pen from March?", "Aur mera March wala pen?"), Say("Forget the stapler.", "Stapler rehne do.")],
    [Say("What is the wifi password again?", "Wifi ka password kya hai?"), Say("On the notice board. Behind the calendar.", "Notice board pe hai. Calendar ke peeche.")],
    [Say("The printer made a new sound today.", "Aaj printer ne nayi awaaz nikali."), Say("Don't look it in the eye.", "Uski aankhon mein mat dekhna.")],
    [Say("This file is from 2009.", "Yeh file 2009 ki hai."), Say("Then it is still new here.", "Toh yahan ke hisaab se nayi hai.")],
    [Say("There is a meeting about having fewer meetings.", "Meeting kam karne pe meeting chal rahi hai."), Say("Since when?", "Kab se?"), Say("Since yesterday.", "Kal se.")],
    [Say("Are you coming on Monday?", "Monday ko aana hai?"), Say("My chair is. I will see.", "Kursi toh aayegi. Meri dekhte hain.")],
    [Say("Who waters this plant?", "Is paudhe ko paani kaun deta hai?"), Say("Everybody thinks somebody does.", "Sabko lagta hai koi aur deta hai.")],
    [Say("It is so hot today.", "Aaj kitni garmi hai."), Say("Sit under my fan. Two hundred a day.", "Mere fan ke neeche baith jao. Do sau roz.")],
    [Say("Is that the last biscuit?", "Yeh last biscuit hai?"), Say("It was.", "Tha.")],
    [Say("Your chair is making that sound again.", "Tumhari kursi phir bol rahi hai."), Say("At least someone here speaks up.", "Koi toh bolta hai yahan.")],
    [Say("New shirt?", "Naye kapde?"), Say("Old one. New iron.", "Purane hain. Istri nayi hai.")],
    [Say("What are you doing on Sunday?", "Sunday ka kya plan hai?"), Say("Sleeping in a different place.", "Alag jagah sona hai.")],
    [Say("Did anyone take a backup?", "Kisi ne backup liya tha?"), Say("I have a photo of the screen.", "Screen ki photo hai mere paas.")],
    [Say("It works on my laptop.", "Mere laptop pe toh chal raha hai."), Say("Then we send them your laptop.", "Toh laptop hi bhej dete hain.")],
    [Say("Why do we still keep that old computer?", "Woh purana computer ab tak kyun rakha hai?"), Say("It knows too much.", "Usko sab pata hai.")],
    [Say("The auto driver asked for three hundred!", "Auto wale ne teen sau maange!"), Say("And then?", "Phir?"), Say("I am still walking, in my heart.", "Dil se ab tak paidal hi hoon.")],
    [Say("Somebody finished my pickle.", "Mera achaar kisi ne khatam kar diya."), Say("Terrible. Was it mango?", "Bahut bura hua. Aam ka tha na?"), Say("How do you know?", "Tumhe kaise pata?")],
    [Say("The clock is five minutes fast.", "Ghadi paanch minute aage hai."), Say("So lunch comes early. Don't tell anyone.", "Toh lunch jaldi hota hai. Kisi ko batana mat.")],
    [Say("Can you hold this file for one minute?", "Ek minute yeh file pakadna."), Say("Last time that minute was a week.", "Pichli baar woh minute ek hafta chala tha.")],
  ]
  static let boss = [[Say("Look busy. The boss is watching.", "Busy dikho. Boss ki nazar idhar hai."), Say("This is my busy face.", "Yahi meri busy wali shakal hai.")]]
  static let lunch = [[Say("One bite. Only one.", "Ek bite. Bas ek."), Say("You said that about the last tiffin.", "Pichle tiffin pe bhi yahi bola tha.")], [Say("Mother packed too much again.", "Ghar se phir zyada aa gaya."), Say("Mothers never pack too much.", "Ghar ka khana kabhi zyada nahi hota.")]]
  static let night = [[Say("Are you not going home?", "Ghar nahi jaana?"), Say("The wifi is better here.", "Wifi yahan achha hai.")], [Say("It is so quiet now.", "Ab kitni shaanti hai."), Say("Don't say it. Somebody will call.", "Bolo mat. Kisi ka phone aa jayega.")]]

  /// What each kind of person keeps saying.
  static let habits: [Nature.Kind: [Say]] = [
    .chatty: [Say("One small thing, only two minutes!", "Ek chhoti si baat, bas do minute!"), Say("Did you hear?", "Suna kya?"), Say("I should not say this, but…", "Bolna nahi chahiye, par…")],
    .lazy: [Say("After tea.", "Chai ke baad."), Say("Tomorrow, for sure.", "Kal pakka."), Say("Why is it so far?", "Itna door kyun hai?")],
    .tidy: [Say("Who left this here?", "Yeh yahan kisne chhoda?"), Say("Everything has a place.", "Har cheez ki ek jagah hoti hai."), Say("I made a list of the lists.", "Lists ki bhi list bana li.")],
    .nervous: [Say("Was that sound normal?", "Yeh awaaz normal thi?"), Say("I am fine. All fine.", "Sab theek hai. Sab theek."), Say("Did somebody call me?", "Kisi ne bulaya kya?")],
    .foodie: [Say("Is something frying?", "Kuch tal raha hai kya?"), Say("One samosa is not eating.", "Ek samosa khana nahi hota."), Say("Is it lunch yet?", "Lunch ho gaya kya?")],
    .grumpy: [Say("In my time files stayed closed.", "Humare time mein file band rehti thi."), Say("Nobody listens to me.", "Meri koi sunta hi nahi."), Say("Hmm.", "Hmm.")],
    .cheerful: [Say("What a nice day!", "Kya mast din hai!"), Say("All good, all good!", "Sab badhiya!"), Say("Smile, it is free!", "Hasso, free hai!")],
    .proud: [Say("I have seen worse.", "Isse bura bhi dekha hai."), Say("Leave it to me.", "Mujh pe chhod do."), Say("Quality takes time.", "Quality mein time lagta hai.")]]
  static let tea = [Say("Half a glass is not a glass.", "Aadha glass, glass nahi hota."), Say("Now the day can start.", "Ab din shuru hoga."), Say("Too much sugar. Perfect.", "Cheeni zyada hai. Perfect.")]
  static let window = [Say("That tree got bigger.", "Yeh ped bada ho gaya."), Say("Somebody is drying a red shirt.", "Kisi ne laal shirt sukhayi hai."), Say("Look, the kite is still in the wire.", "Patang ab tak taar mein hai."), Say("So many wires.", "Kitne taar hain.")]
  static let clock = [Say("Still so early?", "Abhi itna hi baja?"), Say("Is that clock alive?", "Yeh ghadi zinda hai?")]
  static let phone = [Say("Hello? Yes. No. Yes.", "Hello? Haan. Nahi. Haan."), Say("Mummy, I am at work.", "Mummy, office mein hoon."), Say("No, I don't need a loan.", "Nahi, loan nahi chahiye."), Say("Five minutes away!", "Bas paanch minute mein!")]
  static let caught = [Say("I was resting my eyes!", "Aankhein aaram kar rahi thi!"), Say("I was thinking!", "Soch vichaar chal raha tha!"), Say("What? Who? Present!", "Kya? Kaun? Present!")]
  static let excuse = [Say("Side please.", "Zara side."), Say("Coming through.", "Ek minute, side dena."), Say("Sorry, sorry.", "Sorry, sorry.")]
  static let bell = [Say("Yes boss?", "Ji boss?"), Say("Coming!", "Ek second boss!"), Say("Not me, I hope.", "Mujhe toh nahi bulaya?")]
  static let stumble = [Say("I am fine! Nobody saw that.", "Kuch nahi hua! Kisi ne dekha nahi na?"), Say("That floor was not there before.", "Yeh floor pehle yahan nahi tha.")]
  static let help = [Say("Careful! Are you OK?", "Aaram se! Theek ho?"), Say("Let me help.", "Ruko, haath do.")]
}
