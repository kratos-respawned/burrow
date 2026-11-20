import AppKit
import UniformTypeIdentifiers

final class ThemeStore: NSWindowController {
    static let shared = ThemeStore()

    private let list = NSStackView()
    private let link = NSTextField()
    private let message = NSTextField(labelWithString: "")
    private lazy var removeWallpaperButton = FlatButton("Remove", target: self, action: #selector(removeWallpaper))
    private let spritePicker = NSPopUpButton()
    private static let corners: [(String, ThemeFile.Critter?)] = [("None", nil), ("Pixel cats", .init(sprite: "cats", height: 56)),
                                                                 ("Anime girl", .init(image: "anime-girl.gif", height: 84)),
                                                                 ("Lofi frog", .init(image: "lofi-frog.png", height: 84))]

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 640),
                              styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        window.title = "Theme Store"
        window.titlebarAppearsTransparent = true
        window.backgroundColor = Theme.background
        window.minSize = NSSize(width: 520, height: 420)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.contentView = makeContent()
        window.center()
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: .themeChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(appBecameActive), name: NSApplication.didBecomeActiveNotification, object: nil)
    }

    required init?(coder: NSCoder) { nil }

    func show() {
        reload()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    private func makeContent() -> NSView {
        list.orientation = .vertical
        list.alignment = .width
        list.spacing = 0
        let page = FlippedView()
        list.translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(list)
        let scroll = NSScrollView()
        scroll.documentView = page
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        page.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            page.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            page.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            page.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
            list.topAnchor.constraint(equalTo: page.topAnchor),
            list.bottomAnchor.constraint(equalTo: page.bottomAnchor),
            list.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            list.trailingAnchor.constraint(equalTo: page.trailingAnchor),
        ])

        link.placeholderString = "https://…/theme.json"
        link.font = Theme.mono(12)
        link.focusRingType = .none
        link.bezelStyle = .squareBezel
        link.target = self
        link.action = #selector(install)
        message.font = Theme.mono(11)
        message.textColor = Theme.muted
        message.lineBreakMode = .byTruncatingTail

        let installRow = row([link, FlatButton("Install", symbol: "arrow.down.circle", target: self, action: #selector(install))])
        let wallpaperRow = row([caption("Wallpaper"), FlatButton("Choose Image…", symbol: "photo", target: self, action: #selector(chooseWallpaper)),
                                removeWallpaperButton, NSView()])
        spritePicker.addItems(withTitles: Self.corners.map(\.0))
        spritePicker.target = self
        spritePicker.action = #selector(spritePicked)
        let critterRow = row([caption("Corner"), spritePicker,
                              FlatButton("Choose GIF…", symbol: "cat", target: self, action: #selector(chooseCritter)), NSView()])
        message.alignment = .left
        message.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let folderRow = row([FlatButton("Open Themes Folder", symbol: "folder", target: self, action: #selector(openFolder)), message, NSView()])

        let footer = NSStackView(views: [heading("Your art"), wallpaperRow, critterRow,
                                         heading("Install from link"), installRow, folderRow])
        footer.orientation = .vertical
        footer.alignment = .width
        footer.spacing = 8
        footer.edgeInsets = NSEdgeInsets(top: 12, left: 20, bottom: 16, right: 20)
        let footerBox = FilledView(Theme.sidebar, line: .maxY)
        footer.translatesAutoresizingMaskIntoConstraints = false
        footerBox.addSubview(footer)

        let content = FilledView(Theme.background)
        for view in [scroll, footerBox] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: content.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: footerBox.topAnchor),
            footerBox.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            footerBox.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            footerBox.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            footer.topAnchor.constraint(equalTo: footerBox.topAnchor),
            footer.bottomAnchor.constraint(equalTo: footerBox.bottomAnchor),
            footer.leadingAnchor.constraint(equalTo: footerBox.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: footerBox.trailingAnchor),
        ])
        return content
    }

    @objc private func reload() {
        list.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let current = Themes.current.name
        for theme in Themes.all {
            let card = ThemeCard(theme, isInUse: theme.name == current, canRemove: theme.folder != nil && !Themes.isBuiltIn(theme.name))
            card.onUse = { Themes.use(theme) }
            card.onRemove = { [weak self] in self?.attempt { try Themes.remove(theme) } }
            list.addArrangedSubview(card)
        }
        removeWallpaperButton.isHidden = Themes.current.wallpaper == nil
        let critter = Themes.current.critter
        spritePicker.selectItem(at: Self.corners.firstIndex { $0.1?.sprite == critter?.sprite && $0.1?.image == critter?.image } ?? -1)
    }

    @objc private func appBecameActive() { Themes.reloadCurrent() }

    @objc private func spritePicked() {
        let picked = Self.corners[spritePicker.indexOfSelectedItem].1
        attempt {
            try Themes.customize { theme in
                theme.critter = picked.map { critter in
                    var critter = critter
                    critter.corner = theme.critter?.corner
                    return critter
                }
                guard let image = picked?.image, let url = Themes.bundledArt?.appending(path: image) else { return [:] }
                return [image: try Data(contentsOf: url)]
            }
        }
    }

    @objc private func install() {
        guard let url = URL(string: link.stringValue.trimmingCharacters(in: .whitespaces)), url.scheme == "https" else {
            return say("Paste an https link to a theme.json")
        }
        say("Installing…")
        Task { @MainActor in
            do {
                let theme = try await Themes.install(from: url)
                Themes.use(theme)
                link.stringValue = ""
                say("Installed \(theme.name)")
            } catch {
                say(error.localizedDescription)
            }
        }
    }

    @objc private func chooseWallpaper() {
        pickImage(types: [.image]) { url in try Themes.personalize(wallpaper: url) }
    }

    @objc private func chooseCritter() {
        pickImage(types: [.gif, .png, .webP, .image]) { url in try Themes.personalize(critter: url) }
    }

    @objc private func removeWallpaper() { attempt { try Themes.removeArt(wallpaper: true) } }

    @objc private func openFolder() {
        try? FileManager.default.createDirectory(at: Themes.folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Themes.folder)
    }

    private func pickImage(types: [UTType], then use: @escaping (URL) throws -> Void) {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = types
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            self?.attempt { try use(url) }
        }
    }

    private func attempt(_ change: () throws -> Void) {
        do {
            try change()
            say("")
        } catch {
            say(error.localizedDescription)
        }
    }

    private func say(_ text: String) { message.stringValue = text }

    private func row(_ views: [NSView]) -> NSStackView {
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.spacing = 8
        return row
    }

    private func heading(_ text: String) -> NSView {
        row([NSTextField(labelWithAttributedString: Theme.label(text)), NSView()])
    }

    private func caption(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = Theme.mono(12)
        label.textColor = Theme.foreground
        label.widthAnchor.constraint(equalToConstant: 80).isActive = true
        return label
    }
}

private final class ThemeCard: FilledView {
    var onUse: () -> Void = {}
    var onRemove: () -> Void = {}

    init(_ theme: ThemeFile, isInUse: Bool, canRemove: Bool) {
        super.init(Theme.background, line: .minY)
        let name = NSTextField(labelWithString: theme.name)
        name.font = Theme.mono(13, .bold)
        name.textColor = Theme.foreground
        let extras = [theme.author.map { "by \($0)" }, theme.wallpaper != nil ? "wallpaper" : nil,
                      theme.critter.map { $0.image.map { ($0 as NSString).deletingPathExtension.replacingOccurrences(of: "-", with: " ") } ?? "pixel cats" }].compactMap { $0 }
        let details = NSTextField(labelWithString: extras.joined(separator: " · "))
        details.font = Theme.mono(11)
        details.textColor = Theme.muted
        let words = NSStackView(views: [name, details])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 4
        let use = FlatButton(isInUse ? "In Use" : "Use", target: self, action: #selector(useClicked))
        use.isActive = isInUse
        use.isEnabled = !isInUse
        var views: [NSView] = [ThemePreview(theme.light), ThemePreview(theme.dark), words, NSView(), use]
        if canRemove { views.append(FlatButton("", symbol: "trash", target: self, action: #selector(removeClicked))) }
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.spacing = 12
        row.edgeInsets = NSEdgeInsets(top: 12, left: 20, bottom: 12, right: 20)
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: topAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    @objc private func useClicked() { onUse() }
    @objc private func removeClicked() { onRemove() }
}

private final class ThemePreview: NSView {
    private let colors: ThemeColors

    init(_ palette: ThemeFile.Palette) {
        colors = ThemeColors(palette)
        super.init(frame: .zero)
        NSLayoutConstraint.activate([widthAnchor.constraint(equalToConstant: 96), heightAnchor.constraint(equalToConstant: 56)])
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        colors.background.setFill()
        bounds.fill()
        colors.sidebar.setFill()
        NSRect(x: 0, y: 0, width: 26, height: bounds.height).fill()
        colors.border.setFill()
        NSRect(x: 26, y: 0, width: 1, height: bounds.height).fill()
        colors.accent.setFill()
        NSRect(x: 5, y: bounds.height - 12, width: 16, height: 4).fill()
        for (index, width) in [52.0, 40, 46, 30].enumerated() {
            (index == 1 ? colors.hover : colors.background).setFill()
            let line = NSRect(x: 27, y: bounds.height - 14 - CGFloat(index) * 10, width: bounds.width - 27, height: 10)
            line.fill()
            (index == 1 ? colors.accent : colors.muted).setFill()
            NSRect(x: 33, y: line.minY + 4, width: width, height: 2).fill()
        }
        colors.outline.setStroke()
        NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5)).stroke()
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
