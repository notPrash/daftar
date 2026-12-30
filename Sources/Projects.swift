import Foundation

/// What is known about a project beyond its name.
struct Facts: Equatable {
  struct Commit: Equatable { var time: Date, message: String }
  var folder = "", about = "", made = "", file: String?, changed = Date.distantPast, commits: [Commit] = [], unsaved = 0, lastAsked = "", files = 0, hasSession = false
}

/// Finds your projects: folders that hold code, and folders you have used Claude in.
/// Everything here runs on its own queue, so a slow disk never stops the picture.
final class Projects {
  static let home = ProcessInfo.processInfo.environment["DAFTAR_HOME"] ?? NSHomeDirectory()
  static let asleepAfter = 60.0 * 86400
  // A folder is a project when it holds one of these. Downloads is full of loose web pages, so it is stricter.
  private static let places: [(String, [String])] = [("", [".git", "package.json", "backend", "index.html"]), ("Desktop", [".git", "package.json", "backend", "index.html"]), ("Documents", [".git", "package.json", "backend", "index.html"]), ("Downloads", [".git", "package.json"])]
  private static let skip: Set<String> = ["node_modules", "venv", "dist", "build", "__pycache__"]

  struct Found { var id: String, name: String, session: String? = nil, asked: Date? = nil, fromClaude = false, changed = Date.distantPast, file: String? = nil, files = 0, newHire = false, typing = false }
  let queue = DispatchQueue(label: "projects", qos: .utility)
  private var known: [String: Found] = [:], stream: FSEventStreamRef?, watched: [String] = [], dirty = Set<String>(), again = false, opened = 4 // how many of the places above may be read already
  var report: ([Found]) -> Void = { _ in } // on the main thread
  private(set) var complete = false
  var committed: (String, String) -> Void = { _, _ in }; private var commits: [String: String] = [:], asking = Set<String>() // a real commit just happened: folder, message

  // ---- Reading folders ----

  static func list(_ dir: String) -> [(name: String, folder: Bool)] {
    guard let d = opendir(dir) else { return [] }; defer { closedir(d) }
    var out: [(String, Bool)] = []
    while let e = readdir(d) { let type = e.pointee.d_type, name = withUnsafePointer(to: &e.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: 1024) { String(cString: $0) } }; if !name.hasPrefix(".") && !skip.contains(name) { out.append((name, type == DT_DIR)) } }
    return out
  }
  private static func newest(_ dir: String, _ best: inout Found, _ depth: Int = 0) {
    for (name, folder) in list(dir) {
      let full = dir + "/" + name
      // shortcut: looks 6 folders deep, raise it if a project keeps its code deeper than that
      if folder { if depth < 6 { newest(full, &best, depth + 1) }; continue }
      var s = stat(); if lstat(full, &s) != 0 { continue }
      best.files += 1; let t = Date(timeIntervalSince1970: Double(s.st_mtimespec.tv_sec)); if t > best.changed { best.changed = t; best.file = String(full.dropFirst(best.id.count + 1)) }
    }
  }
  static func tidy(_ folder: String) -> String {
    folder.replacingOccurrences(of: "-master$", with: "", options: .regularExpression).replacingOccurrences(of: "---[a-z0-9]{10,}$", with: "", options: .regularExpression).replacingOccurrences(of: "[-_]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
  }

  // ---- Claude's own notes ----

  private static func sessions() -> [(id: String, cwd: String, title: String, time: Date)] {
    let root = home + "/Library/Application Support/Claude/claude-code-sessions"; var out: [(id: String, cwd: String, title: String, time: Date)] = []
    for a in list(root) { for b in list("\(root)/\(a.name)") { for f in list("\(root)/\(a.name)/\(b.name)") where f.name.hasPrefix("local_") && f.name.hasSuffix(".json") {
      guard let d = FileManager.default.contents(atPath: "\(root)/\(a.name)/\(b.name)/\(f.name)"), let s = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let cwd = s["cwd"] as? String, let id = s["sessionId"] as? String, s["isArchived"] as? Bool != true else { continue } // or half written, then the next look finds it
      out.append((id, cwd, s["title"] as? String ?? "", Date(timeIntervalSince1970: (s["lastActivityAt"] as? Double ?? 0) / 1000)))
    } } }
    return out.sorted { $0.time < $1.time }
  }
  /// Claude's log for a folder. Only the end is read: these files reach 70 MB.
  static func transcript(_ dir: String) -> (time: Date, text: () -> String) {
    let logs = home + "/.claude/projects/" + String(dir.unicodeScalars.map { $0.isASCII && CharacterSet.alphanumerics.contains($0) ? Character($0) : "-" }); var latest: (Date, String, off_t) = (.distantPast, "", 0)
    for f in list(logs) where f.name.hasSuffix(".jsonl") { var s = stat(); let p = logs + "/" + f.name; if stat(p, &s) == 0 { let t = Date(timeIntervalSince1970: Double(s.st_mtimespec.tv_sec)); if t > latest.0 { latest = (t, p, s.st_size) } } }
    return (latest.0, {
      guard let h = FileHandle(forReadingAtPath: latest.1) else { return "" }; defer { try? h.close() }
      try? h.seek(toOffset: UInt64(max(0, latest.2 - 1_000_000))); return String(decoding: (try? h.readToEnd()) ?? Data(), as: UTF8.self)
    })
  }
  private static func fromEnd(_ text: String) -> AnyIterator<[String: Any]> {
    var lines = text.split(separator: "\n")
    return AnyIterator { while let l = lines.popLast() { if let o = try? JSONSerialization.jsonObject(with: Data(l.utf8)) as? [String: Any] { return o } }; return nil } // blank lines, or one cut in half
  }
  // The file's modified time lies (the app writes to finished sessions), so ask the last message instead.
  // shortcut: one step that runs over 10 minutes reads as stopped, raise the limit if that happens to you
  static func midTurn(_ text: String, now: Date = Date()) -> Bool {
    let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    for e in fromEnd(text) {
      guard let type = e["type"] as? String, type == "user" || type == "assistant", e["isSidechain"] as? Bool != true else { continue }
      guard let t = (e["timestamp"] as? String).flatMap({ f.date(from: $0) }), now.timeIntervalSince(t) < 600, let m = e["message"] as? [String: Any] else { return false }
      if type == "assistant" { let why = m["stop_reason"] as? String; return why == nil || why == "tool_use" }
      let words = m["content"] as? String ?? (m["content"] as? [[String: Any]])?.first?["text"] as? String ?? ""; return !words.hasPrefix("[Request interrupted")
    }
    return false
  }

  // ---- The staff list ----

  /// Looks again. Only folders that changed are read in full.
  func look() {
    var staff: [String: Found] = [:]; let fm = FileManager.default, closed = Self.places.dropFirst(opened).map { Self.home + "/" + $0.0 }
    for (place, marks) in Self.places.prefix(opened) { let dir = place.isEmpty ? Self.home : Self.home + "/" + place
      for d in Self.list(dir) where d.folder { let full = dir + "/" + d.name; if marks.contains(where: { fm.fileExists(atPath: full + "/" + $0) }) { staff[full] = Found(id: full, name: Self.tidy(d.name)) } } }
    let not = Set(Self.places.map { $0.0.isEmpty ? Self.home : Self.home + "/" + $0.0 })
    for s in Self.sessions() where !closed.contains(where: { s.cwd.hasPrefix($0) }) {
      if let f = staff[s.cwd], !f.fromClaude { staff[s.cwd]!.session = s.id; staff[s.cwd]!.asked = s.time }
      else if !not.contains(s.cwd), !Self.list(s.cwd).isEmpty { staff[s.cwd] = Found(id: s.cwd, name: s.title.isEmpty ? Self.tidy((s.cwd as NSString).lastPathComponent) : s.title, session: s.id, asked: s.time, fromClaude: true) }
    }
    let stale = dirty; dirty = []; let all = Array(staff.keys); var fresh = [Found?](repeating: nil, count: all.count)
    fresh.withUnsafeMutableBufferPointer { b in let out = b.baseAddress!; DispatchQueue.concurrentPerform(iterations: all.count) { i in
      var f = staff[all[i]]!; if let k = known[f.id], !stale.contains(f.id) { (f.changed, f.file, f.files) = (k.changed, k.file, k.files) } else { Self.newest(f.id, &f) }
      let top = Self.list(f.id); f.newHire = top.count == 1 && top[0].name == "README.md" && f.session == nil
      let log = Self.transcript(f.id); f.typing = (Date().timeIntervalSince(log.time) < 600 && Self.midTurn(log.text())); (out + i).pointee = f } }
    known = Dictionary(uniqueKeysWithValues: fresh.compactMap { $0 }.map { ($0.id, $0) }); let list = Array(known.values)
    let done = opened == Self.places.count; DispatchQueue.main.async { self.complete = done; self.report(list) }
    if done { watch(all.sorted()) }
  }

  /// macOS tells us which folders change, so nothing is read over and over.
  private func watch(_ dirs: [String]) {
    if dirs == watched { return }; watched = dirs
    if let s = stream { FSEventStreamStop(s); FSEventStreamInvalidate(s); FSEventStreamRelease(s); stream = nil }
    var c = FSEventStreamContext(); c.info = Unmanaged.passUnretained(self).toOpaque()
    let paths = dirs + [Self.home + "/.claude/projects", Self.home + "/Library/Application Support/Claude/claude-code-sessions"]
    stream = FSEventStreamCreate(nil, { _, info, n, paths, _, _ in
      let me = Unmanaged<Projects>.fromOpaque(info!).takeUnretainedValue(), p = unsafeBitCast(paths, to: NSArray.self) as! [String]; me.heard(p)
    }, &c, paths as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1.5, UInt32(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagIgnoreSelf))
    if let s = stream { FSEventStreamSetDispatchQueue(s, queue); FSEventStreamStart(s) }
  }
  private func heard(_ paths: [String]) {
    for p in paths where p.contains("/.git/logs") || p.contains("/.git/refs") { if let d = watched.first(where: { p.hasPrefix($0 + "/") }), asking.insert(d).inserted { queue.asyncAfter(deadline: .now() + 1) { [self] in
      asking.remove(d); let l = Self.git(d, "log", "-1", "--format=%H%x09%ct%x09%s").split(separator: "\t", maxSplits: 2).map(String.init); guard l.count == 3, commits[d] != l[0] else { return }; commits[d] = l[0]
      if Date().timeIntervalSince1970 - (Double(l[1]) ?? 0) < 60 { DispatchQueue.main.async { self.committed(d, l[2]) } } } } }
    for p in paths { if let d = watched.first(where: { p.hasPrefix($0 + "/") || p == $0 }), !p.contains("/node_modules/"), !p.contains("/.git/") { dirty.insert(d) } }
    if again { return }; again = true; queue.asyncAfter(deadline: .now() + 1.2) { self.again = false; self.look() } // many files at once count as one change
  }
  func start() {
    queue.async { for n in 1...Self.places.count { self.opened = n; self.look() } } // macOS asks about Desktop, Documents and Downloads, and waits for you; nobody else has to
    let t = DispatchSource.makeTimerSource(queue: queue); t.schedule(deadline: .now() + 15, repeating: 15, leeway: .seconds(3)); t.setEventHandler { [weak self] in self?.look() }; t.resume(); timer = t // new folders, and people who stopped typing
  }
  private var timer: DispatchSourceTimer?

  // ---- One project in detail ----

  func facts(_ id: String) -> Facts {
    let f = queue.sync { known[id] }, dir = id; var out = Facts(folder: id.replacingOccurrences(of: Self.home, with: "~"), file: f?.file, changed: f?.changed ?? .distantPast, files: f?.files ?? 0, hasSession: f?.session != nil)
    let git = DispatchGroup(); var log = "", dirtyFiles = ""
    DispatchQueue.global().async(group: git) { log = Self.git(dir, "log", "-4", "--format=%ct%x09%s") }; DispatchQueue.global().async(group: git) { dirtyFiles = Self.git(dir, "status", "--porcelain") }; git.wait()
    out.commits = log.split(separator: "\n").compactMap { let p = $0.split(separator: "\t", maxSplits: 1); return p.count == 2 ? Facts.Commit(time: Date(timeIntervalSince1970: Double(p[0]) ?? 0), message: String(p[1])) : nil }
    out.unsaved = dirtyFiles.isEmpty ? 0 : dirtyFiles.split(separator: "\n").count
    for e in Self.fromEnd(Self.transcript(id).text()) where e["type"] as? String == "last-prompt" { out.lastAsked = String((e["lastPrompt"] as? String ?? "").prefix(400)); break }
    (out.about, out.made) = Self.about(dir); return out
  }
  static func git(_ dir: String, _ args: String...) -> String { run("/usr/bin/git", ["-C", dir, "-c", "core.fsmonitor=false"] + args) ?? "" }
  /// Runs a small program and gives back what it printed, or nothing if it failed.
  static func run(_ tool: String, _ args: [String], limit: Double = 20) -> String? {
    let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = args; p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
    do { try p.run() } catch { return nil }
    let stop = DispatchWorkItem { p.terminate() }; DispatchQueue.global().asyncAfter(deadline: .now() + limit, execute: stop)
    let d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); stop.cancel(); return p.terminationStatus == 0 ? String(decoding: d, as: UTF8.self).trimmingCharacters(in: .newlines) : nil
  }

  /// In a few sentences what this is, taken from what is written in the project itself, and what it is made with.
  static func about(_ dir: String) -> (String, String) {
    func read(_ n: String) -> String? { FileManager.default.contents(atPath: dir + "/" + n).map { String(decoding: $0.prefix(200_000), as: UTF8.self) } }
    let names = list(dir).map(\.name); var text = ""
    if let n = names.first(where: { $0.lowercased() == "readme.md" }) ?? names.first(where: { $0.lowercased().hasPrefix("readme") }), let r = read(n) { text = plain(r) }
    let pack = read("package.json").flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    if text.isEmpty, let d = pack?["description"] as? String { text = d }
    if text.isEmpty, let h = read("index.html") { func grab(_ p: String) -> String? { h.range(of: p, options: [.regularExpression, .caseInsensitive]).map { String(h[$0]).replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression).replacingOccurrences(of: ".*content=[\"']|[\"'].*", with: "", options: .regularExpression) } }; text = [grab("<title>[^<]{2,200}</title>"), grab("<meta[^>]+name=[\"']description[\"'][^>]*content=[\"'][^\"']+[\"']")].compactMap { $0 }.joined(separator: "\n") }
    var made: [String] = []; let deps = Set(((pack?["dependencies"] as? [String: Any]) ?? [:]).keys).union(((pack?["devDependencies"] as? [String: Any]) ?? [:]).keys)
    for (k, n) in [("next", "Next.js"), ("expo", "Expo"), ("react-native", "React Native"), ("react", "React"), ("vue", "Vue"), ("svelte", "Svelte"), ("three", "Three.js"), ("electron", "Electron"), ("express", "Express"), ("vite", "Vite"), ("tailwindcss", "Tailwind"), ("typescript", "TypeScript"), ("firebase", "Firebase"), ("@supabase/supabase-js", "Supabase"), ("mongoose", "MongoDB"), ("prisma", "Prisma")] where deps.contains(k) { made.append(n) }
    if pack != nil && made.isEmpty { made.append("Node.js") }
    let below = names + ["backend", "server", "app", "src"].flatMap { s in names.contains(s) ? list(dir + "/" + s).map { s + "/" + $0.name } : [] }
    if let r = below.first(where: { $0.hasSuffix("requirements.txt") || $0.hasSuffix("pyproject.toml") }).flatMap(read)?.lowercased() { made.append("Python"); for (k, n) in [("fastapi", "FastAPI"), ("flask", "Flask"), ("django", "Django"), ("streamlit", "Streamlit"), ("torch", "PyTorch"), ("tensorflow", "TensorFlow"), ("anthropic", "Claude")] where r.contains(k) { made.append(n) } } else if below.contains(where: { $0.hasSuffix(".py") }) { made.append("Python") }
    for (e, n) in [("Package.swift", "Swift"), (".xcodeproj", "Swift"), (".swift", "Swift"), ("pubspec.yaml", "Flutter"), ("Cargo.toml", "Rust"), ("go.mod", "Go"), ("build.gradle", "Android"), ("pom.xml", "Java"), (".ino", "Arduino"), ("index.html", "Web page")] where !made.contains(n) && below.contains(where: { $0.hasSuffix(e) }) && !(n == "Web page" && !made.isEmpty) { made.append(n) }
    return (text, made.prefix(6).joined(separator: ", "))
  }
  /// The words of a README without pictures, badges, code and markup.
  static func plain(_ md: String) -> String {
    var out: [String] = [], code = false, first = true
    for var l in md.components(separatedBy: .newlines) {
      l = l.trimmingCharacters(in: .whitespaces); if l.hasPrefix("```") || l.hasPrefix("~~~") { code.toggle(); continue }; if code { continue }
      if first && l.hasPrefix("# ") { first = false; continue } // the name is on the screen already
      l = l.replacingOccurrences(of: "!\\[[^\\]]*\\]\\([^)]*\\)|<[^>]+>|^\\|?[-:| ]{4,}$", with: "", options: .regularExpression).replacingOccurrences(of: "\\[([^\\]]*)\\]\\([^)]*\\)", with: "$1", options: .regularExpression).replacingOccurrences(of: "\\*\\*|__|`", with: "", options: .regularExpression)
      l = l.replacingOccurrences(of: "^[*+-] ", with: "• ", options: .regularExpression).replacingOccurrences(of: "^#+ *", with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
      if l.isEmpty { if out.last != "" && !out.isEmpty { out.append("") } } else { out.append(l); first = false }
      if out.reduce(0, { $0 + $1.count }) > 1500 { break }
    }
    return out.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
  }

  // ---- Hiring, and opening things elsewhere ----

  struct Trouble: LocalizedError { let errorDescription: String?; init(_ s: String) { errorDescription = s } }
  static func folder(for name: String) -> String { name.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\\s+", with: "-", options: .regularExpression) }
  /// Makes the folder for a new project. Fails if it exists, so an existing project is never touched.
  func hire(_ name: String, _ job: String) throws -> String {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines), job = job.trimmingCharacters(in: .whitespacesAndNewlines)
    if name.range(of: "^[\\p{L}\\p{N}][\\p{L}\\p{N} _-]{0,49}$", options: .regularExpression) == nil { throw Trouble("Use letters, numbers, spaces or dashes in the name, up to 50 characters.") }
    if job.isEmpty { throw Trouble("Write what this project should do.") }
    let dir = Self.home + "/" + Self.folder(for: name)
    if mkdir(dir, 0o755) != 0 { throw Trouble(errno == EEXIST ? "You already have a folder called \(Self.folder(for: name)). Pick another name." : String(cString: strerror(errno))) }
    try "# \(name)\n\n\(job)\n".write(toFile: dir + "/README.md", atomically: true, encoding: .utf8); _ = Self.git(dir, "init", "-q"); queue.async { self.look() }
    return dir
  }
  /// Opens the project's own chat in the Claude app, or a Terminal with Claude in that folder.
  func openClaude(_ id: String) throws {
    if let s = queue.sync(execute: { known[id]?.session }) { _ = Self.run("/usr/bin/open", ["claude://claude.ai/epitaxy/" + s]); return }
    let quote = { (s: String) in "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }, dir = FileManager.default.temporaryDirectory.appendingPathComponent("daftar-" + UUID().uuidString), file = dir.appendingPathComponent("work.command")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); try "#!/bin/zsh\ncd \(quote(id)) && claude\n".write(to: file, atomically: true, encoding: .utf8); try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
    _ = Self.run("/usr/bin/open", ["-a", "Terminal", file.path])
  }
}
