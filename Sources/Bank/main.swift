import AppKit

signal(SIGPIPE, SIG_IGN)
let app = NSApplication.shared
let me: NSApplicationDelegate = CommandLine.arguments.dropFirst().first == "--window" ? Panes() : Menu()
app.setActivationPolicy(.accessory)
app.delegate = me
app.run()
