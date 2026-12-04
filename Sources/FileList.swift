import AppKit

final class FileList: FileView {
    private let table = FileTableView()

    override var selectedIndexes: IndexSet { table.selectedRowIndexes }
    override var clickedIndex: Int? { table.clickedRow >= 0 ? table.clickedRow : nil }
    override var keyView: NSView { table }

    override var showsFolderColumn: Bool {
        didSet { table.tableColumn(withIdentifier: Column.folder)?.isHidden = !showsFolderColumn }
    }

    override var sort: FileSort {
        get { FileSort(descriptor: table.sortDescriptors.first) }
        set { table.sortDescriptors = [newValue.descriptor] }
    }

    override func loadView() {
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.drawsBackground = false
        configureTable()
        view = scroll
        table.whenScrolled(scroll, call: #selector(FileTableView.refreshHover))
    }

    // reloadData() throws away every row view and builds them again; refilling the shown rows keeps them.
    override func reloadContent() {
        table.noteNumberOfRowsChanged()
        var shownRows = IndexSet()
        table.enumerateAvailableRowViews { _, row in if items.indices.contains(row) { shownRows.insert(row) } }
        table.reloadData(forRowIndexes: shownRows, columnIndexes: IndexSet(integersIn: 0..<table.numberOfColumns))
        table.refreshHover()
    }

    override func selectIndexes(_ indexes: IndexSet) {
        table.selectRowIndexes(indexes, byExtendingSelection: false)
        if let first = indexes.first { table.scrollRowToVisible(first) }
    }

    override func refreshAccessories() {
        let visible = table.rows(in: table.visibleRect)
        guard visible.length > 0 else { return }
        table.reloadData(forRowIndexes: IndexSet(integersIn: visible.location..<visible.location + visible.length),
                         columnIndexes: [0])
    }

    override func nameField(at index: Int) -> NSTextField? {
        (table.view(atColumn: 0, row: index, makeIfNecessary: true) as? NameCell)?.textField
    }

    override func iconView(at index: Int) -> NSView? {
        (table.view(atColumn: 0, row: index, makeIfNecessary: false) as? NameCell)?.imageView
    }

    private func configureTable() {
        table.style = .plain
        table.backgroundColor = .clear
        table.gridStyleMask = []
        table.focusRingType = .none
        table.allowsMultipleSelection = true
        table.allowsColumnReordering = true
        table.rowHeight = Config.current.rowHeight
        table.intercellSpacing = NSSize(width: 12, height: 0)
        table.headerView = NSTableHeaderView(frame: NSRect(x: 0, y: 0, width: 0, height: 30))
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        for column in Column.all { table.addTableColumn(Column.make(column.id, title: column.title, width: column.width)) }
        table.autosaveName = "files"
        table.autosaveTableColumns = true
        table.tableColumn(withIdentifier: Column.folder)?.isHidden = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openClicked)
        table.allowsTypeSelect = false
        table.onKey = { [weak self] event in self?.handleKey(event) ?? false }
        table.registerForDraggedTypes([.fileURL])
        table.setDraggingSourceOperationMask(.every, forLocal: false)
        table.draggingDestinationFeedbackStyle = .regular
        table.menu = contextMenu()
    }

    @objc private func openClicked() {
        guard table.clickedRow >= 0 else { return }
        openSelection()
    }
}

extension FileList: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        tableView.makeView(withIdentifier: FileRowView.identifier, owner: self) as? FileRowView ?? FileRowView()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let column = tableColumn?.identifier else { return nil }
        let item = items[row]
        if column == Column.name {
            let cell = tableView.makeView(withIdentifier: column, owner: self) as? NameCell ?? NameCell(identifier: column)
            let path = item.path
            let icon = item.isPlainFolder ? NameCell.folderSymbol : Icons.shared.icon(for: item) { [weak cell] icon in
                if cell?.path == path { cell?.imageView?.image = icon }
            }
            cell.show(item, icon: icon, accessory: accessory(item))
            return cell
        }
        let cell = tableView.makeView(withIdentifier: column, owner: self) as? DetailCell ?? DetailCell(identifier: column)
        switch column {
        case Column.modified: cell.show(FileLook.date(item.modified))
        case Column.size: cell.show(FileLook.size(of: item), alignment: .right)
        case Column.kind: cell.show(FileLook.kind(of: item))
        default: cell.show(FileLook.shortPath(item.parentPath), uppercased: false)
        }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        selectionDidChange()
    }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        delegate?.fileList(sortChanged: sort)
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        items[row].url as NSURL
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        if operation != .on || folderPath(at: row) == nil { tableView.setDropRow(-1, dropOperation: .on) }
        return dragOperation(for: info)
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
                   dropOperation operation: NSTableView.DropOperation) -> Bool {
        drop(info, onto: operation == .on ? row : nil)
    }
}

private enum Column {
    static let name = NSUserInterfaceItemIdentifier("name")
    static let modified = NSUserInterfaceItemIdentifier("modified")
    static let size = NSUserInterfaceItemIdentifier("size")
    static let kind = NSUserInterfaceItemIdentifier("kind")
    static let folder = NSUserInterfaceItemIdentifier("folder")

    static let all: [(id: NSUserInterfaceItemIdentifier, title: String, width: CGFloat)] = [
        (name, "Name", 360), (modified, "Modified", 190), (size, "Size", 80), (kind, "Kind", 130), (folder, "Folder", 260),
    ]
}

extension Column {
    static func make(_ id: NSUserInterfaceItemIdentifier, title: String, width: CGFloat) -> NSTableColumn {
        let column = NSTableColumn(identifier: id)
        column.headerCell = FlatHeaderCell(key: id.rawValue)
        column.title = title
        column.width = width
        column.minWidth = 60
        column.sortDescriptorPrototype = NSSortDescriptor(key: id.rawValue, ascending: id != Column.modified)
        if id == Column.size { column.headerCell.alignment = .right }
        return column
    }
}

private extension FileSort {
    init(descriptor: NSSortDescriptor?) {
        self.init()
        key = descriptor.flatMap { Key(rawValue: $0.key ?? "") } ?? .name
        ascending = descriptor?.ascending ?? true
    }

    var descriptor: NSSortDescriptor { NSSortDescriptor(key: key.rawValue, ascending: ascending) }
}

final class FileTableView: NSTableView {
    @objc func refreshHover() { enumerateAvailableRowViews { row, _ in (row as? FileRowView)?.refreshHover() } }

    var onKey: (NSEvent) -> Bool = { _ in false }

    override func keyDown(with event: NSEvent) {
        if !onKey(event) { super.keyDown(with: event) }
    }
}

final class NameCell: NSTableCellView {
    private(set) var path = ""
    static let folderSymbol = Icons.folderSymbol(pointSize: 13)
    private let accessorySlot = NSStackView()

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        let icon = NSImageView()
        let name = NSTextField(labelWithString: "")
        name.font = Theme.mono(12)
        name.textColor = Theme.foreground
        name.lineBreakMode = .byTruncatingMiddle
        name.allowsExpansionToolTips = true
        name.cell?.isScrollable = false
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        imageView = icon
        textField = name
        for view in [icon, name, accessorySlot] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 18),
            icon.heightAnchor.constraint(equalToConstant: 18),
            name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            name.centerYAnchor.constraint(equalTo: centerYAnchor),
            accessorySlot.leadingAnchor.constraint(greaterThanOrEqualTo: name.trailingAnchor, constant: 6),
            accessorySlot.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            accessorySlot.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func show(_ item: FileItem, icon: NSImage, accessory: NSView?) {
        path = item.path
        imageView?.image = icon
        imageView?.contentTintColor = item.isPlainFolder ? Theme.primary : nil
        imageView?.alphaValue = item.isHidden ? 0.5 : 1
        textField?.alphaValue = item.isHidden ? 0.6 : 1
        textField?.stringValue = item.name
        textField?.isEditable = false
        accessorySlot.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if let accessory { accessorySlot.addArrangedSubview(accessory) }
    }
}

final class DetailCell: NSTableCellView {
    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        let label = NSTextField(labelWithString: "")
        label.lineBreakMode = .byTruncatingTail
        label.allowsExpansionToolTips = true
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        textField = label
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func show(_ text: String, alignment: NSTextAlignment = .left, uppercased: Bool = true) {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = .byTruncatingTail
        textField?.attributedStringValue = NSAttributedString(string: uppercased ? text.uppercased() : text, attributes: [
            .font: Theme.mono(10), .foregroundColor: Theme.muted, .kern: uppercased ? 0.6 : 0, .paragraphStyle: style,
        ])
    }
}

final class FileRowView: NSTableRowView {
    static let identifier = NSUserInterfaceItemIdentifier("file-row")
    private var isHovered = false { didSet { if isHovered != oldValue { needsDisplay = true } } }

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
    }

    required init?(coder: NSCoder) { nil }

    override var isEmphasized: Bool { get { false } set {} }
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    func refreshHover() { isHovered = isUnderMouse }

    override func prepareForReuse() {
        super.prepareForReuse()
        isHovered = false
    }

    override func drawBackground(in dirtyRect: NSRect) {
        if isHovered {
            Theme.hover.withAlphaComponent(0.7).setFill()
            Theme.box(bounds.insetBy(dx: 0.5, dy: 0.5)).fill()
        }
        Theme.rowLine.setFill()
        NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        let box = Theme.box(bounds.insetBy(dx: 0.5, dy: 0.5))
        Theme.hover.withAlphaComponent(0.7).setFill()
        box.fill()
        Theme.focusOutline.setStroke()
        box.stroke()
    }
}

final class FlatHeaderCell: NSTableHeaderCell {
    private let key: String

    init(key: String) {
        self.key = key
        super.init(textCell: "")
    }

    required init(coder: NSCoder) { fatalError() }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        Theme.background.setFill()
        cellFrame.fill()
        Theme.border.setFill()
        NSRect(x: cellFrame.minX, y: cellFrame.maxY - 1, width: cellFrame.width, height: 1).fill()
        let sort = (controlView as? NSTableHeaderView)?.tableView?.sortDescriptors.first
        let isSorted = sort?.key == key
        let arrow = isSorted ? (sort?.ascending == true ? " ↑" : " ↓") : ""
        let text = Theme.label(stringValue + arrow, color: isSorted ? Theme.foreground : Theme.muted)
        let size = text.size()
        let x = alignment == .right ? cellFrame.maxX - size.width - 10 : cellFrame.minX + 4
        text.draw(at: NSPoint(x: x, y: cellFrame.midY - size.height / 2))
    }
}
