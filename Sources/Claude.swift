import Foundation

/// Finds the `claude` program and starts it, always with your own sign-in and plan, never with a key.
enum Claude {
  /// Apps opened from the Finder don't get your terminal's search path, so the login shell is asked once.
  static let path: String = {
    let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh", extra = ["\(NSHomeDirectory())/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
    var own = ProcessInfo.processInfo.environment["DAFTAR_PATH"] ?? "" // for checks
    if own.isEmpty, let said = Projects.run(shell, ["-lic", "printf '\\n<%s>' \"$PATH\""], limit: 6), let r = said.range(of: "<[^<>]+>$", options: .regularExpression) { own = String(said[r].dropFirst().dropLast()) }
    return (own.split(separator: ":").map(String.init) + extra).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: ":")
  }()
  static var program: String? { path.split(separator: ":").map { $0 + "/claude" }.first { FileManager.default.isExecutableFile(atPath: $0) } }
  static let missing = "Claude Code is not on this Mac. Install it from claude.com/code, then open the office again."

  static func process(_ args: [String], in dir: String) -> Process? {
    guard let program else { return nil }; let p = Process(); p.executableURL = URL(fileURLWithPath: program); p.arguments = args; p.currentDirectoryURL = URL(fileURLWithPath: dir)
    // Private settings of a Claude that happened to start this app must not leak into its employees.
    var env = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CLAUDE") && !$0.key.hasPrefix("ANTHROPIC_") }; env["PATH"] = path; p.environment = env; return p
  }
  /// Every line a program prints, one by one, on the main thread.
  static func lines(_ pipe: Pipe, _ hear: @escaping ([String: Any]) -> Void, end: @escaping () -> Void) {
    var rest = Data()
    pipe.fileHandleForReading.readabilityHandler = { h in
      let d = h.availableData; if d.isEmpty { h.readabilityHandler = nil; DispatchQueue.main.async(execute: end); return }
      rest.append(d); var found: [[String: Any]] = []
      while let i = rest.firstIndex(of: 10) { if let o = try? JSONSerialization.jsonObject(with: rest[rest.startIndex..<i]) as? [String: Any] { found.append(o) }; rest = Data(rest[rest.index(after: i)...]) }
      if !found.isEmpty { DispatchQueue.main.async { found.forEach(hear) } }
    }
  }
  /// The new words in a line of a streamed answer.
  static func words(_ e: [String: Any]) -> String? {
    guard e["type"] as? String == "stream_event", e["parent_tool_use_id"] as? String == nil, let v = e["event"] as? [String: Any], let d = v["delta"] as? [String: Any], d["type"] as? String == "text_delta" else { return nil }; return d["text"] as? String
  }
}

/// One conversation: with an employee in their project, or with your assistant.
// shortcut: speaks the line format the Claude Agent SDK uses, which is not documented for direct use;
// follow the SDK's changes if a Claude update breaks it
final class Agent: ObservableObject {
  struct Line: Codable, Equatable, Identifiable { enum Who: String, Codable { case you, them, step, problem }; var id = UUID(); var who: Who, text: String }
  struct Ask: Identifiable { var id, tool: String, input: [String: Any], suggestion: [String: Any]?
    var always: String? { switch suggestion?["type"] as? String { case "setMode": return "Yes to all file changes"; case "addRules": return "Yes, and stop asking about this"; default: return nil } } }
  @Published private(set) var log: [Line] = []
  @Published private(set) var asks: [Ask] = []
  @Published private(set) var busy = false
  @Published private(set) var partial = ""
  @Published var unread = false
  private(set) var awake = false, time = Date.distantPast, session: String?
  let dir: String, helper: Bool; var model = "", about: () -> String = { "" }, folders: () -> [String] = { [] }, changed: (Agent) -> Void = { _ in }
  private var process: Process?, input: FileHandle?, stopping = false, idle: DispatchWorkItem?, complaint = "", started = 0
  static var idleLimit = 300.0 // an idle Claude holds hundreds of MB, so it goes home and resumes the conversation when you come back

  init(_ dir: String, helper: Bool = false, log: [Line] = [], session: String? = nil) { (self.dir, self.helper, self.log, self.session) = (dir, helper, log, session) }

  func restore(_ l: [Line], _ s: String?) { log = l; session = s }

  // Run like this, Claude skips its "do you trust this folder?" question. Until you have said yes to that question in Claude itself,
  // a project's own hooks and servers stay off, so a download cannot run code just because you talked to it.
  static func trusts(_ dir: String) -> Bool {
    guard let d = FileManager.default.contents(atPath: Projects.home + "/.claude.json"), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let p = (o["projects"] as? [String: Any])?[dir] as? [String: Any] else { return false }; return p["hasTrustDialogAccepted"] as? Bool == true
  }
  private var args: [String] {
    var a = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--include-partial-messages", "--permission-mode", "manual", "--permission-prompt-tool", "stdio", "--disallowedTools", "AskUserQuestion"]
    if helper { a += ["--system-prompt", about(), "--tools", "WebSearch,WebFetch,Read,Glob,Grep", "--allowedTools", "WebSearch", "--setting-sources", "user"]; for f in folders() { a += ["--add-dir", f] } }
    else { a += ["--append-system-prompt", "The user talks to you in a small panel on a laptop screen inside an app. Keep replies short. Simple Markdown is fine, tables are not."]; if !Self.trusts(dir) { a += ["--setting-sources", "user"] } }
    if !model.isEmpty { a += ["--model", model] }; if let session { a += ["--resume", session] }; return a
  }

  private func note(_ who: Line.Who, _ text: String) { time = Date(); log.append(Line(who: who, text: text)); if log.count > 400 { log.removeFirst(log.count - 400) } }
  func say(_ text: String) {
    idle?.cancel(); note(.you, text); busy = true; unread = false; stopping = false; partial = ""
    let words: [String: Any] = ["type": "user", "message": ["role": "user", "content": text]]; if process == nil { queued.append(words); if !starting { start() } } else { send(words) }; changed(self)
  }
  private var queued: [[String: Any]] = [], starting = false
  private func start() {
    awake = false; starting = true; complaint = ""; started += 1; let mine = started, args = args, dir = dir
    DispatchQueue.global(qos: .userInitiated).async { // finding claude asks the login shell, which can take a second
      let p = Claude.process(args, in: dir), out = Pipe(), err = Pipe(), inn = Pipe(); var trouble = p == nil ? Claude.missing : nil
      if let p {
        (p.standardOutput, p.standardError, p.standardInput) = (out, err, inn)
        err.fileHandleForReading.readabilityHandler = { [weak self] h in let d = h.availableData; if d.isEmpty { h.readabilityHandler = nil; return }; DispatchQueue.main.async { self.map { $0.complaint = String(($0.complaint + String(decoding: d, as: UTF8.self)).suffix(1500)) } } }
        Claude.lines(out, { [weak self] e in if self?.started == mine { self?.hear(e) } }, end: { [weak self] in if self?.started == mine { self?.gone() } })
        do { try p.run() } catch { trouble = error.localizedDescription; out.fileHandleForReading.readabilityHandler = nil }
      }
      DispatchQueue.main.async { [weak self] in
        guard let self, self.started == mine else { p?.terminate(); return }; self.starting = false
        if let trouble { self.queued = []; self.note(.problem, trouble); self.busy = false; self.changed(self); return }
        self.process = p; self.input = inn.fileHandleForWriting; let words = self.queued; self.queued = []; if self.stopping { self.quit(); return }; words.forEach(self.send)
      }
    }
  }
  private func gone() {
    starting = false; queued = []; process = nil; input = nil; asks = []; partial = ""
    if busy { let why = complaint.trimmingCharacters(in: .whitespacesAndNewlines); if stopping { note(.step, "Stopped") } else { note(.problem, why.isEmpty ? "Claude quit without saying why. Send your message again." : why); if why.contains("No conversation found") { session = nil } } }
    busy = false; changed(self)
  }
  private func send(_ m: [String: Any]) { if let d = try? JSONSerialization.data(withJSONObject: m) { try? input?.write(contentsOf: d + Data([10])) } } // if it quit in between, `gone` says so

  private func hear(_ e: [String: Any]) {
    let type = e["type"] as? String ?? "", sub = e["subtype"] as? String
    if let w = Claude.words(e) { partial += w; return }
    switch type {
    case "system" where sub == "init": idle?.cancel(); session = e["session_id"] as? String; awake = true; busy = true // a job left running can start a new turn by itself
    case "assistant" where e["parent_tool_use_id"] as? String == nil:
      for part in ((e["message"] as? [String: Any])?["content"] as? [[String: Any]]) ?? [] {
        if let t = (part["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), part["type"] as? String == "text", !t.isEmpty { partial = ""; note(.them, t) }
        if part["type"] as? String == "tool_use" { note(.step, Self.describe(part["name"] as? String ?? "", part["input"] as? [String: Any] ?? [:], dir)) }
      }
    case "control_request": if let r = e["request"] as? [String: Any], r["subtype"] as? String == "can_use_tool" { asks.append(Ask(id: e["request_id"] as? String ?? "", tool: r["tool_name"] as? String ?? "", input: r["input"] as? [String: Any] ?? [:], suggestion: (r["permission_suggestions"] as? [[String: Any]])?.first)) }
    case "control_cancel_request": asks.removeAll { $0.id == e["request_id"] as? String }
    case "result":
      busy = false; asks = []; partial = ""; unread = !stopping; let bad = e["is_error"] as? Bool == true
      if stopping { note(.step, "Stopped") } else if bad { let why = e["result"] as? String ?? "Something went wrong. Send your message again."; if log.last?.text == why { log.removeLast() }; note(.problem, why) } // Claude already said it as a normal reply
      rest()
    default: return }
    changed(self)
  }
  private func rest() { // a message sent after this starts a fresh one that remembers everything
    idle?.cancel(); let w = DispatchWorkItem { [weak self] in self?.letGo() }; idle = w; DispatchQueue.main.asyncAfter(deadline: .now() + Self.idleLimit, execute: w)
  }
  private func letGo() { if busy || starting { return }; started += 1; try? input?.close(); process = nil; input = nil }

  /// Anything but a clear yes is a no.
  enum Answer { case yes, always, no }
  func answer(_ id: String, _ a: Answer) {
    guard let ask = asks.first(where: { $0.id == id }) else { return }; asks.removeAll { $0.id == id }; var r: [String: Any]
    if a == .no { r = ["behavior": "deny", "message": "The user said no to this. Do not try it another way. Say what you wanted to do and wait."] }
    else { r = ["behavior": "allow", "updatedInput": ask.input]; if a == .always, var rule = ask.suggestion { rule["destination"] = "session"; r["updatedPermissions"] = [rule] } } // for this conversation only, never saved into the project
    send(["type": "control_response", "response": ["subtype": "success", "request_id": id, "response": r]]); changed(self)
  }
  func stop() {
    if !busy { return }; stopping = true
    if awake { send(["type": "control_request", "request_id": "stop-\(started)-\(log.count)", "request": ["subtype": "interrupt"]]) } else { process?.terminate() } // still starting up, so there is nothing to interrupt yet
  }
  func quit() { process?.terminate() }
  /// Forgets the conversation and starts with a clean page.
  func fresh() { quit(); started += 1; starting = false; queued = []; process = nil; input = nil; log = []; asks = []; session = nil; busy = false; partial = ""; unread = false; changed(self) }
  func reload() { if !busy { letGo() } } // the next message starts Claude again, with the new model

  static func describe(_ tool: String, _ input: [String: Any], _ dir: String) -> String {
    func s(_ k: String) -> String? { (input[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }
    if tool == "Bash" { return "Run " + (s("command") ?? "") }
    let file = s("file_path").map { $0.hasPrefix(dir + "/") ? String($0.dropFirst(dir.count + 1)) : $0 }, what = file ?? s("pattern") ?? s("url") ?? s("query") ?? s("description") ?? ""
    let names = ["Read": "Read", "Write": "Write", "Edit": "Change", "Glob": "Look for", "Grep": "Search for", "WebSearch": "Search the web for", "WebFetch": "Open", "TodoWrite": "Plan the steps", "Task": "Ask a helper to"]; return "\(names[tool] ?? tool) \(what)".trimmingCharacters(in: .whitespaces)
  }
  /// You approve from this text, so it has to be the whole thing.
  static func inFull(_ a: Ask) -> String {
    func s(_ k: String) -> String { a.input[k] as? String ?? "" }
    switch a.tool { case "Bash": return s("command"); case "Write": return s("content"); case "Edit": return "Replace:\n\(s("old_string"))\n\nWith:\n\(s("new_string"))"
    default: return (try? JSONSerialization.data(withJSONObject: a.input, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) } ?? "" }
  }
}

/// One answer from one model, streamed. Used by everyone at the meeting table.
final class Voice {
  private var process: Process?; private var over = false
  private(set) var sources = Set<String>() // pages the web search really returned
  /// `more` gets the words as they come, `done` the whole answer or what went wrong.
  func speak(model: String, role: String, prompt: String, web: Bool, more: @escaping (String) -> Void, looking: @escaping (String) -> Void, done: @escaping (Result<String, Projects.Trouble>) -> Void) {
    var a = ["-p", "--safe-mode", "--model", model, "--system-prompt", role, "--output-format", "stream-json", "--include-partial-messages", "--verbose", "--no-session-persistence", "--strict-mcp-config", "--tools", web ? "WebSearch" : ""]; if web { a += ["--allowedTools", "WebSearch"] }
    var all = "", said = "", finished = false, complaint = ""; func finish(_ r: Result<String, Projects.Trouble>) { if finished { return }; finished = true; if !over { done(r) } }
    func hear(_ e: [String: Any]) {
      if over { return }; if let w = Claude.words(e) { all += w; more(w); return }; let type = e["type"] as? String
      if type == "assistant" { for part in ((e["message"] as? [String: Any])?["content"] as? [[String: Any]]) ?? [] { if part["type"] as? String == "tool_use" { if let q = (part["input"] as? [String: Any])?["query"] as? String { looking(q) }; if !all.isEmpty { all += "\n" } }; if part["type"] as? String == "text", let t = part["text"] as? String { said += t } } }
      if web && type == "user", let d = try? JSONSerialization.data(withJSONObject: e, options: .withoutEscapingSlashes) { let t = String(decoding: d, as: UTF8.self); if let r = try? NSRegularExpression(pattern: "https?://[^\\s\"'\\\\)\\]<>]+") { for m in r.matches(in: t, range: NSRange(t.startIndex..., in: t)) { if let q = Range(m.range, in: t) { sources.insert(Sheet.key(String(t[q]))) } } } }
      if type == "result" { let r = e["result"] as? String ?? ""; if e["is_error"] as? Bool == true { finish(.failure(.init(r.isEmpty ? "No answer came. Try again." : r))) } else { finish(.success(all.isEmpty ? (said.isEmpty ? r : said) : all)) } }
    }
    DispatchQueue.global(qos: .userInitiated).async { // finding and starting claude can take a second
      let empty = Store.folder.appendingPathComponent("Meeting room").path; try? FileManager.default.createDirectory(atPath: empty, withIntermediateDirectories: true)
      guard let p = Claude.process(a, in: empty) else { DispatchQueue.main.async { finish(.failure(.init(Claude.missing))) }; return }
      let out = Pipe(), inn = Pipe(), err = Pipe(); (p.standardOutput, p.standardInput, p.standardError) = (out, inn, err)
      err.fileHandleForReading.readabilityHandler = { h in let d = h.availableData; if d.isEmpty { h.readabilityHandler = nil; return }; DispatchQueue.main.async { complaint = String((complaint + String(decoding: d, as: UTF8.self)).suffix(600)) } }
      Claude.lines(out, hear, end: { finish(.failure(.init(complaint.isEmpty ? "Claude quit without saying why. Try again." : complaint))) })
      do { try p.run() } catch { out.fileHandleForReading.readabilityHandler = nil; DispatchQueue.main.async { finish(.failure(.init(error.localizedDescription))) }; return }
      DispatchQueue.main.async { if self.over { p.terminate() } else { self.process = p } }
      try? inn.fileHandleForWriting.write(contentsOf: Data(prompt.utf8)); try? inn.fileHandleForWriting.close()
    }
  }
  func stop() { over = true; process?.terminate() }
}

/// What the office remembers between days: conversations and meetings.
struct Store: Codable {
  struct Talk: Codable { var log: [Agent.Line], session: String? }
  var talks: [String: Talk] = [:], helper: Talk?, older: [Talk] = [], model = "", meetings: [Minutes] = []
  static let folder = ProcessInfo.processInfo.environment["DAFTAR_HOME"].map { URL(fileURLWithPath: $0 + "/Library/Application Support/Daftar") } ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Daftar")
  private static var file: URL { folder.appendingPathComponent("office.json") }
  static func load() -> Store {
    guard let d = try? Data(contentsOf: file) else { return Store() }
    if let s = try? JSONDecoder().decode(Store.self, from: d) { return s }
    try? FileManager.default.moveItem(at: file, to: folder.appendingPathComponent("office-unreadable-\(Int(Date().timeIntervalSince1970)).json")); return Store() // kept, never overwritten
  }
  func save() { try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true); if let d = try? JSONEncoder().encode(self) { try? d.write(to: Self.file, options: .atomic) } }
}
