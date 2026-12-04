import AppKit

if CommandLine.arguments.dropFirst().first == "find" { FindCommand.run(Array(CommandLine.arguments.dropFirst(2))) }
let app = NSApplication.shared
app.delegate = AppDelegate.shared
app.setActivationPolicy(.regular)
app.run()
