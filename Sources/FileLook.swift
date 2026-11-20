import AppKit
import QuickLookThumbnailing
import UniformTypeIdentifiers

enum FileLook {
    static func kind(of item: FileItem) -> String {
        if item.isFolder { return "Folder" }
        let key = item.fileExtension
        lock.lock()
        defer { lock.unlock() }
        if let known = kinds[key] { return known }
        let kind = UTType(filenameExtension: key)?.localizedDescription ?? (key.isEmpty ? "Document" : key.uppercased() + " File")
        kinds[key] = kind
        return kind
    }

    static func size(of item: FileItem) -> String {
        item.isFolder ? "--" : ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file)
    }

    static func date(_ seconds: Double) -> String {
        dateFormatter.string(from: Date(timeIntervalSince1970: seconds))
    }

    static func shortPath(_ path: String) -> String {
        path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }

    static let home = NSHomeDirectory()

    static func isCode(_ item: FileItem) -> Bool {
        codeExtensions.contains(item.fileExtension) || codeExtensions.contains(item.name.lowercased()) || item.name.hasPrefix(".env")
    }

    static let codeExtensions: Set<String> = ["ts", "tsx", "js", "jsx", "mjs", "cjs", "json", "md", "yml", "yaml", "toml",
                                              "swift", "kt", "kts", "java", "go", "rs", "py", "rb", "sh", "zsh", "sql",
                                              "css", "scss", "html", "xml", "gradle", "properties", "env", "lock", "txt",
                                              "log", "gitignore", "dockerfile", "makefile", "prisma", "graphql", "c", "h",
                                              "m", "cpp", "zig", "vue", "svelte", "plist"]

    private static let lock = NSLock()
    private static var kinds: [String: String] = [:]
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()
}

final class Icons {
    static let shared = Icons()

    func icon(for item: FileItem, size: CGFloat = 18, ready: @escaping (NSImage) -> Void) -> NSImage {
        let key = "\(Int(size))|" + cacheKey(for: item) as NSString
        if let cached = cache.object(forKey: key) { return cached }
        loader.async { [cache] in
            let icon = Icons.rendered(Icons.systemIcon(for: item), size: size)
            cache.setObject(icon, forKey: key)
            DispatchQueue.main.async { ready(icon) }
        }
        return placeholder(folder: item.isFolder, size: size)
    }

    // Quick Look renders in its own process with the extensions Finder uses, so the app never decodes the files itself.
    func thumbnail(for item: FileItem, size: CGFloat, ready: @escaping (NSImage) -> Void) -> QLThumbnailGenerator.Request? {
        guard !item.isFolder, !FileLook.isCode(item) else { return nil }
        let key = "\(Int(size))|\(item.modified)|" + item.path as NSString
        if let cached = thumbnails.object(forKey: key) {
            ready(cached)
            return nil
        }
        let request = QLThumbnailGenerator.Request(fileAt: item.url, size: CGSize(width: size, height: size),
                                                   scale: NSScreen.main?.backingScaleFactor ?? 2, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [thumbnails] thumbnail, _ in
            guard let image = thumbnail?.nsImage else { return }
            thumbnails.setObject(image, forKey: key)
            DispatchQueue.main.async { ready(image) }
        }
        return request
    }

    static func folderSymbol(pointSize: CGFloat) -> NSImage {
        NSImage(systemSymbolName: "folder.fill", accessibilityDescription: "Folder")!.withSymbolConfiguration(.init(pointSize: pointSize, weight: .regular))!
    }

    private let cache = NSCache<NSString, NSImage>()
    private let thumbnails: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 400
        return cache
    }()
    private let loader = DispatchQueue(label: "icons", qos: .userInitiated)
    private var placeholders: [String: NSImage] = [:]

    private func placeholder(folder: Bool, size: CGFloat) -> NSImage {
        let key = "\(folder)|\(size)"
        if let made = placeholders[key] { return made }
        let made = Icons.rendered(NSWorkspace.shared.icon(for: folder ? .folder : .data), size: size)
        placeholders[key] = made
        return made
    }

    private func cacheKey(for item: FileItem) -> String {
        if item.isPackage || item.isFolder && Icons.specialFolders.contains(item.path) { return item.path }
        return item.isFolder ? "/folder" : "." + item.fileExtension
    }

    private static func systemIcon(for item: FileItem) -> NSImage {
        if item.isPackage || item.isFolder { return NSWorkspace.shared.icon(forFile: item.path) }
        return NSWorkspace.shared.icon(for: UTType(filenameExtension: item.fileExtension) ?? .data)
    }

    private static let specialFolders: Set<String> = Set(
        ["", "/Desktop", "/Documents", "/Downloads", "/Applications", "/Library", "/Movies", "/Music", "/Pictures", "/Public"]
            .map { FileLook.home + $0 } + ["/Applications", "/System", "/Library", "/Users"])

    // System icons carry 1024 px renditions that AppKit rasterizes per view; one small bitmap keeps memory flat.
    private static func rendered(_ icon: NSImage, size: CGFloat) -> NSImage {
        let pixels = Int(size * 2)
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                            bytesPerRow: 0, bitsPerPixel: 0) else { return icon }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        icon.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        let small = NSImage(size: NSSize(width: size, height: size))
        small.addRepresentation(bitmap)
        return small
    }
}
