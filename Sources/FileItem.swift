import AppKit

struct FileItem: Equatable {
    let path: String
    let name: String
    let isFolder: Bool
    let isPackage: Bool
    let isHidden: Bool
    let size: Int64
    let modified: Double

    var url: URL { URL(fileURLWithPath: path, isDirectory: isFolder) }
    var fileExtension: String { (name as NSString).pathExtension.lowercased() }
    var parentPath: String { (path as NSString).deletingLastPathComponent }
    var isPlainFolder: Bool { isFolder && !isPackage }
}

enum FolderListing {
    static func items(in folder: String) -> [FileItem] {
        FolderReader.entries(in: folder).map { item(for: $0, in: folder) }
    }

    static func item(atPath path: String) -> FileItem? {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        let name = (path as NSString).lastPathComponent
        let isDirectory = info.st_mode & S_IFMT == S_IFDIR
        let isPackage = isDirectory && looksLikePackage(path, name: name)
        return FileItem(path: path, name: name, isFolder: isDirectory && !isPackage, isPackage: isPackage,
                        isHidden: name.hasPrefix("."), size: Int64(info.st_size),
                        modified: Double(info.st_mtimespec.tv_sec))
    }

    private static func item(for entry: DiskEntry, in folder: String) -> FileItem {
        let path = folder == "/" ? "/" + entry.name : folder + "/" + entry.name
        let isDirectory = entry.isFolder || (entry.isSymlink && pointsToFolder(path))
        let isPackage = entry.isFolder && looksLikePackage(path, name: entry.name)
        return FileItem(path: path, name: entry.name, isFolder: isDirectory && !isPackage, isPackage: isPackage,
                        isHidden: entry.isHidden, size: entry.isFolder ? 0 : entry.size, modified: entry.modified)
    }

    private static let knownPackages: Set<String> = ["app", "bundle", "framework", "xcodeproj", "xcworkspace",
                                                     "playground", "photoslibrary", "rtfd", "pages", "numbers", "key"]

    static func isPackageName(_ name: String) -> Bool {
        knownPackages.contains((name as NSString).pathExtension.lowercased())
    }

    private static func looksLikePackage(_ path: String, name: String) -> Bool {
        guard !(name as NSString).pathExtension.isEmpty else { return false }
        return isPackageName(name) || NSWorkspace.shared.isFilePackage(atPath: path)
    }

    private static func pointsToFolder(_ path: String) -> Bool {
        var info = stat()
        return stat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
    }
}

struct FileSort: Equatable {
    enum Key: String { case name, modified, size, kind, folder }

    var key: Key = .name
    var ascending = true
    var foldersFirst = true

    func sorted(_ items: [FileItem]) -> [FileItem] {
        items.sorted { a, b in
            if foldersFirst && a.isFolder != b.isFolder { return a.isFolder }
            let order = compare(a, b)
            if order == .orderedSame { return a.name.localizedStandardCompare(b.name) == .orderedAscending }
            return ascending ? order == .orderedAscending : order == .orderedDescending
        }
    }

    private func compare(_ a: FileItem, _ b: FileItem) -> ComparisonResult {
        switch key {
        case .name: return a.name.localizedStandardCompare(b.name)
        case .modified: return a.modified == b.modified ? .orderedSame : a.modified < b.modified ? .orderedAscending : .orderedDescending
        case .size: return a.size == b.size ? .orderedSame : a.size < b.size ? .orderedAscending : .orderedDescending
        case .kind: return FileLook.kind(of: a).localizedStandardCompare(FileLook.kind(of: b))
        case .folder: return a.parentPath.localizedStandardCompare(b.parentPath)
        }
    }
}
