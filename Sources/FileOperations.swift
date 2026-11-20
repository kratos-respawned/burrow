import AppKit

enum FileOperations {
    typealias Done = (Error?) -> Void

    static func transfer(_ urls: [URL], into folder: String, forceCopy: Bool, done: @escaping Done) {
        work.async {
            let error = firstError(urls) { url in
                let source = url.path
                guard (source as NSString).deletingLastPathComponent != folder || forceCopy else { return }
                let copies = forceCopy || !sameVolume(source, folder)
                let destination = copies ? freeName(for: url.lastPathComponent, in: folder) : folder + "/" + url.lastPathComponent
                if copies { try FileManager.default.copyItem(atPath: source, toPath: destination) }
                else { try FileManager.default.moveItem(atPath: source, toPath: destination) }
            }
            DispatchQueue.main.async { done(error) }
        }
    }

    static func duplicate(_ urls: [URL], done: @escaping Done) {
        work.async {
            let error = firstError(urls) { url in
                let folder = url.deletingLastPathComponent().path
                try FileManager.default.copyItem(atPath: url.path, toPath: freeName(for: url.lastPathComponent, in: folder))
            }
            DispatchQueue.main.async { done(error) }
        }
    }

    static func rename(_ item: FileItem, to name: String, done: @escaping Done) {
        work.async {
            let error = Result { try FileManager.default.moveItem(atPath: item.path, toPath: item.parentPath + "/" + name) }.failure
            DispatchQueue.main.async { done(error) }
        }
    }

    static func newFolder(in folder: String, done: @escaping (String?, Error?) -> Void) {
        work.async {
            let path = freeName(for: "untitled folder", in: folder)
            let error = Result { try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: false) }.failure
            DispatchQueue.main.async { done(error == nil ? path : nil, error) }
        }
    }

    static func trash(_ urls: [URL], done: @escaping Done) {
        NSWorkspace.shared.recycle(urls) { _, error in done(error) }
    }

    private static let work = DispatchQueue(label: "file-operations", qos: .userInitiated)

    private static func firstError(_ urls: [URL], _ body: (URL) throws -> Void) -> Error? {
        for url in urls {
            do { try body(url) } catch { return error }
        }
        return nil
    }

    private static func freeName(for name: String, in folder: String) -> String {
        let base = (name as NSString).deletingPathExtension, fileExtension = (name as NSString).pathExtension
        let suffix = fileExtension.isEmpty ? "" : "." + fileExtension
        var candidate = folder + "/" + name, attempt = 1
        while FileManager.default.fileExists(atPath: candidate) {
            candidate = folder + "/" + base + (attempt == 1 ? " copy" : " copy \(attempt)") + suffix
            attempt += 1
        }
        return candidate
    }

    private static func sameVolume(_ a: String, _ b: String) -> Bool {
        var first = stat(), second = stat()
        return lstat(a, &first) == 0 && stat(b, &second) == 0 && first.st_dev == second.st_dev
    }
}

private extension Result where Success == Void, Failure == Error {
    var failure: Error? { if case .failure(let error) = self { return error } else { return nil } }
}
