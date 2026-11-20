import Foundation

final class FolderLoader {
    private let queue = DispatchQueue(label: "folder-loader", qos: .userInitiated)
    private var latest = 0

    func load(_ folder: String, sort: FileSort, showHidden: Bool, done: @escaping ([FileItem]) -> Void) {
        latest += 1
        let request = latest
        queue.async { [weak self] in
            let items = FolderListing.items(in: folder).filter { showHidden || !$0.isHidden }
            let sorted = sort.sorted(items)
            DispatchQueue.main.async { if self?.latest == request { done(sorted) } }
        }
    }

    func sort(_ items: [FileItem], by sort: FileSort, done: @escaping ([FileItem]) -> Void) {
        latest += 1
        let request = latest
        queue.async { [weak self] in
            let sorted = sort.sorted(items)
            DispatchQueue.main.async { if self?.latest == request { done(sorted) } }
        }
    }
}

enum Preferences {
    static var showHidden: Bool {
        get { UserDefaults.standard.bool(forKey: "showHidden") }
        set { UserDefaults.standard.set(newValue, forKey: "showHidden") }
    }

    static var searchesThisFolder: Bool {
        get { !UserDefaults.standard.bool(forKey: "searchesEverywhere") }
        set { UserDefaults.standard.set(!newValue, forKey: "searchesEverywhere") }
    }

    static var showsPreview: Bool {
        get { UserDefaults.standard.bool(forKey: "showsPreview") }
        set { UserDefaults.standard.set(newValue, forKey: "showsPreview") }
    }

    static var layout: FileLayout {
        get { FileLayout(rawValue: UserDefaults.standard.integer(forKey: "layout")) ?? .list }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "layout") }
    }

    static var lastFolder: String {
        get { UserDefaults.standard.string(forKey: "lastFolder") ?? FileLook.home }
        set { UserDefaults.standard.set(newValue, forKey: "lastFolder") }
    }
}

extension Notification.Name {
    static let showHiddenChanged = Notification.Name("showHiddenChanged")
}
