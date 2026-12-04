import Foundation

// ripgrep reads file contents faster than anything we would write here, and already honours .gitignore.
final class TextSearch {
    static let isAvailable = TextSearchRun.ripgrep != nil

    func search(_ text: String, in roots: [String], update: @escaping (_ items: [FileItem], _ isDone: Bool, _ milliseconds: Double) -> Void) {
        cancel()
        let mine = generation
        let run = TextSearchRun(text: text, roots: roots) { [weak self] items, isDone, milliseconds in
            if self?.generation == mine { update(items, isDone, milliseconds) }
        }
        current = run
        DispatchQueue.main.asyncAfter(deadline: .now() + typingPause) { [weak self] in
            if self?.generation == mine { run.start() }
        }
    }

    func cancel() {
        generation += 1
        current?.stop()
        current = nil
    }

    private var generation = 0
    private var current: TextSearchRun?
    private let typingPause = 0.15
}

private final class TextSearchRun {
    static let ripgrep = ["/opt/homebrew/bin/rg", "/usr/local/bin/rg"].first(where: FileManager.default.isExecutableFile)

    init(text: String, roots: [String], update: @escaping ([FileItem], Bool, Double) -> Void) {
        self.text = text
        self.roots = roots
        self.update = update
    }

    func start() {
        queue.async { [self] in
            started = .now()
            roots.forEach(launch)
            if running == 0 { finish() }
        }
    }

    func stop() {
        queue.async { [self] in
            isDone = true
            processes.forEach { $0.terminate() }
        }
    }

    private let text: String
    private let roots: [String]
    private let update: ([FileItem], Bool, Double) -> Void
    private let rules = SkipRules(Config.current)
    private let queue = DispatchQueue(label: "text-search", qos: .utility)
    private let resultLimit = 300
    private var processes: [Process] = []
    private var found: [FileItem] = []
    private var running = 0
    private var isDone = false
    private var started = DispatchTime.now()
    private var lastShown = DispatchTime.now()

    private func launch(in root: String) {
        guard let ripgrep = Self.ripgrep else { return }
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: ripgrep)
        process.currentDirectoryURL = URL(fileURLWithPath: root)
        process.arguments = arguments(for: root)
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.qualityOfService = .utility
        guard (try? process.run()) != nil else { return }
        processes.append(process)
        running += 1
        DispatchQueue.global(qos: .utility).async { [self] in read(output.fileHandleForReading, root: root) }
    }

    private func arguments(for root: String) -> [String] {
        var arguments = ["--no-config", "--files-with-matches", "--fixed-strings", "--smart-case", "--no-messages", "--max-filesize", "4M"]
        for name in rules.folderNames { arguments += ["--glob", "!\(name)/"] }
        for package in FolderListing.knownPackages { arguments += ["--glob", "!*.\(package)/"] }
        for path in rules.paths where path.hasPrefix(root + "/") { arguments += ["--glob", "!" + path.dropFirst(root.count)] }
        return arguments + ["--", text, "."]
    }

    private func read(_ output: FileHandle, root: String) {
        var partial = Data()
        while let chunk = try? output.read(upToCount: 1 << 16), !chunk.isEmpty {
            partial.append(chunk)
            guard let end = partial.lastIndex(of: UInt8(ascii: "\n")) else { continue }
            let items = partial[..<end].split(separator: UInt8(ascii: "\n")).compactMap { line in
                FolderListing.item(atPath: root + String(decoding: line.dropFirst(), as: UTF8.self))
            }
            partial = Data(partial[(end + 1)...])
            queue.async { [self] in add(items) }
        }
        queue.async { [self] in
            running -= 1
            if running == 0 { finish() }
        }
    }

    private func add(_ items: [FileItem]) {
        guard !isDone else { return }
        found += items.prefix(resultLimit - found.count)
        if found.count >= resultLimit { return finish() }
        if DispatchTime.now().uptimeNanoseconds - lastShown.uptimeNanoseconds > 100_000_000 { show(isDone: false) }
    }

    private func finish() {
        guard !isDone else { return }
        isDone = true
        processes.forEach { $0.terminate() }
        show(isDone: true)
    }

    private func show(isDone: Bool) {
        lastShown = .now()
        let items = found.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        let milliseconds = Double(lastShown.uptimeNanoseconds - started.uptimeNanoseconds) / 1e6
        DispatchQueue.main.async { [update] in update(items, isDone, milliseconds) }
    }
}
