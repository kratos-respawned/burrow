import Foundation

final class FolderWatcher {
    private let source: DispatchSourceFileSystemObject?
    private var pendingChange: DispatchWorkItem?

    init(path: String, onChange: @escaping () -> Void) {
        let folder = open(path, O_EVTONLY | O_CLOEXEC)
        guard folder >= 0 else { source = nil; return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: folder, eventMask: [.write, .rename, .delete],
                                                               queue: .main)
        self.source = source
        source.setEventHandler { [weak self] in self?.debounce(onChange) }
        source.setCancelHandler { close(folder) }
        source.resume()
    }

    deinit {
        source?.cancel()
        pendingChange?.cancel()
    }

    private func debounce(_ onChange: @escaping () -> Void) {
        pendingChange?.cancel()
        let change = DispatchWorkItem(block: onChange)
        pendingChange = change
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: change)
    }
}
