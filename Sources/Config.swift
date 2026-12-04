import AppKit

struct Config: Codable {
    var terminal = "com.mitchellh.ghostty"
    var editor = "com.jetbrains.WebStorm"
    var font = "JetBrains Mono"
    var rowHeight = 24.0
    var foldersFirst = true
    var favorites = ["~", "~/Desktop", "~/Downloads", "~/Documents", "/Applications", "~/Desktop/work", "~/hehe"]
    var searchRoots = ["~", "/Applications"]
    var skippedFolderNames = ["node_modules", ".git", "build", "dist", ".next", ".nuxt", "out", "target", "DerivedData",
                              "Pods", ".gradle", "__pycache__", ".venv", "venv", ".turbo", ".cache", "coverage", ".build", ".hop-trash"]
    var skippedPaths = ["~/Library", "~/.Trash", "~/OrbStack"]
    var skipHiddenFoldersInHome = true

    static private(set) var current = load()
    static let file = FileLook.home + "/.config/burrow/config.json"

    static func expand(_ path: String) -> String { (path as NSString).expandingTildeInPath }

    static func reload() { current = load() }

    private static func load() -> Config {
        guard let data = FileManager.default.contents(atPath: file) else {
            writeDefaults()
            return Config()
        }
        return (try? JSONDecoder().decode(Config.self, from: data)) ?? Config()
    }

    static func isFavorite(_ path: String) -> Bool {
        current.favorites.contains { expand($0) == path }
    }

    static func setFavorite(_ path: String, _ isFavorite: Bool) {
        current.favorites.removeAll { expand($0) == path }
        if isFavorite { current.favorites.append(FileLook.shortPath(path)) }
        write(current)
        NotificationCenter.default.post(name: .favoritesChanged, object: nil)
    }

    private static func writeDefaults() {
        write(Config())
    }

    private static func write(_ config: Config) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(config) else { return }
        try? FileManager.default.createDirectory(atPath: (file as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: file, contents: data)
    }
}

extension Config {
    init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, into field: inout T) throws {
            field = try values.decodeIfPresent(T.self, forKey: key) ?? field
        }
        try read(.terminal, into: &terminal)
        try read(.editor, into: &editor)
        try read(.font, into: &font)
        try read(.rowHeight, into: &rowHeight)
        try read(.foldersFirst, into: &foldersFirst)
        try read(.favorites, into: &favorites)
        try read(.searchRoots, into: &searchRoots)
        try read(.skippedFolderNames, into: &skippedFolderNames)
        try read(.skippedPaths, into: &skippedPaths)
        try read(.skipHiddenFoldersInHome, into: &skipHiddenFoldersInHome)
    }
}

extension Notification.Name {
    static let favoritesChanged = Notification.Name("favoritesChanged")
}

extension NSColor {

    convenience init?(hex: String) {
        let digits = hex.hasPrefix("#") ? hex.dropFirst() : Substring(hex)
        guard digits.count == 6 || digits.count == 8, let value = UInt32(digits, radix: 16) else { return nil }
        let rgb = digits.count == 8 ? value >> 8 : value
        self.init(srgbRed: CGFloat(rgb >> 16 & 0xFF) / 255, green: CGFloat(rgb >> 8 & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255, alpha: digits.count == 8 ? CGFloat(value & 0xFF) / 255 : 1)
    }
}
