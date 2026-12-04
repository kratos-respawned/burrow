import CoreServices
import Foundation

extension Notification.Name {
    static let searchIndexChanged = Notification.Name("searchIndexChanged")
}

final class SearchIndex {
    static let shared = SearchIndex()
    static let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].path + "/Burrow/index"
    private(set) var progress: Int?

    func start() {
        queue.async { [self] in
            if let saved = IndexTable.load(from: Self.file), saved.rulesHash == rules.hash {
                table = saved
                watchChanges(since: saved.lastEventId)
            } else {
                watchChanges(since: FSEventStreamEventId(kFSEventStreamEventIdSinceNow))
                rebuild()
            }
        }
    }

    func search(_ text: String, within folder: String?, done: @escaping ([FileItem], Double) -> Void) {
        guard let query = SearchQuery(text) else { return done([], 0) }
        latestSearch.withLock { $0 += 1 }
        let request = latestSearch.withLock { $0 }
        queue.async { [self] in
            guard latestSearch.withLock({ $0 }) == request else { return }
            let started = DispatchTime.now().uptimeNanoseconds
            let items: [FileItem]
            if let folder, let table, let scope = indexedFolderId(folder, in: table) {
                items = rank(query, in: table, scope: scope)
            } else if let folder {
                items = rank(query, in: crawledTable(of: folder), scope: nil)
            } else if let table {
                items = rank(query, in: table, scope: nil)
            } else {
                items = []
            }
            let milliseconds = Double(DispatchTime.now().uptimeNanoseconds - started) / 1e6
            DispatchQueue.main.async { if self.latestSearch.withLock({ $0 }) == request { done(items, milliseconds) } }
        }
    }

    func forgetFolderSearch() {
        queue.async { [self] in crawledFolder = nil }
    }

    private let queue = DispatchQueue(label: "search-index", qos: .userInitiated)
    private let rules = SkipRules(Config.current)
    private let roots = Config.current.searchRoots.map(Config.expand)
    private let resultLimit = 300
    private let latestSearch = Locked(0)
    private var table: IndexTable?
    private var stream: FSEventStreamRef?
    private var isRebuilding = false
    private var changedWhileRebuilding = Set<String>()
    private var pendingSave: DispatchWorkItem?
    private var scopeCache: (table: ObjectIdentifier, path: String, id: UInt32?)?
    private var crawledFolder: (path: String, table: IndexTable)?

    private func rebuild() {
        guard !isRebuilding else { return }
        isRebuilding = true
        let startedAt = lastSeenEventId
        // Only the first index is rushed; later rebuilds stay on the efficiency cores so they never spin the fans.
        DispatchQueue.global(qos: table == nil ? .utility : .background).async { [self] in
            let columns = Crawler(rules: rules) { count in self.publish(progress: count) }.crawl(roots: roots)
            try? IndexTable.write(columns, lastEventId: startedAt, rulesHash: rules.hash, to: Self.file)
            let fresh = IndexTable.load(from: Self.file) ?? IndexTable(columns: columns, lastEventId: startedAt, rulesHash: rules.hash)
            queue.async { [self] in
                table = fresh
                isRebuilding = false
                let changed = changedWhileRebuilding
                changedWhileRebuilding = []
                if !changed.isEmpty { apply(changedFolders: changed, rescanSubfolders: []) }
                publish(progress: nil)
            }
        }
    }

    private func publish(progress count: Int?) {
        DispatchQueue.main.async {
            self.progress = count
            NotificationCenter.default.post(name: .searchIndexChanged, object: nil)
        }
    }
}

extension SearchIndex {
    private func indexedFolderId(_ folder: String, in table: IndexTable) -> UInt32? {
        guard !rules.skips(path: folder), roots.contains(where: { folder == $0 || folder.hasPrefix($0 + "/") }) else { return nil }
        if let cached = scopeCache, cached.table == ObjectIdentifier(table), cached.path == folder { return cached.id }
        let id = table.folderIds(for: [folder])[folder]
        scopeCache = (ObjectIdentifier(table), folder, id)
        return id
    }

    // Folders the index skips (node_modules, ~/Library, outside the roots) are crawled on demand, once per search session.
    private func crawledTable(of folder: String) -> IndexTable {
        if let crawled = crawledFolder, crawled.path == folder { return crawled.table }
        let columns = Crawler(rules: rules) { _ in }.crawl(roots: [folder])
        let crawled = IndexTable(columns: columns, lastEventId: 0, rulesHash: rules.hash)
        crawledFolder = (folder, crawled)
        return crawled
    }

    private func rank(_ query: SearchQuery, in table: IndexTable, scope: UInt32?) -> [FileItem] {
        table.bestMatches(for: query, within: scope).lazy
            .map(table.path(of:))
            .compactMap(FolderListing.item(atPath:))
            .prefix(resultLimit)
            .map { $0 }
    }
}

extension SearchIndex {
    private var lastSeenEventId: UInt64 {
        FSEventsGetCurrentEventId()
    }

    private func watchChanges(since eventId: FSEventStreamEventId) {
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, ids in
            let index = Unmanaged<SearchIndex>.fromOpaque(info!).takeUnretainedValue()
            let changed = (unsafeBitCast(paths, to: NSArray.self) as? [String]) ?? []
            index.received(changed, flags: Array(UnsafeBufferPointer(start: flags, count: count)),
                           lastId: count > 0 ? ids[count - 1] : 0)
        }
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer)
        guard let stream = FSEventStreamCreate(nil, callback, &context, roots as CFArray, eventId, 0.5, flags) else { return }
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
        self.stream = stream
    }

    private func received(_ paths: [String], flags: [FSEventStreamEventFlags], lastId: FSEventStreamEventId) {
        var folders = Set<String>(), subtrees = Set<String>()
        for (path, flag) in zip(paths, flags) {
            let folder = path.hasSuffix("/") && path.count > 1 ? String(path.dropLast()) : path
            guard !rules.skips(path: folder) else { continue }
            if flag & UInt32(kFSEventStreamEventFlagMustScanSubDirs) != 0 { subtrees.insert(folder) } else { folders.insert(folder) }
        }
        if subtrees.contains(where: roots.contains) { return rebuild() }
        guard !isRebuilding else { return changedWhileRebuilding.formUnion(folders.union(subtrees)) }
        table?.lastEventId = lastId
        guard !folders.isEmpty || !subtrees.isEmpty else { return }
        apply(changedFolders: folders.union(subtrees), rescanSubfolders: subtrees)
    }

    private func apply(changedFolders: Set<String>, rescanSubfolders: Set<String>) {
        guard let table else { return }
        let found = table.folderIds(for: changedFolders.union(changedFolders.flatMap(ancestors)))
        let targets = Set(changedFolders.compactMap { path in ([path] + ancestors(of: path)).first { found[$0] != nil } })
            .compactMap { path in found[path].map { (path: path, id: $0) } }
        let children = table.children(of: Set(targets.map(\.id)))
        // A full-depth rescan of a parent replaces its subfolders, so their old ids are dead by the time we reach them.
        for target in targets.sorted(by: { $0.path.count < $1.path.count }) where table.isAlive(target.id) {
            rescan(target.path, id: target.id, known: children[target.id] ?? [], fullDepth: rescanSubfolders.contains(target.path), in: table)
        }
        scheduleSave()
        publish(progress: nil)
    }

    private func ancestors(of path: String) -> [String] {
        var found: [String] = [], current = path
        while true {
            current = (current as NSString).deletingLastPathComponent
            guard current.count > 1, roots.contains(where: { current.hasPrefix($0) }) else { return found }
            found.append(current)
        }
    }

    private func rescan(_ path: String, id: UInt32, known: [UInt32], fullDepth: Bool, in table: IndexTable) {
        guard !table.flags(of: id).contains(.package) else { return }
        var existing = Dictionary(known.map { (table.name(of: $0), $0) }, uniquingKeysWith: { first, _ in first })
        for entry in FolderReader.entries(in: path) {
            if let previous = existing.removeValue(forKey: entry.name) {
                let wasFolder = table.flags(of: previous).contains(.folder)
                let unchanged = wasFolder == entry.isFolder && (wasFolder || table.modified(of: previous) == UInt32(clamping: Int(entry.modified)))
                if unchanged && !(fullDepth && wasFolder) { continue }
                table.remove(previous)
            }
            add(entry, at: path + "/" + entry.name, parent: id, in: table)
        }
        existing.values.forEach(table.remove)
    }

    private func add(_ entry: DiskEntry, at path: String, parent: UInt32, in table: IndexTable) {
        let isPackage = entry.isFolder && FolderListing.isPackageName(entry.name)
        let flags: IndexFlags = entry.isFolder ? (isPackage ? [.folder, .package] : .folder) : []
        let id = table.append(name: entry.name, parent: parent, flags: flags, modified: entry.modified)
        let folder = (path as NSString).deletingLastPathComponent
        guard entry.isFolder, !isPackage, !rules.skipsContents(ofFolderNamed: entry.name, at: path, parent: folder) else { return }
        for child in FolderReader.entries(in: path) { add(child, at: path + "/" + child.name, parent: id, in: table) }
    }

    // Later changes don't postpone a save, so steady churn still saves and the unsaved part stays small.
    private func scheduleSave() {
        guard pendingSave == nil else { return }
        let save = DispatchWorkItem { [self] in
            pendingSave = nil
            guard let current = table, current.unsavedChanges > 0 else { return }
            let columns = current.compacted()
            guard (try? IndexTable.write(columns, lastEventId: current.lastEventId, rulesHash: rules.hash, to: Self.file)) != nil,
                  let reloaded = IndexTable.load(from: Self.file) else { return }
            table = reloaded
        }
        pendingSave = save
        queue.asyncAfter(deadline: .now() + 30, execute: save)
    }
}

final class Locked<Value>: @unchecked Sendable {
    private var value: Value
    private let lock = NSLock()

    init(_ value: Value) { self.value = value }

    func withLock<T>(_ body: (inout Value) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(&value)
    }
}
