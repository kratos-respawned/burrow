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
        // Claude rewrites a session file in place when its status flips, which a folder watch does not see.
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + statusCheckEvery, repeating: statusCheckEvery, leeway: .seconds(1))
        timer.setEventHandler { [weak self] in self?.refresh() }
        timer.resume()
        statusCheck = timer
    }

    private let sessionsFolder = URL(fileURLWithPath: FileLook.home + "/.claude/sessions")
    private let queue = DispatchQueue(label: "claude-sessions", qos: .utility)
    private let statusCheckEvery = 2.0
    private var folderWatch: DispatchSourceFileSystemObject?
    private var statusCheck: DispatchSourceTimer?

    private func refresh() {
        queue.async { [self] in
            let files = (try? FileManager.default.contentsOfDirectory(at: sessionsFolder, includingPropertiesForKeys: nil)) ?? []
            let found = files.filter { $0.pathExtension == "json" }.compactMap(read).sorted { $0.pid < $1.pid }
            DispatchQueue.main.async { [self] in
                guard found != running else { return }
                running = found
                NotificationCenter.default.post(name: .claudeSessionsChanged, object: nil)
            }
        }
    }

    private func read(_ file: URL) -> ClaudeSession? {
        guard let data = try? Data(contentsOf: file), let session = try? JSONDecoder().decode(ClaudeSession.self, from: data),
              kill(session.pid, 0) == 0 else { return nil }
        return session
    }
}
