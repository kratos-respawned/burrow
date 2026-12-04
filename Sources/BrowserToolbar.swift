import AppKit

extension NSToolbarItem.Identifier {
    static let sidebar = NSToolbarItem.Identifier("sidebar")
    static let sidebarEdge = NSToolbarItem.Identifier("sidebarEdge")
}

extension BrowserController: NSToolbarDelegate {
    func makeToolbar() -> NSToolbar {
        let toolbar = NSToolbar(identifier: "browser")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.showsBaselineSeparator = false
        searchField.delegate = self
        searchField.placeholderString = "Search"
        searchField.font = Theme.mono(12)
        searchField.focusRingType = .none
        searchField.isBezeled = false
        searchField.drawsBackground = false
        searchField.cell?.isScrollable = true
        searchField.cell?.wraps = false
        clearSearchButton.isHidden = true
        searchTextButton.isHidden = !TextSearch.isAvailable
        searchTextButton.setAccessibilityLabel("Search inside files")
        titleLabel.font = Theme.mono(13, .bold)
        titleLabel.textColor = Theme.foreground
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.allowsExpansionToolTips = true
        titleLabel.setContentCompressionResistancePriority(.init(248), for: .horizontal)
        return toolbar
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.sidebar, .sidebarEdge]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar) + [.space]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        switch identifier {
        case .sidebar:
            return item(identifier, "Sidebar", sidebarButton)
        case .sidebarEdge:
            guard let split = (window?.contentViewController as? NSSplitViewController)?.splitView else { return nil }
            return NSTrackingSeparatorToolbarItem(identifier: identifier, splitView: split, dividerIndex: 0)
        default:
            return nil
        }
    }

    private func item(_ identifier: NSToolbarItem.Identifier, _ label: String, _ view: NSView) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = label
        item.view = view
        item.isBordered = false
        return item
    }

    func makeTopBar() -> TopBar {
        let search = SearchBox(field: searchField, clear: clearSearchButton, scope: [searchTextButton, searchHereButton, searchEverywhereButton])
        let terminal = DevApps.name(of: DevApps.terminal)
        let bar = TopBar(back: backButton, forward: forwardButton, title: titleLabel, search: search, commands: self, extras: [
            (row([listButton, gridButton], spacing: 0), [("View as List", #selector(showAsList(_:))), ("View as Grid", #selector(showAsGrid(_:)))]),
            (appButtons[0], [("Open in \(terminal)", #selector(openInTerminal(_:)))]),
            (appButtons[1], [("Start Claude Here", #selector(startClaude(_:)))]),
            (shelfButtons[0], [("AirDrop Shelf", #selector(airDropShelf(_:)))]),
            (shelfButtons[1], [("Share Shelf by Link", #selector(shareShelf(_:)))]),
            (appButtons[2], [("Preview", #selector(togglePreview(_:)))]),
        ])
        topBar = bar
        return bar
    }

    private func row(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.spacing = spacing
        return stack
    }
}

// Our own bar instead of toolbar items, because the system toolbar overflows into a large chevron and lets the title slide under the sidebar.
final class TopBar: NSView {
    private static let shortestTitle: CGFloat = 90, narrowestSearch: CGFloat = 180
    private let row = NSStackView()
    private let fixedViews: [NSView]
    private let extras: [(view: NSView, commands: [(String, Selector)])]
    private weak var target: AnyObject?
    private lazy var moreButton = FlatButton("", symbol: "ellipsis", target: self, action: #selector(showMore))
    /// Extras that make no sense in the current folder; they stay hidden whatever the width.
    var unavailable: [NSView] = [] { didSet { needsLayout = true } }

    init(back: NSView, forward: NSView, title: NSTextField, search: NSView, commands target: AnyObject, extras: [(NSView, [(String, Selector)])]) {
        fixedViews = [back, forward]
        self.extras = extras
        self.target = target
        super.init(frame: .zero)
        let gap = NSView()
        gap.setContentHuggingPriority(.init(1), for: .horizontal)
        ([back, forward, title, gap] + extras.map(\.0) + [search, moreButton]).forEach(row.addArrangedSubview)
        row.orientation = .horizontal
        row.distribution = .fill
        row.spacing = 6
        row.setCustomSpacing(2, after: back)
        row.setCustomSpacing(10, after: forward)
        row.detachesHiddenViews = true
        moreButton.toolTip = "More"
        let shortestTitle = title.widthAnchor.constraint(greaterThanOrEqualToConstant: Self.shortestTitle)
        shortestTitle.priority = .init(255)
        let narrowestSearch = search.widthAnchor.constraint(greaterThanOrEqualToConstant: Self.narrowestSearch)
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([shortestTitle, narrowestSearch,
            row.leadingAnchor.constraint(equalTo: leadingAnchor), row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.centerYAnchor.constraint(equalTo: centerYAnchor)])
    }

    required init?(coder: NSCoder) { nil }

    // Extras hide from the right by our own width alone, so showing or hiding them can never feed back into the decision.
    override func layout() {
        let spacing = row.spacing
        let fixed = fixedViews.reduce(0) { $0 + $1.fittingSize.width } + 2 + 10 + Self.shortestTitle + spacing * 2 + Self.narrowestSearch
        let available = extras.indices.filter { index in !unavailable.contains { $0 === extras[index].view } }
        let widths = available.map { extras[$0].view.fittingSize.width + spacing }
        var room = bounds.width - fixed
        var shown = available.count
        if widths.reduce(0, +) > room {
            room -= moreButton.fittingSize.width + spacing
            var used: CGFloat = 0
            shown = widths.prefix { used += $0; return used <= room }.count
        }
        let visible = Set(available.prefix(shown))
        for (index, extra) in extras.enumerated() where extra.view.isHidden == visible.contains(index) {
            extra.view.isHidden = !visible.contains(index)
        }
        if moreButton.isHidden != (shown == available.count) { moreButton.isHidden = shown == available.count }
        super.layout()
    }

    @objc private func showMore() {
        let menu = NSMenu()
        for extra in extras where extra.view.isHidden && !unavailable.contains(where: { $0 === extra.view }) {
            for (title, action) in extra.commands {
                menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = target
            }
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: moreButton.bounds.height + 4), in: moreButton)
    }
}

final class SearchBox: NSView {
    init(field: NSTextField, clear: FlatButton, scope: [FlatButton]) {
        super.init(frame: .zero)
        let toggle = NSStackView(views: [clear] + scope)
        toggle.spacing = 0
        let magnifier = NSImageView(image: NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)!
            .withSymbolConfiguration(.init(pointSize: 12, weight: .semibold))!)
        magnifier.contentTintColor = Theme.muted
        for view in [magnifier, field, toggle] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        let preferredWidth = widthAnchor.constraint(equalToConstant: 360)
        preferredWidth.priority = .init(245)
        NSLayoutConstraint.activate([
            preferredWidth,
            widthAnchor.constraint(lessThanOrEqualToConstant: 360),
            heightAnchor.constraint(equalToConstant: 28),
            magnifier.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
            magnifier.centerYAnchor.constraint(equalTo: centerYAnchor),
            field.leadingAnchor.constraint(equalTo: magnifier.trailingAnchor, constant: 4),
            field.trailingAnchor.constraint(equalTo: toggle.leadingAnchor, constant: -4),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
            toggle.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
            toggle.topAnchor.constraint(equalTo: topAnchor, constant: 3),
            toggle.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3),
        ])
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        let box = Theme.box(bounds.insetBy(dx: 0.5, dy: 0.5))
        Theme.background.setFill()
        box.fill()
        Theme.outline.setStroke()
        box.stroke()
    }
}
