import CoreServices
import Foundation

extension Notification.Name {
    static let searchIndexChanged = Notification.Name("searchIndexChanged")
}

final class SearchIndex {
    static let shared = SearchIndex()
    private(set) var progress: Int?

    func start() {
        queue.async { [self] in
            if let saved = IndexTable.load(from: file), saved.rulesHash == rules.hash {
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
        queue.async { [self] in
            guard crawledFolder != nil else { return }
            crawledFolder = nil
            // Return the crawl's freed pages now rather than whenever the system feels memory pressure.
            malloc_zone_pressure_relief(nil, 0)
        }
    }

    private let queue = DispatchQueue(label: "search-index", qos: .userInitiated)
    private let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].path + "/Burrow/index"
    private let rules = SkipRules(Config.current)
    private let roots = Config.current.searchRoots.map(Config.expand)
    private let resultLimit = 300
    private let candidatesPerSlice = 400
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
            try? IndexTable.write(columns, lastEventId: startedAt, rulesHash: rules.hash, to: file)
            let fresh = IndexTable.load(from: file) ?? IndexTable(columns: columns, lastEventId: startedAt, rulesHash: rules.hash)
            queue.async { [self] in
                table = fresh
                isRebuilding = false
                let changed = changedWhileRebuilding
                changedWhileRebuilding = []
                if !changed.isEmpty { apply(changedFolders: changed, rescanSubfolders: []) }
                publish(progress: nil)
                malloc_zone_pressure_relief(nil, 0)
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
    private struct Candidate {
        let id: UInt32
        var score: Int32
    }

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
        let candidates = table.withViews { views in
            views.flatMap { view in topMatches(query, in: view, table: table, scope: scope) }
        }
        let now = UInt32(Date().timeIntervalSince1970)
        let ranked = candidates
            .map { Candidate(id: $0.id, score: $0.score + recencyBonus(table.modified(of: $0.id), now: now) - Int32(table.depth(of: $0.id) * 4)) }
            .sorted { $0.score > $1.score }
        return ranked.lazy.map { table.path(of: $0.id) }
            .compactMap(FolderListing.item(atPath:))
            .prefix(resultLimit)
            .map { $0 }
    }

    private func topMatches(_ query: SearchQuery, in view: ColumnView, table: IndexTable, scope: UInt32?) -> [Candidate] {
        guard view.count > 0 else { return [] }
        let slices = ProcessInfo.processInfo.activeProcessorCount * 4
        let sliceSize = (view.count + slices - 1) / slices
        let found = Locked([Candidate]())
        query.name.withUnsafeBufferPointer { name in
            DispatchQueue.concurrentPerform(iterations: slices) { slice in
                let start = slice * sliceSize, end = min(start + sliceSize, view.count)
                guard start < end else { return }
                var best: [Candidate] = []
                var worst = Int32.min
                for local in start..<end {
                    guard view.parents[local] != IndexTable.noParent, let score = NameMatch.score(name, view.name(local)) else { continue }
                    guard best.count < candidatesPerSlice || score > worst else { continue }
                    let id = UInt32(view.firstId + local)
                    guard table.isAlive(id), passes(query, scope: scope, id: id, table: table) else { continue }
                    if best.count < candidatesPerSlice {
                        best.append(Candidate(id: id, score: score))
                    } else if let weakest = best.indices.min(by: { best[$0].score < best[$1].score }) {
                        best[weakest] = Candidate(id: id, score: score)
                    }
                    if best.count == candidatesPerSlice { worst = best.lazy.map(\.score).min() ?? .min }
                }
                found.withLock { $0.append(contentsOf: best) }
            }
        }
        return found.withLock { $0 }
    }

    private func passes(_ query: SearchQuery, scope: UInt32?, id: UInt32, table: IndexTable) -> Bool {
        guard scope != nil || !query.folders.isEmpty else { return true }
        var unmatched = query.folders, insideScope = scope == nil
        var current = table.parent(of: id)
        while current != IndexTable.noParent {
            if current == scope { insideScope = true }
            if !unmatched.isEmpty {
                let name = Array(table.name(of: current).utf8)
                unmatched.removeAll { term in name.withUnsafeBufferPointer { NameMatch.contains(term, $0) } }
            }
            current = table.parent(of: current)
        }
        return insideScope && unmatched.isEmpty
    }

    private func recencyBonus(_ modified: UInt32, now: UInt32) -> Int32 {
        let age = now > modified ? now - modified : 0
        if age < 86_400 { return 60 }
        if age < 7 * 86_400 { return 40 }
        if age < 30 * 86_400 { return 20 }
        return 0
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
        var remaining = changedFolders
        while !remaining.isEmpty {
            let found = table.folderIds(for: remaining)
            let children = table.children(of: Set(found.values))
            for (path, id) in found.sorted(by: { $0.key.count < $1.key.count }) {
                rescan(path, id: id, known: children[id] ?? [], fullDepth: rescanSubfolders.contains(path), in: table)
            }
            let missing = remaining.subtracting(found.keys)
            remaining = Set(missing.map { ($0 as NSString).deletingLastPathComponent }
                .filter { parent in parent.count > 1 && !found.keys.contains(parent) && roots.contains { parent.hasPrefix($0) } })
        }
        scheduleSave()
        publish(progress: nil)
    }

    private func rescan(_ path: String, id: UInt32, known: [UInt32], fullDepth: Bool, in table: IndexTable) {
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

    private func scheduleSave() {
        pendingSave?.cancel()
        let save = DispatchWorkItem { [self] in
            guard let current = table, current.unsavedChanges > 0 else { return }
            let columns = current.compacted()
            guard (try? IndexTable.write(columns, lastEventId: current.lastEventId, rulesHash: rules.hash, to: file)) != nil,
                  let reloaded = IndexTable.load(from: file) else { return }
            table = reloaded
        }
        pendingSave = save
        queue.asyncAfter(deadline: .now() + 20, execute: save)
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
