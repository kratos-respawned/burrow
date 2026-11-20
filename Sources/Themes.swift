import AppKit

extension Notification.Name {
    static let themeChanged = Notification.Name("themeChanged")
}

struct ThemeFile: Codable, Equatable {
    struct Palette: Codable, Equatable {
        var background, surface, sidebar, border, outline, text, muted, hover, accent: String
        var focus: String?
        var shadow: String?
    }

    struct Wallpaper: Codable, Equatable {
        var image: String
        var opacity: Double?
        /// fill, fit, left or right.
        var place: String?
    }

    struct Critter: Codable, Equatable {
        /// A built-in pixel scene ("cats"), used when there is no image.
        var sprite: String?
        var image: String?
        var height: Double?
        /// bottom-right or bottom-left.
        var corner: String?
    }

    var name: String
    var author: String?
    var light: Palette
    var dark: Palette
    /// A font family, or "System" / "System Mono".
    var font: String?
    var radius: Double?
    var wallpaper: Wallpaper?
    var critter: Critter?
    var folder: URL?

    private enum CodingKeys: String, CodingKey { case name, author, light, dark, font, radius, wallpaper, critter }

    var imageNames: [String] { [wallpaper?.image, critter?.image].compactMap { $0 } }

    func imageURL(_ name: String) -> URL? { folder?.appending(path: name) }

    func checked() throws -> ThemeFile {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { throw ThemeError("A theme needs a name") }
        for palette in [light, dark] {
            let colors = [palette.background, palette.surface, palette.sidebar, palette.border, palette.outline, palette.text,
                          palette.muted, palette.hover, palette.accent] + [palette.focus, palette.shadow].compactMap { $0 }
            for hex in colors where NSColor(hex: hex) == nil { throw ThemeError("\(hex) is not a color, use #RRGGBB or #RRGGBBAA") }
        }
        if let radius, !(0...16).contains(radius) { throw ThemeError("radius is 0 to 16") }
        if let place = wallpaper?.place, !["fill", "fit", "left", "right"].contains(place) { throw ThemeError("wallpaper.place is fill, fit, left or right") }
        if let sprite = critter?.sprite, sprite != "cats" { throw ThemeError("critter.sprite can only be cats") }
        if let corner = critter?.corner, !["bottom-right", "bottom-left"].contains(corner) { throw ThemeError("critter.corner is bottom-right or bottom-left") }
        // Image names stay plain file names, so an installed theme can never read or write outside its own folder.
        for name in imageNames where name.contains("/") || name.hasPrefix(".") || name.isEmpty { throw ThemeError("\(name) must be a plain file name") }
        return self
    }
}

struct ThemeColors {
    let background, surface, sidebar, border, rowLine, outline, focus, shadow, text, muted, hover, accent, onAccent: NSColor

    init(_ palette: ThemeFile.Palette) {
        func color(_ hex: String) -> NSColor { NSColor(hex: hex) ?? .magenta }
        background = color(palette.background)
        surface = color(palette.surface)
        sidebar = color(palette.sidebar)
        border = color(palette.border)
        rowLine = border.blended(withFraction: 0.5, of: background) ?? border
        outline = color(palette.outline)
        focus = palette.focus.map(color) ?? outline
        shadow = palette.shadow.map(color) ?? outline
        text = color(palette.text)
        muted = color(palette.muted)
        hover = color(palette.hover)
        accent = color(palette.accent)
        let light = color("#FFFBEB"), dark = color("#14110F")
        // Cream stays wherever it already reads (3:1, WCAG for bold UI text), so only washed-out accents switch to dark.
        onAccent = accent.contrast(with: light) >= 3 ? light : dark
    }
}

private extension NSColor {
    func contrast(with other: NSColor) -> CGFloat {
        let (a, b) = (luminance, other.luminance)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    var luminance: CGFloat {
        let rgb = usingColorSpace(.sRGB) ?? self
        func linear(_ value: CGFloat) -> CGFloat { value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent) + 0.0722 * linear(rgb.blueComponent)
    }
}

struct ThemeError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

enum Themes {
    static let folder = URL(fileURLWithPath: FileLook.home + "/.config/burrow/themes")
    private(set) static var current = named(UserDefaults.standard.string(forKey: "theme") ?? "") ?? builtIn[0]
    private(set) static var lightColors = ThemeColors(current.light)
    private(set) static var darkColors = ThemeColors(current.dark)

    static var installed: [ThemeFile] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap { themeFolder in
            guard var theme = (try? Data(contentsOf: themeFolder.appending(path: "theme.json"))).flatMap(decode) else { return nil }
            theme.folder = themeFolder
            return theme
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static var all: [ThemeFile] { builtIn + installed.filter { !isBuiltIn($0.name) } }

    static func named(_ name: String) -> ThemeFile? {
        all.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    static func isBuiltIn(_ name: String) -> Bool {
        builtIn.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    static func use(_ theme: ThemeFile) {
        let oldFamily = Theme.mono(12).familyName ?? ""
        current = theme
        lightColors = ThemeColors(theme.light)
        darkColors = ThemeColors(theme.dark)
        UserDefaults.standard.set(theme.name, forKey: "theme")
        NotificationCenter.default.post(name: .themeChanged, object: nil)
        for window in NSApp.windows { window.contentView?.superview.map { redraw($0, fontFamily: oldFamily) } }
    }

    static func install(from link: URL) async throws -> ThemeFile {
        guard link.scheme == "https" else { throw ThemeError("Theme links must be https") }
        let data = try await download(link, limit: 64 * 1024)
        guard var theme = decode(data) else { throw ThemeError("That link is not a Burrow theme.json") }
        guard !isBuiltIn(theme.name) else { throw ThemeError("\(theme.name) is a built-in theme, pick another name") }
        var images: [String: Data] = [:]
        for name in theme.imageNames {
            let image = try await download(link.deletingLastPathComponent().appending(path: name), limit: 12 * 1024 * 1024)
            guard NSImage(data: image) != nil else { throw ThemeError("\(name) is not an image") }
            images[name] = image
        }
        theme.folder = try save(theme, images: images)
        return theme
    }

    static let personalName = "Mine"

    /// Changes go into a copy named "Mine", so built-in and installed themes stay intact.
    static func customize(_ change: (inout ThemeFile) throws -> [String: Data]) throws {
        var theme = current
        let target = folder(named: personalName)
        var images: [String: Data] = [:]
        if theme.folder?.standardizedFileURL != target.standardizedFileURL {
            for name in theme.imageNames { images[name] = theme.imageURL(name).flatMap { try? Data(contentsOf: $0) } }
        }
        theme.name = personalName
        theme.author = nil
        images.merge(try change(&theme)) { $1 }
        theme.folder = try save(theme, images: images)
        use(theme)
    }

    static func personalize(wallpaper: URL? = nil, critter: URL? = nil) throws {
        try customize { theme in
            var images: [String: Data] = [:]
            if let wallpaper {
                guard let size = NSImage(contentsOf: wallpaper)?.size, size.width > 0 else { throw ThemeError("That file is not an image") }
                let isPortrait = size.height > size.width
                let name = "wallpaper." + wallpaper.pathExtension.lowercased()
                images[name] = try Data(contentsOf: wallpaper)
                theme.wallpaper = .init(image: name, opacity: isPortrait ? 0.35 : 0.18, place: isPortrait ? "right" : "fill")
            }
            if let critter {
                guard NSImage(contentsOf: critter) != nil else { throw ThemeError("That file is not an image") }
                let name = "critter." + critter.pathExtension.lowercased()
                images[name] = try Data(contentsOf: critter)
                theme.critter = .init(image: name, height: 72, corner: theme.critter?.corner)
            }
            return images
        }
    }

    static func removeArt(wallpaper: Bool) throws {
        try customize { theme in
            if wallpaper { theme.wallpaper = nil } else { theme.critter = nil }
            return [:]
        }
    }

    /// Picks up hand edits to the theme file in use, for example after "Edit Colors…".
    static func reloadCurrent() {
        guard let file = current.folder?.appending(path: "theme.json"), var theme = (try? Data(contentsOf: file)).flatMap(decode) else { return }
        theme.folder = current.folder
        if theme != current { use(theme) }
    }

    static func remove(_ theme: ThemeFile) throws {
        guard let themeFolder = theme.folder, !isBuiltIn(theme.name) else { throw ThemeError("Built-in themes stay") }
        try FileManager.default.removeItem(at: themeFolder)
        if current.name == theme.name { use(builtIn[0]) }
    }

    private static func redraw(_ view: NSView, fontFamily: String) {
        if let field = view as? NSTextField, let font = field.font, font.familyName == fontFamily {
            let isBold = NSFontManager.shared.traits(of: font).contains(.boldFontMask)
            let changed = Theme.mono(font.pointSize, isBold ? .bold : .regular)
            let text = NSMutableAttributedString(attributedString: field.attributedStringValue)
            text.addAttribute(.font, value: changed, range: NSRange(location: 0, length: text.length))
            field.font = changed
            if text.length > 0 { field.attributedStringValue = text }
        }
        view.invalidateIntrinsicContentSize()
        view.needsDisplay = true
        view.subviews.forEach { redraw($0, fontFamily: fontFamily) }
    }

    private static func folder(named name: String) -> URL {
        folder.appending(path: name.lowercased().replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression))
    }

    private static func save(_ theme: ThemeFile, images: [String: Data]) throws -> URL {
        let target = folder(named: theme.name)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let kept = Set(theme.imageNames + ["theme.json"])
        for old in (try? FileManager.default.contentsOfDirectory(at: target, includingPropertiesForKeys: nil)) ?? []
        where !kept.contains(old.lastPathComponent) {
            try? FileManager.default.removeItem(at: old)
        }
        for name in theme.imageNames { try images[name]?.write(to: target.appending(path: name)) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(theme).write(to: target.appending(path: "theme.json"))
        return target
    }

    private static func download(_ url: URL, limit: Int) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: url)
        if let status = (response as? HTTPURLResponse)?.statusCode, status != 200 { throw ThemeError("\(url.lastPathComponent) answered \(status)") }
        guard data.count <= limit else { throw ThemeError("\(url.lastPathComponent) is larger than \(limit / 1024) KB") }
        return data
    }

    private static func decode(_ data: Data) -> ThemeFile? {
        try? JSONDecoder().decode(ThemeFile.self, from: data).checked()
    }
}

extension Themes {
    static let bundledArt = Bundle.main.resourceURL?.appending(path: "Art")

    static let builtIn: [ThemeFile] = [
        ThemeFile(name: "Burrow", author: "Burrow",
                  light: .init(background: "#FFFFFF", surface: "#FFFFFF", sidebar: "#FAFAF9", border: "#E7E5E4", outline: "#000000",
                               text: "#0C0A09", muted: "#79716B", hover: "#FFF7ED", accent: "#F54900"),
                  dark: .init(background: "#141211", surface: "#1A1817", sidebar: "#181615", border: "#2A2725", outline: "#33302D",
                              text: "#E7E5E4", muted: "#8A837E", hover: "#221F1D", accent: "#F54900", focus: "#6B6560", shadow: "#2C2826")),
        ThemeFile(name: "Kitty Corner", author: "Burrow",
                  light: .init(background: "#FFFBF5", surface: "#FFFFFF", sidebar: "#FBF3E8", border: "#EADFCF", outline: "#4A3428",
                               text: "#3B2A20", muted: "#8C7462", hover: "#FFEFE3", accent: "#FF7A59"),
                  dark: .init(background: "#1B1612", surface: "#221C17", sidebar: "#1F1915", border: "#34291F", outline: "#3E3127",
                              text: "#EFE3D6", muted: "#9C8877", hover: "#2A221C", accent: "#FF8A6A", focus: "#7A6656", shadow: "#33281F"),
                  critter: .init(sprite: "cats", height: 56)),
        ThemeFile(name: "Lofi", author: "Burrow",
                  light: .init(background: "#FBF9FF", surface: "#FFFFFF", sidebar: "#F4F0FB", border: "#E4DDF2", outline: "#2E2545",
                               text: "#2E2545", muted: "#7C7296", hover: "#F3ECFF", accent: "#E0507F"),
                  dark: .init(background: "#15121D", surface: "#1C1826", sidebar: "#191522", border: "#2C2640", outline: "#352E4C",
                              text: "#E9E4F5", muted: "#9A91B5", hover: "#241E33", accent: "#FF6FA3", focus: "#6E6490", shadow: "#2C2640"),
                  radius: 6, critter: .init(image: "anime-girl.gif", height: 84)),
        ThemeFile(name: "Midnight", author: "Burrow",
                  light: .init(background: "#F8FAFC", surface: "#FFFFFF", sidebar: "#F1F5F9", border: "#E2E8F0", outline: "#0F172A",
                               text: "#0F172A", muted: "#64748B", hover: "#EFF6FF", accent: "#3B82F6"),
                  dark: .init(background: "#0B1120", surface: "#111827", sidebar: "#0F172A", border: "#1E293B", outline: "#263449",
                              text: "#E2E8F0", muted: "#8391A7", hover: "#16213A", accent: "#60A5FA", focus: "#475569", shadow: "#1E293B")),
        ThemeFile(name: "Matcha", author: "Burrow",
                  light: .init(background: "#FAFAF5", surface: "#FFFFFF", sidebar: "#F3F4EC", border: "#E3E5D8", outline: "#1F2A1C",
                               text: "#1F2A1C", muted: "#6B7461", hover: "#F0F5E8", accent: "#5B8C3A"),
                  dark: .init(background: "#121510", surface: "#181C15", sidebar: "#151912", border: "#262C21", outline: "#2F362A",
                              text: "#E4E8DC", muted: "#8A9480", hover: "#1D2319", accent: "#8BC34A", focus: "#5C6652", shadow: "#262C21"),
                  critter: .init(image: "lofi-frog.png", height: 84)),
    ].map { theme in
        var theme = theme
        theme.folder = bundledArt
        return theme
    }
}
