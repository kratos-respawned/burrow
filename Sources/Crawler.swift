import Foundation

struct SkipRules {
    let folderNames: Set<String>
    let paths: [String]
    let home: String
    let skipsHiddenInHome: Bool

    init(_ config: Config) {
        folderNames = Set(config.skippedFolderNames)
        paths = config.skippedPaths.map(Config.expand)
        home = FileLook.home
        skipsHiddenInHome = config.skipHiddenFoldersInHome
    }

    var hash: UInt64 {
        let text = folderNames.sorted().joined(separator: ",") + "|" + paths.sorted().joined(separator: ",") + "|\(skipsHiddenInHome)"
        return text.utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
    }

    func skipsContents(ofFolderNamed name: String, at path: String, parent: String) -> Bool {
        folderNames.contains(name) || paths.contains(path) || (skipsHiddenInHome && parent == home && name.hasPrefix("."))
    }

    func skips(path: String) -> Bool {
        if paths.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) { return true }
        let parts = path.split(separator: "/")
        if parts.contains(where: { folderNames.contains(String($0)) }) { return true }
        guard skipsHiddenInHome, path.hasPrefix(home + "/.") else { return false }
        return true
    }
}

// Every core pulls folders from one shared stack, so a deep tree and a wide tree finish equally fast.
final class Crawler {
    private let rules: SkipRules
    private let progress: (Int) -> Void
    private let lock = NSCondition()
    private var pending: [(path: String, id: UInt32)] = []
    private var busyWorkers = 0
    private var columns = IndexColumns()
    private var lastReported = 0

    init(rules: SkipRules, progress: @escaping (Int) -> Void) {
        self.rules = rules
        self.progress = progress
    }

    func crawl(roots: [String]) -> IndexColumns {
        for root in roots where FileManager.default.fileExists(atPath: root) {
            columns.append(name: root, parent: IndexTable.noParent, flags: .folder, modified: 0)
            pending.append((root, UInt32(columns.count - 1)))
        }
        DispatchQueue.concurrentPerform(iterations: ProcessInfo.processInfo.activeProcessorCount) { _ in work() }
        return columns
    }

    private func work() {
        // Listing an iCloud placeholder folder blocks until it downloads; with this off it fails at once and is skipped.
        setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
        defer { setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD, IOPOL_MATERIALIZE_DATALESS_FILES_DEFAULT) }
        while let folder = nextFolder() {
            let entries = FolderReader.entries(in: folder.path)
            lock.lock()
            for entry in entries {
                let isPackage = entry.isFolder && FolderListing.isPackageName(entry.name)
                let flags: IndexFlags = entry.isFolder ? (isPackage ? [.folder, .package] : .folder) : []
                columns.append(name: entry.name, parent: folder.id, flags: flags, modified: entry.modified)
                let path = folder.path + "/" + entry.name
                if entry.isFolder && !isPackage && !rules.skipsContents(ofFolderNamed: entry.name, at: path, parent: folder.path) {
                    pending.append((path, UInt32(columns.count - 1)))
                }
            }
            busyWorkers -= 1
            if columns.count - lastReported > 20_000 { lastReported = columns.count; progress(columns.count) }
            lock.broadcast()
            lock.unlock()
        }
    }

    private func nextFolder() -> (path: String, id: UInt32)? {
        lock.lock()
        defer { lock.unlock() }
        while pending.isEmpty && busyWorkers > 0 { lock.wait() }
        guard let next = pending.popLast() else { return nil }
        busyWorkers += 1
        return next
    }
}
