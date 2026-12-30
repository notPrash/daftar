import AppKit

signal(SIGPIPE, SIG_IGN) // Claude may quit while it is being written to; that is noticed elsewhere
let args = CommandLine.arguments
if args.contains("--check") { exit(Checks.run() ? 0 : 1) }
if let i = args.firstIndex(of: "--drive") { Checks.drive(args[i + 1]); exit(0) }
if let i = args.firstIndex(of: "--life") { exit(Checks.life(Double(args[i + 1])!, Float(args[i + 2])!) ? 0 : 1) }
if let i = args.firstIndex(of: "--incidents") { exit(Checks.incidents(args.count > i + 1 ? args[i + 1] : nil) ? 0 : 1) }
if args.contains("--reactions") { exit(Checks.reactions() ? 0 : 1) }
if let i = args.firstIndex(of: "--soak") { exit(Checks.soak(Double(args[i + 1])!) ? 0 : 1) }
if args.contains("--hear") { exit(Checks.hear() ? 0 : 1) }
if args.contains("--typing") { exit(Checks.typing() ? 0 : 1) }
if let i = args.firstIndex(of: "--scan") { Checks.scan(args.count > i + 1 ? args[i + 1] : nil); exit(0) }
if let i = args.firstIndex(of: "--tour") { Checks.tour(args[i + 1]); exit(0) }
if args.contains("--voices") { exit(Checks.voices() ? 0 : 1) }
if args.contains("--sounds") { exit(Checks.sounds() ? 0 : 1) }
if args.contains("--speed") { Checks.speed(); exit(0) }
if args.contains("--waits") { Checks.waits(); exit(0) }
if args.contains("--radio") { Checks.radio(); exit(0) }
if let i = args.firstIndex(of: "--film") { Checks.film(Array(args[(i + 1)...])); exit(0) }
if let i = args.firstIndex(of: "--icon") { Checks.icon(args[i + 1]); exit(0) }
let app = NSApplication.shared, delegate = AppDelegate()
app.delegate = delegate; app.setActivationPolicy(.regular); app.run()
