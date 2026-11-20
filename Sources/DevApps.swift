import AppKit

enum DevApps {
    static var terminal: URL? { apps.terminal }
    static var editor: URL? { apps.editor }

    static func warmUp() {
        DispatchQueue.global(qos: .utility).async { _ = apps }
    }

    static func openInTerminal(_ folder: String) {
        guard let terminal else { return }
        NSWorkspace.shared.open([URL(fileURLWithPath: folder)], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
    }

    static func openInEditor(_ urls: [URL]) {
        guard let editor else { urls.forEach { _ = NSWorkspace.shared.open($0) }; return }
        NSWorkspace.shared.open(urls, withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
    }

    // A script file lets the terminal run claude and keep a shell open after it exits.
    static func startClaude(in folder: String) {
        guard let terminal else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let scripts = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Burrow/run")
            try? FileManager.default.createDirectory(at: scripts, withIntermediateDirectories: true)
            let script = scripts.appendingPathComponent(folder.replacingOccurrences(of: "/", with: "_"))
            let quoted = "'" + folder.replacingOccurrences(of: "'", with: "'\\''") + "'"
            try? "#!/bin/zsh -il\ncd \(quoted) && claude\nexec zsh -il\n".write(to: script, atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
            NSWorkspace.shared.open([script], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    static func name(of app: URL?) -> String {
        app.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? "App"
    }

    private static let apps: (terminal: URL?, editor: URL?) = (
        terminal: app(Config.current.terminal) ?? app("com.apple.Terminal"),
        editor: app(Config.current.editor)
    )

    private static func app(_ bundleId: String) -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId)
    }
}
