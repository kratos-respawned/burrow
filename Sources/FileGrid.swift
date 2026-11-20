import AppKit
import QuickLookThumbnailing

final class FileGrid: FileView {
    private let collection = FileCollectionView()

    override var selectedIndexes: IndexSet { IndexSet(collection.selectionIndexPaths.map(\.item)) }
    override var clickedIndex: Int? { collection.clickedIndex }
    override var keyView: NSView { collection }

    override func loadView() {
        collection.collectionViewLayout = CardGridLayout()
        collection.backgroundColors = [.clear]
        collection.isSelectable = true
        collection.allowsMultipleSelection = true
        collection.dataSource = self
        collection.delegate = self
        collection.register(FileCard.self, forItemWithIdentifier: FileCard.identifier)
        collection.registerForDraggedTypes([.fileURL])
        collection.setDraggingSourceOperationMask(.every, forLocal: false)
        collection.menu = contextMenu()
        collection.onKey = { [weak self] event in self?.handleKey(event) ?? false }
        collection.onDoubleClick = { [weak self] in self?.openSelection() }
        let scroll = NSScrollView()
        scroll.documentView = collection
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.drawsBackground = false
        view = scroll
        collection.whenScrolled(scroll, call: #selector(FileCollectionView.refreshHover))
    }

    override func reloadContent() {
        collection.reloadData()
    }

    override func selectIndexes(_ indexes: IndexSet) {
        let paths = Set(indexes.map { IndexPath(item: $0, section: 0) })
        collection.selectionIndexPaths = paths
        if let first = paths.min() { collection.scrollToItems(at: [first], scrollPosition: .nearestHorizontalEdge) }
        selectionDidChange()
    }

    override func refreshAccessories() {
        collection.reloadItems(at: collection.indexPathsForVisibleItems())
    }

    override func nameField(at index: Int) -> NSTextField? {
        card(at: index)?.name
    }

    override func iconView(at index: Int) -> NSView? {
        card(at: index)?.icon
    }

    private func card(at index: Int) -> FileCard? {
        collection.item(at: IndexPath(item: index, section: 0)) as? FileCard
    }
}

extension FileGrid: NSCollectionViewDataSource, NSCollectionViewDelegate {
    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { items.count }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let card = collectionView.makeItem(withIdentifier: FileCard.identifier, for: indexPath) as! FileCard
        card.show(items[indexPath.item], accessory: accessory(items[indexPath.item]))
        return card
    }

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        selectionDidChange()
    }

    func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) {
        selectionDidChange()
    }

    func collectionView(_ collectionView: NSCollectionView, canDragItemsAt indexPaths: Set<IndexPath>, with event: NSEvent) -> Bool {
        true
    }

    func collectionView(_ collectionView: NSCollectionView, pasteboardWriterForItemAt indexPath: IndexPath) -> NSPasteboardWriting? {
        items[indexPath.item].url as NSURL
    }

    func collectionView(_ collectionView: NSCollectionView, validateDrop draggingInfo: NSDraggingInfo,
                        proposedIndexPath: AutoreleasingUnsafeMutablePointer<NSIndexPath>,
                        dropOperation: UnsafeMutablePointer<NSCollectionView.DropOperation>) -> NSDragOperation {
        if dropOperation.pointee != .on || folderPath(at: proposedIndexPath.pointee.item) == nil {
            proposedIndexPath.pointee = NSIndexPath(forItem: items.count, inSection: 0)
            dropOperation.pointee = .before
        }
        return dragOperation(for: draggingInfo)
    }

    func collectionView(_ collectionView: NSCollectionView, acceptDrop draggingInfo: NSDraggingInfo, indexPath: IndexPath,
                        dropOperation: NSCollectionView.DropOperation) -> Bool {
        drop(draggingInfo, onto: dropOperation == .on ? indexPath.item : nil)
    }
}

// Cards are all one size, so positions are arithmetic and only the visible rows are ever computed.
private final class CardGridLayout: NSCollectionViewLayout {
    private let gap: CGFloat = 14
    private let inset = NSEdgeInsets(top: 16, left: 16, bottom: 20, right: 16)
    private var columns = 1
    private var cardWidth: CGFloat = FileCard.minimumWidth
    private var count = 0
    private var width: CGFloat = 0
    private var visibleHeight: CGFloat = 0
    private var rowHeight: CGFloat { FileCard.height + gap }

    override func prepare() {
        super.prepare()
        guard let collectionView else { return }
        count = collectionView.numberOfSections > 0 ? collectionView.numberOfItems(inSection: 0) : 0
        // The visible width, not the collection view's own, which only follows what this layout reported last time.
        let visible = collectionView.enclosingScrollView?.contentView.bounds ?? collectionView.bounds
        width = visible.width
        visibleHeight = visible.height
        let available = width - inset.left - inset.right
        columns = max(1, Int((available + gap) / (FileCard.minimumWidth + gap)))
        cardWidth = max(FileCard.minimumWidth, ((available - gap * CGFloat(columns - 1)) / CGFloat(columns)).rounded(.down))
    }

    override var collectionViewContentSize: NSSize {
        let rows = (count + columns - 1) / columns
        // At least the visible height, so a drag-select can start in the empty space below the last row.
        return NSSize(width: width, height: max(visibleHeight, inset.top + inset.bottom + CGFloat(rows) * rowHeight - gap))
    }

    override func layoutAttributesForElements(in rect: NSRect) -> [NSCollectionViewLayoutAttributes] {
        let firstRow = max(0, Int((rect.minY - inset.top) / rowHeight)), lastRow = Int((rect.maxY - inset.top) / rowHeight)
        let first = firstRow * columns, last = min(count - 1, (lastRow + 1) * columns - 1)
        guard first <= last else { return [] }
        return (first...last).map { attributes(forItem: $0) }
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> NSCollectionViewLayoutAttributes? {
        indexPath.item < count ? attributes(forItem: indexPath.item) : nil
    }

    override func layoutAttributesForDropTarget(at point: NSPoint) -> NSCollectionViewLayoutAttributes? {
        let column = Int((point.x - inset.left) / (cardWidth + gap)), row = Int((point.y - inset.top) / rowHeight)
        let item = row * columns + column
        if point.x >= inset.left, point.y >= inset.top, column < columns, item < count, attributes(forItem: item).frame.contains(point) {
            return attributes(forItem: item)
        }
        return NSCollectionViewLayoutAttributes(forInterItemGapBefore: IndexPath(item: count, section: 0))
    }

    override func shouldInvalidateLayout(forBoundsChange newBounds: NSRect) -> Bool {
        newBounds.width != width || newBounds.height != visibleHeight
    }

    private func attributes(forItem item: Int) -> NSCollectionViewLayoutAttributes {
        let attributes = NSCollectionViewLayoutAttributes(forItemWith: IndexPath(item: item, section: 0))
        attributes.frame = NSRect(x: inset.left + CGFloat(item % columns) * (cardWidth + gap), y: inset.top + CGFloat(item / columns) * rowHeight,
                                  width: cardWidth, height: FileCard.height)
        return attributes
    }
}

private final class FileCollectionView: NSCollectionView {
    @objc func refreshHover() { visibleItems().forEach { ($0 as? FileCard)?.refreshHover() } }

    var onKey: (NSEvent) -> Bool = { _ in false }
    var onDoubleClick: () -> Void = {}
    private(set) var clickedIndex: Int?

    override func keyDown(with event: NSEvent) {
        if !onKey(event) { super.keyDown(with: event) }
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if event.clickCount == 2, index(at: event) != nil { onDoubleClick() }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        clickedIndex = index(at: event)
        return super.menu(for: event)
    }

    private func index(at event: NSEvent) -> Int? {
        indexPathForItem(at: convert(event.locationInWindow, from: nil))?.item
    }
}

private final class FileCard: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("card")
    static let minimumWidth: CGFloat = 150
    static let height: CGFloat = 136

    private let card = CardView()
    private var path = ""
    private var thumbnail: QLThumbnailGenerator.Request?
    private var showsThumbnail = false

    var icon: NSImageView { card.icon }
    var name: NSTextField { card.name }

    override var isSelected: Bool { didSet { showSelection() } }
    override var highlightState: NSCollectionViewItem.HighlightState { didSet { showSelection() } }

    // A drag-select only highlights items until the mouse goes up, so the card shows that highlight as selection.
    private func showSelection() {
        switch highlightState {
        case .forSelection: card.isSelected = true
        case .forDeselection: card.isSelected = false
        default: card.isSelected = isSelected
        }
    }

    override func loadView() {
        view = card
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        card.clearHover()
        thumbnail.map(QLThumbnailGenerator.shared.cancel)
        thumbnail = nil
    }

    func refreshHover() { card.refreshHover() }

    func show(_ item: FileItem, accessory: NSView?) {
        path = item.path
        showsThumbnail = false
        let shownPath = item.path
        if item.isPlainFolder {
            icon.image = CardView.folderSymbol
            icon.contentTintColor = Theme.primary
        } else {
            icon.contentTintColor = nil
            icon.image = Icons.shared.icon(for: item, size: CardView.iconSize) { [weak self] image in
                if self?.path == shownPath, self?.showsThumbnail == false { self?.icon.image = image }
            }
            thumbnail = Icons.shared.thumbnail(for: item, size: CardView.iconSize) { [weak self] image in
                guard let self, path == shownPath else { return }
                showsThumbnail = true
                icon.image = image
            }
        }
        name.stringValue = item.name
        name.isEditable = false
        card.details.attributedStringValue = Theme.label(item.isFolder ? "Folder" : FileLook.size(of: item) + " • " + FileLook.kind(of: item),
                                                    weight: .regular)
        card.alphaValue = item.isHidden ? 0.6 : 1
        card.accessory = accessory
    }
}

private final class CardView: NSView {
    static let iconSize: CGFloat = 44
    static let folderSymbol = Icons.folderSymbol(pointSize: 36)

    var isSelected = false { didSet { refresh() } }
    var accessory: NSView? {
        didSet {
            oldValue?.removeFromSuperview()
            if let accessory { face.addSubview(accessory) }
            needsLayout = true
        }
    }

    let icon = NSImageView()
    let name = NSTextField(labelWithString: "")
    let details = NSTextField(labelWithString: "")
    private let face = BoxView()
    private let hardShadow = BoxView()
    private let divider = FilledView(Theme.rowLine)
    private var isHovered = false { didSet { if isHovered != oldValue { refresh() } } }
    private let lift: CGFloat = 4
    private let shadowOffset: CGFloat = 6

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: FileCard.minimumWidth, height: FileCard.height))
        wantsLayer = true
        hardShadow.alphaValue = 0
        hardShadow.fill = Theme.cardShadow
        hardShadow.edge = .clear
        addSubview(hardShadow)
        addSubview(face)
        name.font = Theme.mono(12, .bold)
        name.textColor = Theme.foreground
        name.lineBreakMode = .byTruncatingMiddle
        name.allowsExpansionToolTips = true
        name.cell?.isScrollable = false
        details.lineBreakMode = .byTruncatingTail
        details.allowsExpansionToolTips = true
        icon.imageScaling = .scaleProportionallyUpOrDown
        for view in [divider, icon, name, details] { face.addSubview(view) }
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let width = bounds.width - shadowOffset, height = bounds.height - shadowOffset - lift
        face.frame = NSRect(x: 0, y: isRaised ? 0 : lift, width: width, height: height)
        hardShadow.frame = NSRect(x: shadowOffset, y: shadowOffset, width: width, height: height)
        icon.frame = NSRect(x: 12, y: 12, width: Self.iconSize, height: Self.iconSize)
        divider.frame = NSRect(x: 12, y: height - 50, width: width - 24, height: 1)
        name.frame = NSRect(x: 12, y: height - 42, width: width - 24, height: 17)
        details.frame = NSRect(x: 12, y: height - 23, width: width - 24, height: 14)
        if let accessory {
            let size = accessory.fittingSize
            accessory.frame = NSRect(x: width - size.width - 10, y: 12, width: size.width, height: size.height)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    func clearHover() { isHovered = false }
    func refreshHover() { isHovered = isUnderMouse }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    // Selection stays flat with an accent edge, so it never fights with the hover lift.
    private var isRaised: Bool { isHovered && !isSelected }

    private func refresh() {
        let raised = isRaised
        face.fill = isSelected || raised ? Theme.hover : Theme.surface
        face.edge = isSelected ? Theme.primary : raised ? Theme.focusOutline : Theme.outline
        face.edgeWidth = isSelected ? 2 : 1
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            face.animator().setFrameOrigin(NSPoint(x: 0, y: raised ? 0 : lift))
            hardShadow.animator().alphaValue = raised ? 1 : 0
        }
    }
}

private final class BoxView: NSView {
    var fill = Theme.surface { didSet { needsDisplay = true } }
    var edge = Theme.outline { didSet { needsDisplay = true } }
    var edgeWidth: CGFloat = 1 { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let line = Theme.box(bounds.insetBy(dx: edgeWidth / 2, dy: edgeWidth / 2))
        fill.setFill()
        line.fill()
        edge.setStroke()
        line.lineWidth = edgeWidth
        line.stroke()
    }
}
