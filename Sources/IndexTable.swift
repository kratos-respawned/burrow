import Foundation

struct IndexFlags: OptionSet {
    let rawValue: UInt8
    static let folder = IndexFlags(rawValue: 1)
    static let package = IndexFlags(rawValue: 2)
}

struct IndexColumns {
    var parents: [UInt32] = []
    var nameEnds: [UInt32] = []
    var flags: [UInt8] = []
    var modified: [UInt32] = []
    var names: [UInt8] = []

    var count: Int { parents.count }

    mutating func append(name: String, parent: UInt32, flags entryFlags: IndexFlags, modified seconds: Double) {
        names.append(contentsOf: name.utf8)
        nameEnds.append(UInt32(names.count))
        parents.append(parent)
        flags.append(entryFlags.rawValue)
        modified.append(UInt32(clamping: Int(seconds)))
    }
}

struct ColumnView {
    let firstId: Int
    let parents: UnsafeBufferPointer<UInt32>
    let nameEnds: UnsafeBufferPointer<UInt32>
    let flags: UnsafeBufferPointer<UInt8>
    let modified: UnsafeBufferPointer<UInt32>
    let names: UnsafeBufferPointer<UInt8>

    var count: Int { parents.count }

    @inline(__always)
    func name(_ local: Int) -> UnsafeBufferPointer<UInt8> {
        let start = local == 0 ? 0 : Int(nameEnds[local - 1])
        return UnsafeBufferPointer(rebasing: names[start..<Int(nameEnds[local])])
    }
}

// The saved part is memory-mapped, so its pages stay clean and leave the app's memory footprint;
// only changes since the last save live in Swift arrays.
final class IndexTable {
    static let noParent = UInt32.max
    var lastEventId: UInt64
    let rulesHash: UInt64
    private(set) var removed = Set<UInt32>()
    private var added = IndexColumns()
    private let saved: ColumnView
    private let mapping: (pointer: UnsafeMutableRawPointer, length: Int)?

    var count: Int { saved.count + added.count }
    var unsavedChanges: Int { added.count + removed.count }

    init(columns: IndexColumns, lastEventId: UInt64, rulesHash: UInt64) {
        self.lastEventId = lastEventId
        self.rulesHash = rulesHash
        added = columns
        mapping = nil
        saved = IndexTable.emptyView
    }

    deinit {
        if let mapping { munmap(mapping.pointer, mapping.length) }
    }

    func withViews<T>(_ body: ([ColumnView]) -> T) -> T {
        added.parents.withUnsafeBufferPointer { parents in
            added.nameEnds.withUnsafeBufferPointer { nameEnds in
                added.flags.withUnsafeBufferPointer { flags in
                    added.modified.withUnsafeBufferPointer { modified in
                        added.names.withUnsafeBufferPointer { names in
                            body([saved, ColumnView(firstId: saved.count, parents: parents, nameEnds: nameEnds,
                                                    flags: flags, modified: modified, names: names)])
                        }
                    }
                }
            }
        }
    }

    func parent(of id: UInt32) -> UInt32 {
        let index = Int(id)
        return index < saved.count ? saved.parents[index] : added.parents[index - saved.count]
    }

    func flags(of id: UInt32) -> IndexFlags {
        let index = Int(id)
        return IndexFlags(rawValue: index < saved.count ? saved.flags[index] : added.flags[index - saved.count])
    }

    func modified(of id: UInt32) -> UInt32 {
        let index = Int(id)
        return index < saved.count ? saved.modified[index] : added.modified[index - saved.count]
    }

    func name(of id: UInt32) -> String {
        let index = Int(id)
        if index < saved.count { return String(decoding: saved.name(index), as: UTF8.self) }
        let local = index - saved.count
        let start = local == 0 ? 0 : Int(added.nameEnds[local - 1])
        return String(decoding: added.names[start..<Int(added.nameEnds[local])], as: UTF8.self)
    }

    func path(of id: UInt32) -> String {
        var parts: [String] = []
        var current = id
        while current != Self.noParent {
            parts.append(name(of: current))
            current = parent(of: current)
        }
        return parts.reversed().joined(separator: "/")
    }

    func isAlive(_ id: UInt32) -> Bool {
        guard !removed.isEmpty else { return true }
        var current = id
        while current != Self.noParent {
            if removed.contains(current) { return false }
            current = parent(of: current)
        }
        return true
    }

    func depth(of id: UInt32) -> Int {
        var depth = 0, current = parent(of: id)
        while current != Self.noParent { depth += 1; current = parent(of: current) }
        return depth
    }

    func append(name: String, parent: UInt32, flags: IndexFlags, modified: Double) -> UInt32 {
        added.append(name: name, parent: parent, flags: flags, modified: modified)
        return UInt32(count - 1)
    }

    func remove(_ id: UInt32) {
        removed.insert(id)
    }

    func folderIds(for paths: Set<String>) -> [String: UInt32] {
        let lastNames = Set(paths.map { ($0 as NSString).lastPathComponent })
        var found: [String: UInt32] = [:]
        withViews { views in
            for view in views {
                for local in 0..<view.count {
                    let isRoot = view.parents[local] == Self.noParent
                    guard isRoot || IndexFlags(rawValue: view.flags[local]).contains(.folder) else { continue }
                    let id = UInt32(view.firstId + local)
                    guard !removed.contains(id), isRoot || lastNames.contains(String(decoding: view.name(local), as: UTF8.self))
                    else { continue }
                    let fullPath = path(of: id)
                    if paths.contains(fullPath) { found[fullPath] = id }
                }
            }
        }
        return found
    }

    func children(of folders: Set<UInt32>) -> [UInt32: [UInt32]] {
        var result: [UInt32: [UInt32]] = [:]
        withViews { views in
            for view in views {
                for local in 0..<view.count where folders.contains(view.parents[local]) {
                    let id = UInt32(view.firstId + local)
                    if !removed.contains(id) { result[view.parents[local], default: []].append(id) }
                }
            }
        }
        return result
    }

    func compacted() -> IndexColumns {
        var columns = IndexColumns()
        var newIds = [UInt32](repeating: Self.noParent, count: count)
        withViews { views in
            for view in views {
                for local in 0..<view.count {
                    let id = view.firstId + local, parent = view.parents[local]
                    let parentAlive = parent == Self.noParent || newIds[Int(parent)] != Self.noParent
                    guard parentAlive, !removed.contains(UInt32(id)) else { continue }
                    newIds[id] = UInt32(columns.count)
                    columns.names.append(contentsOf: view.name(local))
                    columns.nameEnds.append(UInt32(columns.names.count))
                    columns.parents.append(parent == Self.noParent ? parent : newIds[Int(parent)])
                    columns.flags.append(view.flags[local])
                    columns.modified.append(view.modified[local])
                }
            }
        }
        return columns
    }

    private static let emptyView = ColumnView(firstId: 0, parents: .init(start: nil, count: 0), nameEnds: .init(start: nil, count: 0),
                                              flags: .init(start: nil, count: 0), modified: .init(start: nil, count: 0),
                                              names: .init(start: nil, count: 0))

    private init(mapping: (pointer: UnsafeMutableRawPointer, length: Int), view: ColumnView, header: Header) {
        self.mapping = mapping
        saved = view
        lastEventId = header.lastEventId
        rulesHash = header.rulesHash
    }
}

extension IndexTable {
    private struct Header {
        static let magic: UInt32 = 0x4255_5257
        static let version: UInt32 = 1
        static let size = 64
        var count: UInt64
        var namesLength: UInt64
        var lastEventId: UInt64
        var rulesHash: UInt64
    }

    static func write(_ columns: IndexColumns, lastEventId: UInt64, rulesHash: UInt64, to file: String) throws {
        var data = Data(capacity: Header.size + columns.count * 13 + columns.names.count + 64)
        func append<T>(_ value: T) { withUnsafeBytes(of: value) { data.append(contentsOf: $0) } }
        func pad() { while data.count % 8 != 0 { data.append(0) } }
        append(Header.magic)
        append(Header.version)
        append(UInt64(columns.count))
        append(UInt64(columns.names.count))
        append(lastEventId)
        append(rulesHash)
        while data.count < Header.size { data.append(0) }
        columns.parents.withUnsafeBytes { data.append(contentsOf: $0) }; pad()
        columns.nameEnds.withUnsafeBytes { data.append(contentsOf: $0) }; pad()
        columns.modified.withUnsafeBytes { data.append(contentsOf: $0) }; pad()
        data.append(contentsOf: columns.flags); pad()
        data.append(contentsOf: columns.names)
        try FileManager.default.createDirectory(atPath: (file as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try data.write(to: URL(fileURLWithPath: file), options: .atomic)
    }

    static func load(from file: String) -> IndexTable? {
        let descriptor = open(file, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_size >= Header.size,
              let pointer = mmap(nil, Int(info.st_size), PROT_READ, MAP_PRIVATE, descriptor, 0), pointer != MAP_FAILED
        else { return nil }
        let length = Int(info.st_size)
        let raw = UnsafeRawPointer(pointer)
        guard raw.load(as: UInt32.self) == Header.magic, raw.load(fromByteOffset: 4, as: UInt32.self) == Header.version else {
            munmap(pointer, length)
            return nil
        }
        let header = Header(count: raw.load(fromByteOffset: 8, as: UInt64.self), namesLength: raw.load(fromByteOffset: 16, as: UInt64.self),
                            lastEventId: raw.load(fromByteOffset: 24, as: UInt64.self), rulesHash: raw.load(fromByteOffset: 32, as: UInt64.self))
        let count = Int(header.count)
        var offset = Header.size
        func section<T>(_ type: T.Type, _ items: Int) -> UnsafeBufferPointer<T> {
            let buffer = UnsafeBufferPointer(start: (raw + offset).assumingMemoryBound(to: T.self), count: items)
            offset += items * MemoryLayout<T>.stride
            offset = (offset + 7) & ~7
            return buffer
        }
        let expected = Header.size + 3 * ((count * 4 + 7) & ~7) + ((count + 7) & ~7) + Int(header.namesLength)
        guard expected <= length else { munmap(pointer, length); return nil }
        let parents = section(UInt32.self, count), nameEnds = section(UInt32.self, count)
        let modified = section(UInt32.self, count), flags = section(UInt8.self, count)
        let names = section(UInt8.self, Int(header.namesLength))
        let view = ColumnView(firstId: 0, parents: parents, nameEnds: nameEnds, flags: flags, modified: modified, names: names)
        return IndexTable(mapping: (pointer, length), view: view, header: header)
    }
}
