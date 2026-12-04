import AppKit

final class BrowserController: NSWindowController, NSWindowDelegate {
    private(set) var folder: String
    private(set) var files: FileView = Preferences.layout == .grid ? FileGrid() : FileList()
    let searchField = NSTextField()
    lazy var clearSearchButton = FlatButton("", symbol: "xmark", target: self, action: #selector(clearSearchClicked(_:)))
    lazy var searchEverywhereButton = FlatButton("All", target: self, action: #selector(searchEverywhere(_:)))
    lazy var searchHereButton = FlatButton("Here", target: self, action: #selector(searchThisFolder(_:)))
    lazy var searchTextButton = FlatButton("", symbol: "text.magnifyingglass", target: self, action: #selector(toggleTextSearch(_:)))
    let textSearch = TextSearch()
    var searchesText = false
    lazy var listButton = FlatButton("", symbol: "list.bullet", target: self, action: #selector(showAsList(_:)))
    lazy var gridButton = FlatButton("", symbol: "square.grid.2x2", target: self, action: #selector(showAsGrid(_:)))
    private let tabStrip = TabStrip()
    private var content: BrowserContent!
    lazy var sidebarButton = FlatButton("", symbol: "sidebar.left", target: self, action: #selector(toggleSidebarPane(_:)))
    lazy var backButton = FlatButton("", symbol: "chevron.left", target: self, action: #selector(goBack(_:)))
    lazy var forwardButton = FlatButton("", symbol: "chevron.right", target: self, action: #selector(goForward(_:)))
    let titleLabel = NSTextField(labelWithString: "")
    lazy var appButtons = [
        FlatButton(DevApps.name(of: DevApps.terminal), symbol: "terminal", target: self, action: #selector(openInTerminal(_:))),
        FlatButton("Claude", symbol: "sparkle", target: self, action: #selector(startClaude(_:))),
        FlatButton("Preview", symbol: "sidebar.right", target: self, action: #selector(togglePreview(_:))),
    ]
    lazy var shelfButtons = [
        FlatButton("AirDrop", symbol: "dot.radiowaves.left.and.right", target: self, action: #selector(airDropShelf(_:))),
        FlatButton("Share by Link", symbol: "qrcode", target: self, action: #selector(shareShelf(_:))),
    ]
    var topBar: TopBar!
    private let sidebar = Sidebar()
    let statusBar = StatusBar()
    private let preview = PreviewPane()
    private let loader = FolderLoader()
    private var previewItem: NSSplitViewItem!
    private var sidebarItem: NSSplitViewItem!
    private var watcher: FolderWatcher?
    private var back: [String] = []
    private var forward: [String] = []
    private var searchRefreshPending = false
    private var tabs: [BrowserTab]
    private var currentTab = 0
    private(set) var folderItems: [FileItem] = []
    private var repo: RepoState?
    private var volumes: [Place] = []
    private var sort = FileSort(foldersFirst: Config.current.foldersFirst)

    var isSearching: Bool { !searchField.stringValue.isEmpty }
    var isOnShelf: Bool { folder == Shelf.folder }
    var canGoBack: Bool { !back.isEmpty }
    var canGoForward: Bool { !forward.isEmpty }

    convenience init(folder: String) {
        self.init(tab: BrowserTab(folder: folder))
    }

    private init(tab: BrowserTab) {
        folder = tab.folder
        back = tab.back
        forward = tab.forward
        tabs = [tab]
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 680),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.toolbarStyle = .unified
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.backgroundColor = Theme.background
        window.tabbingMode = .disallowed
        window.minSize = NSSize(width: 760, height: 360)
        super.init(window: window)
        window.delegate = self
        window.contentViewController = makeLayout()
        window.toolbar = makeToolbar()
        window.center()
        window.setFrameAutosaveName("browser")
        wireUp()
        loadVolumes()
        open(folder: tab.folder, selecting: tab.selection, recordHistory: false)
    }

    required init?(coder: NSCoder) { nil }

    func open(folder path: String, selecting selection: String? = nil, recordHistory: Bool = true) {
        guard FolderListing.item(atPath: path)?.isFolder == true else { return reveal(path) }
        if recordHistory && path != folder { back.append(folder); forward.removeAll() }
        folder = path
        Preferences.lastFolder = path
        files.folder = path
        clearSearch()
        files.showsFolderColumn = isOnShelf
        topBar.unavailable = isOnShelf ? Array(appButtons.prefix(2)) : shelfButtons
        window?.title = path == "/" ? "Macintosh HD" : FileManager.default.displayName(atPath: path)
        titleLabel.stringValue = window?.title ?? ""
        tabs[currentTab].folder = path
        showTabs()
        backButton.isEnabled = canGoBack
        forwardButton.isEnabled = canGoForward
        window?.representedURL = URL(fileURLWithPath: path)
        statusBar.show(folder: path)
        statusBar.show(claude: ClaudeSessions.shared.session(containing: path))
        sidebar.highlight(path)
        watcher = FolderWatcher(path: path) { [weak self] in self?.reload() }
        reload(selecting: selection)
        refreshRepo()
    }

    func reveal(_ path: String) {
        open(folder: (path as NSString).deletingLastPathComponent, selecting: path)
    }

    func reload(selecting path: String? = nil, then finished: @escaping () -> Void = {}) {
        let loaded: ([FileItem]) -> Void = { [weak self] items in
            guard let self else { return }
            folderItems = items
            if !isSearching { files.show(items, selecting: path) }
            showSummary()
            finished()
        }
        if isOnShelf {
            loader.sort(Shelf.shared.files, by: sort, done: loaded)
        } else {
            loader.load(folder, sort: sort, showHidden: Preferences.showHidden, done: loaded)
        }
    }

    func open(_ items: [FileItem]) {
        if let folderItem = items.first(where: \.isFolder), items.count == 1 { return open(folder: folderItem.path) }
        for item in items {
            NSWorkspace.shared.open(item.url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func goBack() {
        guard let previous = back.popLast() else { return }
        forward.append(folder)
        open(folder: previous, recordHistory: false)
    }

    func goForward() {
        guard let next = forward.popLast() else { return }
        back.append(folder)
        open(folder: next, recordHistory: false)
    }

    func goUp() {
        guard folder != "/" else { return }
        open(folder: (folder as NSString).deletingLastPathComponent, selecting: folder)
    }

    func present(_ error: Error?) {
        guard let error, let window else { return }
        NSAlert(error: error).beginSheetModal(for: window)
    }

    func present(message: String, detail: String) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        alert.beginSheetModal(for: window)
    }

    func toggleSidebarPane() {
        sidebarItem.animator().isCollapsed.toggle()
    }

    func togglePreview() {
        previewItem.animator().isCollapsed.toggle()
        Preferences.showsPreview = !previewItem.isCollapsed
        if !previewItem.isCollapsed { preview.show(files.selectedItems.first) }
    }

    func refreshRepo() {
        let folder = folder, known = repo
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let quick = Repo.quickState(for: folder) else {
                DispatchQueue.main.async { self?.show(repo: nil) }
                return
            }
            if known?.root != quick.root || known?.branch != quick.branch {
                DispatchQueue.main.async { self?.show(repo: quick) }
            }
            let full = Repo.fullState(for: quick)
            DispatchQueue.main.async { if self?.folder.hasPrefix(full.root) == true { self?.show(repo: full) } }
        }
    }

    func switchBranch(_ branch: String) {
        guard let root = repo?.root else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let failure = Repo.switchBranch(branch, in: root)
            DispatchQueue.main.async {
                if let failure { self?.present(message: "Couldn't switch to \(branch)", detail: failure) }
                self?.refreshRepo()
                self?.reload()
            }
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        refreshRepo()
    }

    func windowWillClose(_ notification: Notification) {
        AppDelegate.shared.forget(self)
    }

    func newTab(folder newFolder: String? = nil) {
        saveCurrentTab()
        tabs.insert(BrowserTab(folder: newFolder ?? folder), at: currentTab + 1)
        currentTab += 1
        restoreCurrentTab()
    }

    func selectTab(at index: Int) {
        guard tabs.indices.contains(index), index != currentTab else { return }
        saveCurrentTab()
        currentTab = index
        restoreCurrentTab()
    }

    func closeTab(at index: Int) {
        guard tabs.count > 1 else { return window?.performClose(nil) ?? () }
        tabs.remove(at: index)
        if index < currentTab { currentTab -= 1 }
        guard index == currentTab || currentTab == tabs.count else { return showTabs() }
        currentTab = min(currentTab, tabs.count - 1)
        restoreCurrentTab()
    }

    func moveTab(from source: Int, to destination: Int) {
        let moved = tabs.remove(at: source)
        tabs.insert(moved, at: destination)
        let current = currentTab
        if current == source { currentTab = destination }
        else if source < current && destination >= current { currentTab -= 1 }
        else if source > current && destination <= current { currentTab += 1 }
        showTabs()
    }

    func detachTab(at index: Int, to screenPoint: NSPoint) {
        guard tabs.count > 1, let frame = window?.frame else { return }
        saveCurrentTab()
        let detached = BrowserController(tab: tabs[index])
        closeTab(at: index)
        detached.window?.setFrame(frame, display: false)
        detached.window?.setFrameTopLeftPoint(NSPoint(x: screenPoint.x - 120, y: screenPoint.y + 16))
        AppDelegate.shared.keep(detached)
        detached.showWindow(nil)
    }

    func closeCurrentTab() { closeTab(at: currentTab) }
    func showNextTab() { selectTab(at: (currentTab + 1) % tabs.count) }
    func showPreviousTab() { selectTab(at: (currentTab + tabs.count - 1) % tabs.count) }

    private func saveCurrentTab() {
        tabs[currentTab] = BrowserTab(folder: folder, back: back, forward: forward, selection: files.selectedItems.first?.path)
    }

    private func restoreCurrentTab() {
        let tab = tabs[currentTab]
        back = tab.back
        forward = tab.forward
        open(folder: tab.folder, selecting: tab.selection, recordHistory: false)
    }

    private func showTabs() {
        tabStrip.show(tabs.map { $0.folder == "/" ? "Macintosh HD" : FileManager.default.displayName(atPath: $0.folder) },
                      current: currentTab)
    }

    private func show(repo state: RepoState?) {
        repo = state
        statusBar.show(repo: state)
    }

    private func makeLayout() -> NSViewController {
        let split = NSSplitViewController()
        // A plain pane, because the sidebar style floats an inset glass panel in the corner of the window.
        sidebarItem = NSSplitViewItem(viewController: sidebar)
        sidebarItem.canCollapse = true
        sidebarItem.holdingPriority = .init(260)
        sidebarItem.minimumThickness = 170
        sidebarItem.maximumThickness = 320
        previewItem = NSSplitViewItem(inspectorWithViewController: preview)
        previewItem.minimumThickness = 260
        previewItem.isCollapsed = !Preferences.showsPreview
        split.addSplitViewItem(sidebarItem)
        content = BrowserContent(topBar: makeTopBar(), files: files, tabStrip: tabStrip, statusBar: statusBar)
        split.addSplitViewItem(NSSplitViewItem(viewController: content))
        split.addSplitViewItem(previewItem)
        split.splitView.autosaveName = "browser-split"
        NotificationCenter.default.addObserver(self, selector: #selector(panesResized), name: NSSplitView.didResizeSubviewsNotification,
                                               object: split.splitView)
        return split
    }

    @objc private func panesResized() {
        guard let window, let content else { return }
        let titlebarControlsEnd = sidebarButton.convert(sidebarButton.bounds, to: nil).maxX
        content.topBarLeading = max(10, titlebarControlsEnd + 10 - content.view.convert(NSPoint.zero, to: nil).x)
        let isCompact = window.frame.width - (sidebarItem.isCollapsed ? 0 : sidebar.view.frame.width) < 1000
        guard isCompact != appButtons[0].isCompact else { return }
        (appButtons + shelfButtons).forEach { $0.isCompact = isCompact }
    }

    func show(layout: FileLayout) {
        Preferences.layout = layout
        listButton.isActive = layout == .list
        gridButton.isActive = layout == .grid
        guard (layout == .grid) != (files is FileGrid) else { return }
        let shown = files.items, selected = Set(files.selectedItems.map(\.path)), searching = files.showsFolderColumn
        files = layout == .grid ? FileGrid() : FileList()
        configureFiles()
        files.showsFolderColumn = searching
        content.swap(to: files)
        files.show(shown)
        files.select(paths: selected)
        files.focus()
    }

    private func configureFiles() {
        files.delegate = self
        files.sort = sort
        files.folder = folder
        files.accessory = { item in
            guard item.isFolder, ClaudeSessions.shared.isWorking(in: item.path) else { return nil }
            let mascot = ClaudeMascot(size: 12)
            mascot.isWorking = true
            return mascot
        }
    }

    private func wireUp() {
        configureFiles()
        showSearchScope()
        listButton.isActive = files is FileList
        gridButton.isActive = files is FileGrid
        tabStrip.onNewTab = { [weak self] in self?.newTab() }
        tabStrip.onSelect = { [weak self] index in self?.selectTab(at: index) }
        tabStrip.onClose = { [weak self] index in self?.closeTab(at: index) }
        tabStrip.onMove = { [weak self] source, destination in self?.moveTab(from: source, to: destination) }
        tabStrip.onDetach = { [weak self] index, point in self?.detachTab(at: index, to: point) }
        sidebar.onOpen = { [weak self] path in self?.open(folder: path) }
        statusBar.onOpenFolder = { [weak self] path in self?.open(folder: path) }
        statusBar.onSwitchBranch = { [weak self] branch in self?.switchBranch(branch) }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(claudeChanged), name: .claudeSessionsChanged, object: nil)
        center.addObserver(self, selector: #selector(shelfChanged), name: .shelfChanged, object: nil)
        Shelf.shared.start()
        center.addObserver(self, selector: #selector(hiddenChanged), name: .showHiddenChanged, object: nil)
        center.addObserver(self, selector: #selector(indexChanged), name: .searchIndexChanged, object: nil)
        center.addObserver(self, selector: #selector(favoritesChanged), name: .favoritesChanged, object: nil)
        showSidebar()
    }

    @objc private func claudeChanged() {
        showSidebar()
        files.refreshAccessories()
        statusBar.show(claude: ClaudeSessions.shared.session(containing: folder))
    }

    @objc private func shelfChanged() {
        if isOnShelf { reload() }
    }

    @objc private func favoritesChanged() {
        showSidebar()
    }

    @objc private func hiddenChanged() {
        reload()
    }

    // The index changes every half second while files churn, and each search uses every core.
    @objc private func indexChanged() {
        guard isSearching else { return showSummary() }
        guard !searchRefreshPending else { return }
        searchRefreshPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self else { return }
            searchRefreshPending = false
            if isSearching { search() }
        }
    }

    private func showSidebar() {
        let favorites = Config.current.favorites.map(Config.expand).filter { FileManager.default.fileExists(atPath: $0) }
            .map { Place(title: $0 == FileLook.home ? NSUserName() : FileManager.default.displayName(atPath: $0), path: $0, symbol: symbol(for: $0)) }
        let claude = ClaudeSessions.shared.running.map {
            Place(title: $0.title, path: $0.cwd, symbol: "sparkle", isClaudeWorking: $0.isWorking)
        }
        let shelf = Place(title: "Shelf", path: Shelf.folder, symbol: "tray.full")
        let groups = [PlaceGroup(title: "Favorites", places: favorites + [shelf]),
                      PlaceGroup(title: "Claude", places: claude),
                      PlaceGroup(title: "Locations", places: volumes)].filter { !$0.places.isEmpty }
        sidebar.show(groups, highlighting: folder)
    }

    private func loadVolumes() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: .skipHiddenVolumes) ?? []
            let places = urls.map { Place(title: $0.path == "/" ? "Macintosh HD" : $0.lastPathComponent, path: $0.path,
                                          symbol: $0.path == "/" ? "internaldrive" : "externaldrive") }
            DispatchQueue.main.async { self?.volumes = places; self?.showSidebar() }
        }
    }

    private func symbol(for path: String) -> String {
        let home = FileLook.home
        switch path {
        case home: return "house"
        case home + "/Desktop": return "menubar.dock.rectangle"
        case home + "/Downloads": return "arrow.down.circle"
        case home + "/Documents": return "doc"
        case "/Applications": return "square.grid.2x2"
        default: return "folder"
        }
    }

    private func showSummary() {
        guard !isSearching else { return }
        let count = folderItems.count
        let indexing = SearchIndex.shared.progress.map { " · indexing \($0.formatted()) files" } ?? ""
        statusBar.show(summary: "\(count.formatted()) item\(count == 1 ? "" : "s")" + indexing)
    }
}

extension BrowserController: FileListDelegate {
    func fileList(open items: [FileItem]) {
        open(items)
    }

    func fileList(selectionChanged items: [FileItem]) {
        if !previewItem.isCollapsed { preview.show(items.first) }
    }

    func fileList(drop urls: [URL], into folder: String, copy: Bool) {
        if folder == Shelf.folder { return Shelf.shared.add(urls.map(\.path)) }
        FileOperations.transfer(urls, into: folder, forceCopy: copy) { [weak self] in self?.present($0) }
    }

    func fileList(rename item: FileItem, to name: String) {
        FileOperations.rename(item, to: name) { [weak self] error in
            self?.present(error)
            self?.reload(selecting: item.parentPath + "/" + name)
        }
    }

    func fileList(sortChanged newSort: FileSort) {
        sort = FileSort(key: newSort.key, ascending: newSort.ascending, foldersFirst: Config.current.foldersFirst)
        loader.sort(isSearching ? files.items : folderItems, by: sort) { [weak self] sorted in
            guard let self else { return }
            if isSearching { files.show(sorted) } else { folderItems = sorted; files.show(sorted) }
        }
    }

    func fileList(menuFor items: [FileItem]) -> NSMenu {
        isOnShelf ? FileMenu.make(forShelf: items) : FileMenu.make(for: items, in: folder, searching: isSearching)
    }
}

fileprivate struct BrowserTab {
    var folder: String
    var back: [String] = []
    var forward: [String] = []
    var selection: String?
}

private final class BrowserContent: NSViewController {
    private var files: FileView
    private let topBar: TopBar
    private lazy var topBarLeadingConstraint = topBar.leadingAnchor.constraint(equalTo: art.leadingAnchor, constant: 10)
    var topBarLeading: CGFloat {
        get { topBarLeadingConstraint.constant }
        set { if topBarLeadingConstraint.constant != newValue { topBarLeadingConstraint.constant = newValue } }
    }
    private let tabStrip: TabStrip
    private let statusBar: StatusBar
    private let stack = NSStackView()
    private let art = ThemeArtView()

    init(topBar: TopBar, files: FileView, tabStrip: TabStrip, statusBar: StatusBar) {
        self.topBar = topBar
        self.files = files
        self.tabStrip = tabStrip
        self.statusBar = statusBar
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        stack.orientation = .vertical
        stack.alignment = .width
        stack.spacing = 0
        stack.setViews([tabStrip, files.view, statusBar], in: .top)
        stack.setHuggingPriority(.defaultLow, for: .vertical)
        addChild(files)
        let container = art
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        topBar.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(topBar)
        NSLayoutConstraint.activate([
            topBarLeadingConstraint,
            topBar.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -10),
            topBar.topAnchor.constraint(equalTo: container.topAnchor),
            topBar.bottomAnchor.constraint(equalTo: container.safeAreaLayoutGuide.topAnchor),
            stack.topAnchor.constraint(equalTo: container.safeAreaLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
        view = container
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        art.bottomInset = statusBar.isHidden ? 0 : statusBar.frame.height
    }

    func swap(to newFiles: FileView) {
        files.view.removeFromSuperview()
        files.removeFromParent()
        files = newFiles
        addChild(newFiles)
        stack.insertArrangedSubview(newFiles.view, at: 1)
    }
}
