import AppKit

extension BrowserController: NSTextFieldDelegate {
    func search() {
        let query = searchField.stringValue.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return clearSearch() }
        guard !looksLikePath(query) else { return }
        files.showsFolderColumn = true
        if searchesText { return searchText(query) }
        textSearch.cancel()
        SearchIndex.shared.search(query, within: Preferences.searchesThisFolder ? folder : nil) { [weak self] results, milliseconds in
            guard let self, isSearching else { return }
            files.show(results)
            let scope = Preferences.searchesThisFolder ? "in \(FileManager.default.displayName(atPath: folder))" : "everywhere"
            let indexing = SearchIndex.shared.progress.map { " · still indexing, \($0.formatted()) files so far" } ?? ""
            statusBar.show(summary: "\(results.count.formatted()) results \(scope) · \(milliseconds.formatted(.number.precision(.fractionLength(1)))) ms\(indexing)")
        }
    }

    private func searchText(_ query: String) {
        let roots = Preferences.searchesThisFolder ? [folder] : Config.current.searchRoots.map(Config.expand)
        textSearch.search(query, in: roots) { [weak self] results, isDone, milliseconds in
            guard let self, isSearching else { return }
            files.show(results)
            let scope = Preferences.searchesThisFolder ? "in \(FileManager.default.displayName(atPath: folder))" : "everywhere"
            let state = isDone ? "\(milliseconds.formatted(.number.precision(.fractionLength(0)))) ms" : "searching…"
            let capped = isDone && results.count >= 300 ? " (first 300)" : ""
            statusBar.show(summary: "\(results.count.formatted()) files contain it \(scope)\(capped) · \(state)")
        }
    }

    func clearSearch() {
        clearSearchButton.isHidden = true
        textSearch.cancel()
        SearchIndex.shared.forgetFolderSearch()
        guard files.showsFolderColumn || isSearching else { return }
        searchField.stringValue = ""
        files.showsFolderColumn = isOnShelf
        files.show(folderItems)
        reload()
    }

    func controlTextDidChange(_ notification: Notification) {
        clearSearchButton.isHidden = !isSearching
        search()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            let query = searchField.stringValue.trimmingCharacters(in: .whitespaces)
            if looksLikePath(query) { goToPath(query) } else { files.focus() }
            return true
        case #selector(NSResponder.moveDown(_:)):
            files.focus()
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            clearSearch()
            files.focus()
            return true
        default:
            return false
        }
    }

    private func looksLikePath(_ query: String) -> Bool {
        query.hasPrefix("/") || query.hasPrefix("~")
    }

    private func goToPath(_ typed: String) {
        let path = Config.expand(typed)
        guard FileManager.default.fileExists(atPath: path) else { return NSSound.beep() }
        open(folder: path)
        files.focus()
    }
}

@objc extension BrowserController {
    func openSelection(_ sender: Any?) { open(files.selectedItems) }
    func openInTerminal(_ sender: Any?) { DevApps.openInTerminal(targetFolder) }
    func openInEditor(_ sender: Any?) { DevApps.openInEditor(files.selectedItems.isEmpty ? [URL(fileURLWithPath: folder)] : files.selectedItems.map(\.url)) }
    func startClaude(_ sender: Any?) { DevApps.startClaude(in: targetFolder) }
    func goBack(_ sender: Any?) { goBack() }
    func goForward(_ sender: Any?) { goForward() }
    func goUp(_ sender: Any?) { goUp() }
    func goHome(_ sender: Any?) { open(folder: FileLook.home) }
    func goDesktop(_ sender: Any?) { open(folder: FileLook.home + "/Desktop") }
    func goDownloads(_ sender: Any?) { open(folder: FileLook.home + "/Downloads") }
    func goApplications(_ sender: Any?) { open(folder: "/Applications") }
    func goWork(_ sender: Any?) { open(folder: FileLook.home + "/Desktop/work") }
    func togglePreview(_ sender: Any?) { togglePreview() }
    func toggleSidebarPane(_ sender: Any?) { toggleSidebarPane() }
    func showAsList(_ sender: Any?) { show(layout: .list) }
    func showAsGrid(_ sender: Any?) { show(layout: .grid) }
    func quickLook(_ sender: Any?) { files.toggleQuickLook() }
    func rename(_ sender: Any?) { files.beginRename() }

    func goToFolder(_ sender: Any?) {
        window?.makeFirstResponder(searchField)
        searchField.stringValue = "~/"
        searchField.currentEditor()?.selectedRange = NSRange(location: 2, length: 0)
    }

    func performFind(_ sender: Any?) {
        setTextSearch(false)
        window?.makeFirstResponder(searchField)
    }

    func findInFiles(_ sender: Any?) {
        guard TextSearch.isAvailable else { return NSSound.beep() }
        setTextSearch(true)
        window?.makeFirstResponder(searchField)
    }

    func toggleTextSearch(_ sender: Any?) {
        setTextSearch(!searchesText)
        window?.makeFirstResponder(searchField)
    }

    private func setTextSearch(_ on: Bool) {
        guard on != searchesText else { return }
        searchesText = on
        searchTextButton.isActive = on
        searchTextButton.toolTip = on ? "Searching inside files (⌘⇧F) · click for names" : "Search inside files (⌘⇧F)"
        searchField.placeholderString = on ? "Search inside files" : "Search files"
        if isSearching { search() }
    }

    func clearSearchClicked(_ sender: Any?) {
        clearSearch()
        window?.makeFirstResponder(searchField)
    }

    func searchEverywhere(_ sender: Any?) { setSearchScope(thisFolder: false) }
    func searchThisFolder(_ sender: Any?) { setSearchScope(thisFolder: true) }

    func showSearchScope() {
        searchEverywhereButton.toolTip = "Search everywhere"
        searchHereButton.toolTip = "Search this folder"
        searchEverywhereButton.isActive = !Preferences.searchesThisFolder
        searchHereButton.isActive = Preferences.searchesThisFolder
        searchTextButton.toolTip = "Search inside files (⌘⇧F)"
    }

    private func setSearchScope(thisFolder: Bool) {
        Preferences.searchesThisFolder = thisFolder
        showSearchScope()
        if isSearching { search() }
    }

    func toggleHidden(_ sender: Any?) {
        Preferences.showHidden.toggle()
        NotificationCenter.default.post(name: .showHiddenChanged, object: nil)
    }

    func newFolder(_ sender: Any?) {
        FileOperations.newFolder(in: folder) { [weak self] path, error in
            guard let self, let path else { return self?.present(error) ?? () }
            clearSearch()
            reload(selecting: path) { [weak self] in self?.files.beginRename() }
        }
    }

    func moveToTrash(_ sender: Any?) {
        let urls = files.selectedItems.map(\.url)
        guard !urls.isEmpty else { return }
        if isOnShelf { return Shelf.shared.remove(urls.map(\.path)) }
        FileOperations.trash(urls) { [weak self] in self?.present($0) }
    }

    func duplicate(_ sender: Any?) {
        FileOperations.duplicate(files.selectedItems.map(\.url)) { [weak self] in self?.present($0) }
    }

    func copy(_ sender: Any?) {
        let urls = files.selectedItems.map { $0.url as NSURL }
        guard !urls.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(urls)
    }

    func copyPath(_ sender: Any?) {
        let paths = files.selectedItems.isEmpty ? [folder] : files.selectedItems.map(\.path)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(paths.joined(separator: "\n"), forType: .string)
    }

    func addToShelf(_ sender: Any?) { Shelf.shared.add(files.selectedItems.map(\.path)) }
    func airDropShelf(_ sender: Any?) { Shelf.shared.airDrop() }
    func shareShelf(_ sender: Any?) { Shelf.shared.shareByLink() }
    func clearShelf(_ sender: Any?) { Shelf.shared.clear() }

    func paste(_ sender: Any?) { pasteFiles(moving: false) }
    func pasteMovingFiles(_ sender: Any?) { pasteFiles(moving: true) }

    func showInEnclosingFolder(_ sender: Any?) {
        guard let item = files.selectedItems.first else { return }
        reveal(item.path)
    }

    func newTab(_ sender: Any?) { newTab() }
    func openInNewTab(_ sender: NSMenuItem) { (sender.representedObject as? String).map { newTab(folder: $0) } }
    func openInNewWindow(_ sender: NSMenuItem) { (sender.representedObject as? String).map(AppDelegate.shared.newBrowser) }
    func closeTab(_ sender: Any?) { closeCurrentTab() }
    func showNextTab(_ sender: Any?) { showNextTab() }
    func showPreviousTab(_ sender: Any?) { showPreviousTab() }

    private func pasteFiles(moving: Bool) {
        guard let urls = NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty else { return NSSound.beep() }
        if isOnShelf { return Shelf.shared.add(urls.map(\.path)) }
        let destination = folder
        if moving {
            FileOperations.transfer(urls, into: destination, forceCopy: false) { [weak self] in self?.present($0) }
        } else {
            FileOperations.transfer(urls, into: destination, forceCopy: true) { [weak self] in self?.present($0) }
        }
    }

    private var targetFolder: String {
        guard let item = files.selectedItems.first else { return folder }
        return item.isFolder ? item.path : item.parentPath
    }
}

extension BrowserController: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let hasSelection = !files.selectedItems.isEmpty
        let isArrowKey = item.keyEquivalent.unicodeScalars.contains { (0xF700...0xF703).contains($0.value) }
        if isArrowKey, window?.firstResponder is NSText { return false }
        switch item.action {
        case #selector(openSelection(_:)), #selector(moveToTrash(_:)), #selector(duplicate(_:)), #selector(copy(_:)), #selector(addToShelf(_:)),
             #selector(quickLook(_:)), #selector(showInEnclosingFolder(_:)):
            return hasSelection
        case #selector(rename(_:)): return hasSelection && !isOnShelf
        case #selector(newFolder(_:)), #selector(openInTerminal(_:)), #selector(startClaude(_:)): return !isOnShelf
        case #selector(airDropShelf(_:)), #selector(shareShelf(_:)), #selector(clearShelf(_:)): return !Shelf.shared.files.isEmpty
        case #selector(goBack(_:)): return canGoBack
        case #selector(goForward(_:)): return canGoForward
        case #selector(toggleHidden(_:)):
            item.state = Preferences.showHidden ? .on : .off
            return true
        case #selector(paste(_:)), #selector(pasteMovingFiles(_:)):
            return NSPasteboard.general.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        default:
            return true
        }
    }
}

enum FileMenu {
    static func make(for items: [FileItem], in folder: String, searching: Bool) -> NSMenu {
        let menu = NSMenu()
        let terminal = DevApps.name(of: DevApps.terminal), editor = DevApps.name(of: DevApps.editor)
        if items.isEmpty {
            menu.addItem(entry("New Folder", #selector(BrowserController.newFolder(_:)), symbol: "folder.badge.plus"))
            menu.addItem(favorite(folder))
            menu.addItem(.separator())
            menu.addItem(entry("Open in \(terminal)", #selector(BrowserController.openInTerminal(_:)), symbol: "terminal"))
            menu.addItem(entry("Open in \(editor)", #selector(BrowserController.openInEditor(_:)), symbol: "chevron.left.forwardslash.chevron.right"))
            menu.addItem(entry("Start Claude Here", #selector(BrowserController.startClaude(_:)), symbol: "sparkle"))
            menu.addItem(.separator())
            menu.addItem(entry("Copy Path", #selector(BrowserController.copyPath(_:)), symbol: "link"))
            menu.addItem(entry("Paste", #selector(BrowserController.paste(_:)), symbol: "doc.on.clipboard"))
            return menu
        }
        guard items.count == 1, let item = items.first else { return addActions(forMany: items.count, to: menu, editor: editor) }
        let isFolder = item.isPlainFolder
        menu.addItem(entry("Open", #selector(BrowserController.openSelection(_:)), symbol: "arrow.up.forward.app"))
        if isFolder { openElsewhere(item.path).forEach(menu.addItem) }
        if !isFolder { menu.addItem(openWith(item)) }
        if searching { menu.addItem(entry("Show in Enclosing Folder", #selector(BrowserController.showInEnclosingFolder(_:)), symbol: "folder")) }
        if isFolder { menu.addItem(favorite(item.path)) }
        menu.addItem(.separator())
        if isFolder { menu.addItem(entry("Open in \(terminal)", #selector(BrowserController.openInTerminal(_:)), symbol: "terminal")) }
        menu.addItem(entry("Open in \(editor)", #selector(BrowserController.openInEditor(_:)), symbol: "chevron.left.forwardslash.chevron.right"))
        if isFolder { menu.addItem(entry("Start Claude Here", #selector(BrowserController.startClaude(_:)), symbol: "sparkle")) }
        menu.addItem(.separator())
        menu.addItem(entry("Quick Look", #selector(BrowserController.quickLook(_:)), symbol: "eye"))
        menu.addItem(entry("Rename", #selector(BrowserController.rename(_:)), symbol: "pencil"))
        menu.addItem(entry("Duplicate", #selector(BrowserController.duplicate(_:)), symbol: "plus.square.on.square"))
        menu.addItem(entry("Copy", #selector(BrowserController.copy(_:)), symbol: "doc.on.doc"))
        menu.addItem(entry("Copy Path", #selector(BrowserController.copyPath(_:)), symbol: "link"))
        menu.addItem(entry("Add to AirDrop Shelf", #selector(BrowserController.addToShelf(_:)), symbol: "square.and.arrow.up.on.square"))
        menu.addItem(.separator())
        menu.addItem(entry("Move to Trash", #selector(BrowserController.moveToTrash(_:)), symbol: "trash"))
        return menu
    }

    /// The shelf lists files from anywhere, so removing takes the place of trashing and nothing is created inside it.
    static func make(forShelf items: [FileItem]) -> NSMenu {
        guard !items.isEmpty else { return shelf() }
        let menu = NSMenu()
        let count = items.count == 1 ? "" : " \(items.count) Items"
        menu.addItem(entry("Open\(count)", #selector(BrowserController.openSelection(_:)), symbol: "arrow.up.forward.app"))
        if items.count == 1 {
            menu.addItem(entry("Show in Enclosing Folder", #selector(BrowserController.showInEnclosingFolder(_:)), symbol: "folder"))
        }
        menu.addItem(entry("Quick Look\(count)", #selector(BrowserController.quickLook(_:)), symbol: "eye"))
        menu.addItem(entry("Copy\(count)", #selector(BrowserController.copy(_:)), symbol: "doc.on.doc"))
        menu.addItem(entry(items.count == 1 ? "Copy Path" : "Copy \(items.count) Paths", #selector(BrowserController.copyPath(_:)), symbol: "link"))
        menu.addItem(.separator())
        menu.addItem(entry("Remove\(count) from Shelf", #selector(BrowserController.moveToTrash(_:)), symbol: "minus.circle"))
        return menu
    }

    static func shelf() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(entry("AirDrop Shelf", #selector(BrowserController.airDropShelf(_:)), symbol: "dot.radiowaves.left.and.right"))
        menu.addItem(entry("Share Shelf by Link", #selector(BrowserController.shareShelf(_:)), symbol: "qrcode"))
        menu.addItem(.separator())
        menu.addItem(entry("Paste", #selector(BrowserController.paste(_:)), symbol: "doc.on.clipboard"))
        menu.addItem(entry("Clear Shelf", #selector(BrowserController.clearShelf(_:)), symbol: "xmark.circle"))
        return menu
    }

    private static func addActions(forMany count: Int, to menu: NSMenu, editor: String) -> NSMenu {
        menu.addItem(entry("Quick Look \(count) Items", #selector(BrowserController.quickLook(_:)), symbol: "eye"))
        menu.addItem(entry("Open \(count) Items in \(editor)", #selector(BrowserController.openInEditor(_:)), symbol: "chevron.left.forwardslash.chevron.right"))
        menu.addItem(.separator())
        menu.addItem(entry("Duplicate \(count) Items", #selector(BrowserController.duplicate(_:)), symbol: "plus.square.on.square"))
        menu.addItem(entry("Copy \(count) Items", #selector(BrowserController.copy(_:)), symbol: "doc.on.doc"))
        menu.addItem(entry("Copy \(count) Paths", #selector(BrowserController.copyPath(_:)), symbol: "link"))
        menu.addItem(entry("Add \(count) Items to AirDrop Shelf", #selector(BrowserController.addToShelf(_:)), symbol: "square.and.arrow.up.on.square"))
        menu.addItem(.separator())
        menu.addItem(entry("Move \(count) Items to Trash", #selector(BrowserController.moveToTrash(_:)), symbol: "trash"))
        return menu
    }

    static func openElsewhere(_ path: String) -> [NSMenuItem] {
        [entry("Open in New Tab", #selector(BrowserController.openInNewTab(_:)), symbol: "plus.rectangle.on.rectangle"),
         entry("Open in New Window", #selector(BrowserController.openInNewWindow(_:)), symbol: "macwindow.badge.plus")].map { item in
            item.representedObject = path
            return item
        }
    }

    static func favorite(_ path: String) -> NSMenuItem {
        let isFavorite = Config.isFavorite(path)
        let item = entry(isFavorite ? "Remove from Favorites" : "Add to Favorites", #selector(Favorites.toggle(_:)),
                         symbol: isFavorite ? "star.slash" : "star")
        item.target = Favorites.shared
        item.representedObject = path
        return item
    }

    private static func entry(_ title: String, _ action: Selector, symbol: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        return item
    }

    private static func openWith(_ item: FileItem) -> NSMenuItem {
        let parent = NSMenuItem(title: "Open With", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        let apps = NSWorkspace.shared.urlsForApplications(toOpen: item.url).prefix(12)
        for app in apps {
            let entry = NSMenuItem(title: DevApps.name(of: app), action: #selector(OpenWith.open(_:)), keyEquivalent: "")
            entry.target = OpenWith.shared
            entry.representedObject = (item.url, app)
            let icon = NSWorkspace.shared.icon(forFile: app.path)
            icon.size = NSSize(width: 16, height: 16)
            entry.image = icon
            submenu.addItem(entry)
        }
        parent.submenu = submenu
        return parent
    }
}

private final class Favorites: NSObject {
    static let shared = Favorites()

    @objc func toggle(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        Config.setFavorite(path, !Config.isFavorite(path))
    }
}

private final class OpenWith: NSObject {
    static let shared = OpenWith()

    @objc func open(_ sender: NSMenuItem) {
        guard let (file, app) = sender.representedObject as? (URL, URL) else { return }
        NSWorkspace.shared.open([file], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }
}
