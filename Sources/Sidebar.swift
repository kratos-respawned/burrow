import AppKit

struct Place: Equatable {
    let title: String
    let path: String
    let symbol: String
    var isClaudeWorking = false
}

struct PlaceGroup: Equatable {
    let title: String
    let places: [Place]
}

final class Sidebar: NSViewController {
    var onOpen: (String) -> Void = { _ in }
    private let outline = PlainOutlineView()
    private var groups: [PlaceGroup] = []
    private var isSelectingProgrammatically = false

    override func loadView() {
        let column = NSTableColumn(identifier: .init("place"))
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.headerView = nil
        outline.style = .plain
        outline.backgroundColor = Theme.sidebar
        outline.focusRingType = .none
        outline.rowHeight = 26
        outline.intercellSpacing = NSSize(width: 0, height: 2)
        outline.indentationPerLevel = 0
        outline.floatsGroupRows = false
        outline.dataSource = self
        outline.delegate = self
        outline.menuForRow = { [weak self] row in self?.menu(forRow: row) }
        outline.registerForDraggedTypes([.fileURL])
        let scroll = NSScrollView()
        scroll.documentView = outline
        outline.whenScrolled(scroll, call: #selector(PlainOutlineView.refreshHover))
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: 4, left: 0, bottom: 8, right: 0)
        let background = FilledView(Theme.sidebar, line: .maxX)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: background.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: background.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 8),
            scroll.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -9),
        ])
        view = background
    }

    func show(_ newGroups: [PlaceGroup], highlighting folder: String?) {
        if newGroups != groups {
            groups = newGroups
            outline.reloadData()
            outline.expandItem(nil, expandChildren: true)
        }
        highlight(folder)
    }

    func highlight(_ folder: String?) {
        let row = (0..<outline.numberOfRows).first { (outline.item(atRow: $0) as? PlaceBox)?.place.path == folder }
        isSelectingProgrammatically = true
        if let row { outline.selectRowIndexes([row], byExtendingSelection: false) } else { outline.deselectAll(nil) }
        isSelectingProgrammatically = false
    }

    private var boxes: [String: PlaceBox] = [:]
    private var groupBoxes: [String: GroupBox] = [:]

    private func box(_ place: Place) -> PlaceBox {
        let key = place.path + "|" + place.title
        if let existing = boxes[key], existing.place == place { return existing }
        let made = PlaceBox(place)
        boxes[key] = made
        return made
    }

    private func box(_ group: PlaceGroup) -> GroupBox {
        if let existing = groupBoxes[group.title] { existing.group = group; return existing }
        let made = GroupBox(group)
        groupBoxes[group.title] = made
        return made
    }
}

extension Sidebar: NSOutlineViewDataSource, NSOutlineViewDelegate {
    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        (item as? GroupBox)?.group.places.count ?? (item == nil ? groups.count : 0)
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        if let group = item as? GroupBox { return box(group.group.places[index]) }
        return box(groups[index])
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { item is GroupBox }
    func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool { item is GroupBox }
    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool { item is PlaceBox }

    func outlineView(_ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
        guard let shelf = item as? PlaceBox, shelf.place.path == Shelf.folder else { return [] }
        outlineView.setDropItem(shelf, dropChildIndex: NSOutlineViewDropOnItemIndex)
        return .copy
    }

    func outlineView(_ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        Shelf.shared.add(urls.map(\.path))
        return !urls.isEmpty
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        if let group = item as? GroupBox {
            let header = NSTableCellView()
            let label = NSTextField(labelWithAttributedString: Theme.label(group.group.title))
            label.translatesAutoresizingMaskIntoConstraints = false
            header.addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 8),
                label.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -6),
            ])
            return header
        }
        guard let place = (item as? PlaceBox)?.place else { return nil }
        let cell = outlineView.makeView(withIdentifier: PlaceCell.identifier, owner: self) as? PlaceCell ?? PlaceCell()
        cell.show(place)
        return cell
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        item is GroupBox ? 34 : 26
    }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        PlaceRowView()
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        guard !isSelectingProgrammatically, let place = (outline.item(atRow: outline.selectedRow) as? PlaceBox)?.place else { return }
        onOpen(place.path)
    }
}

extension Sidebar {
    private func menu(forRow row: Int) -> NSMenu? {
        guard let place = (outline.item(atRow: row) as? PlaceBox)?.place else { return nil }
        if place.path == Shelf.folder { return FileMenu.shelf() }
        guard FolderListing.item(atPath: place.path)?.isFolder == true else { return nil }
        let menu = NSMenu()
        FileMenu.openElsewhere(place.path).forEach(menu.addItem)
        menu.addItem(.separator())
        menu.addItem(FileMenu.favorite(place.path))
        return menu
    }
}

private final class PlainOutlineView: NSOutlineView {
    @objc func refreshHover() { enumerateAvailableRowViews { row, _ in (row as? PlaceRowView)?.refreshHover() } }

    var menuForRow: (Int) -> NSMenu? = { _ in nil }

    override func menu(for event: NSEvent) -> NSMenu? {
        menuForRow(row(at: convert(event.locationInWindow, from: nil)))
    }

    override func frameOfOutlineCell(atRow row: Int) -> NSRect { .zero }
}

private final class PlaceBox {
    let place: Place
    init(_ place: Place) { self.place = place }
}

private final class GroupBox {
    var group: PlaceGroup
    init(_ group: PlaceGroup) { self.group = group }
}

private final class PlaceCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("place")
    private let mascot = ClaudeMascot(size: 14)

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        let icon = NSImageView(), title = NSTextField(labelWithString: "")
        title.font = Theme.mono(12)
        title.lineBreakMode = .byTruncatingTail
        title.allowsExpansionToolTips = true
        imageView = icon
        textField = title
        NotificationCenter.default.addObserver(self, selector: #selector(applyColors), name: .themeChanged, object: nil)
        for view in [icon, title, mascot] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 18),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            title.centerYAnchor.constraint(equalTo: centerYAnchor),
            mascot.leadingAnchor.constraint(greaterThanOrEqualTo: title.trailingAnchor, constant: 4),
            mascot.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            mascot.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    private var place: Place?

    func show(_ place: Place) {
        self.place = place
        textField?.stringValue = place.title
        mascot.isHidden = !place.isClaudeWorking
        mascot.isWorking = place.isClaudeWorking
        applyColors()
    }

    override var backgroundStyle: NSView.BackgroundStyle { didSet { applyColors() } }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    @objc private func applyColors() {
        let selected = backgroundStyle == .emphasized
        guard let place else { return }
        // A fresh image each time: the image view keeps the first colour it drew, and selected rows would draw a tinted symbol white.
        imageView?.image = NSImage(systemSymbolName: place.symbol, accessibilityDescription: place.title)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .semibold).applying(.init(paletteColors: [selected ? Theme.onPrimary : Theme.primary])))
        textField?.textColor = selected ? Theme.onPrimary : Theme.foreground
    }
}

private final class PlaceRowView: NSTableRowView {
    private var isHovered = false { didSet { if isHovered != oldValue { needsDisplay = true } } }

    override var isEmphasized: Bool { get { true } set {} }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    func refreshHover() { isHovered = isUnderMouse }

    override func drawBackground(in dirtyRect: NSRect) {
        guard isHovered, !isGroupRowStyle else { return }
        Theme.focusOutline.setStroke()
        Theme.box(bounds.insetBy(dx: 0.5, dy: 0.5)).stroke()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        Theme.primary.setFill()
        Theme.box(bounds).fill()
    }
}
