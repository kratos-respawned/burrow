import Foundation

struct ClaudeSession: Decodable, Equatable {
    let pid: Int32
    let sessionId: String
    let cwd: String
    let name: String?
    let status: String?

    var title: String { name ?? (cwd as NSString).lastPathComponent }
    var isWorking: Bool { status == "busy" }
}

extension Notification.Name {
    static let claudeSessionsChanged = Notification.Name("claudeSessionsChanged")
}

final class ClaudeSessions {
    static let shared = ClaudeSessions()
    private(set) var running: [ClaudeSession] = []

    var working: [ClaudeSession] { running.filter(\.isWorking) }

    func isWorking(in path: String) -> Bool {
        working.contains { $0.cwd == path || $0.cwd.hasPrefix(path == "/" ? "/" : path + "/") }
    }

    func session(containing path: String) -> ClaudeSession? {
        running.filter { path == $0.cwd || path.hasPrefix($0.cwd + "/") }.max { $0.cwd.count < $1.cwd.count }
    }

    func start() {
        refresh()
        let folder = open(sessionsFolder.path, O_EVTONLY | O_CLOEXEC)
        if folder >= 0 {
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: folder, eventMask: .write, queue: queue)
            source.setEventHandler { [weak self] in self?.refresh() }
            source.setCancelHandler { close(folder) }
            source.resume()
            folderWatch = source
        }
    }

    private let sessionsFolder = URL(fileURLWithPath: FileLook.home + "/.claude/sessions")
    private let queue = DispatchQueue(label: "claude-sessions", qos: .utility)
    private var folderWatch: DispatchSourceFileSystemObject?
    private var sessionWatches: [DispatchSourceProtocol] = []

    private func refresh() {
        queue.async { [self] in
            let files = ((try? FileManager.default.contentsOfDirectory(at: sessionsFolder, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension == "json" }
            let live = files.compactMap { file in read(file).map { (file, $0) } }
            watch(live)
            let found = live.map(\.1).sorted { $0.pid < $1.pid }
            DispatchQueue.main.async { [self] in
                guard found != running else { return }
                running = found
                NotificationCenter.default.post(name: .claudeSessionsChanged, object: nil)
            }
        }
    }

    // Claude rewrites a session file in place when its status flips, and a session can end without removing its file;
    // the folder watch sees neither.
    private func watch(_ live: [(file: URL, session: ClaudeSession)]) {
        sessionWatches.forEach { $0.cancel() }
        sessionWatches = live.compactMap { changes(of: $0.file) } + live.map { ending(of: $0.session.pid) }
    }

    private func changes(of file: URL) -> DispatchSourceProtocol? {
        let descriptor = open(file.path, O_EVTONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write, .extend, .delete, .rename], queue: queue)
        source.setEventHandler { [weak self] in self?.refresh() }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        return source
    }

    private func ending(of pid: Int32) -> DispatchSourceProtocol {
        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: queue)
        source.setEventHandler { [weak self] in self?.refresh() }
        source.resume()
        return source
    }

    private func read(_ file: URL) -> ClaudeSession? {
        guard let data = try? Data(contentsOf: file), let session = try? JSONDecoder().decode(ClaudeSession.self, from: data),
              kill(session.pid, 0) == 0 else { return nil }
        return session
    }
}
