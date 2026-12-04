import AppKit

extension Notification.Name {
    static let shelfChanged = Notification.Name("shelfChanged")
}

/// Hop owns the AirDrop shelf and saves its list; Burrow shows it as a folder and sends every change back to Hop as a hop:// link.
final class Shelf {
    static let shared = Shelf()
    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].path + "/Hop/Shelf"
    private(set) var files: [FileItem] = []

    func start() {
        guard folderWatch == nil else { return }
        try? FileManager.default.createDirectory(atPath: Self.folder, withIntermediateDirectories: true)
        read()
        let descriptor = open(Self.folder, O_EVTONLY | O_CLOEXEC)
        guard descriptor >= 0 else { return }
        // Hop saves by swapping in a new file, which shows up as a change to the folder.
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: queue)
        source.setEventHandler { [weak self] in self?.read() }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        folderWatch = source
    }

    func add(_ paths: [String]) { send(paths.map { URLQueryItem(name: "add", value: $0) }) }
    func remove(_ paths: [String]) { send(paths.map { URLQueryItem(name: "remove", value: $0) }) }
    func clear() { send([URLQueryItem(name: "do", value: "clear")]) }
    func airDrop() { send([URLQueryItem(name: "do", value: "airdrop")]) }
    func shareByLink() { NSWorkspace.shared.open(URL(string: "hop://share")!) }

    private let queue = DispatchQueue(label: "shelf", qos: .utility)
    private var folderWatch: DispatchSourceFileSystemObject?

    private func read() {
        queue.async { [self] in
            let list = (try? String(contentsOfFile: Self.folder + "/files", encoding: .utf8)) ?? ""
            let found = list.split(separator: "\n").compactMap { FolderListing.item(atPath: String($0)) }
            DispatchQueue.main.async { [self] in
                guard found != files else { return }
                files = found
                NotificationCenter.default.post(name: .shelfChanged, object: nil)
            }
        }
    }

    private func send(_ changes: [URLQueryItem]) {
        var link = URLComponents(string: "hop://shelf")!
        link.queryItems = changes
        guard let url = link.url else { return }
        let quietly = NSWorkspace.OpenConfiguration()
        quietly.activates = false
        NSWorkspace.shared.open(url, configuration: quietly)
    }
}
