import AppKit

extension NSToolbarItem.Identifier {
    static let sidebar = NSToolbarItem.Identifier("sidebar")
    static let sidebarEdge = NSToolbarItem.Identifier("sidebarEdge")
    static let navigation = NSToolbarItem.Identifier("navigation")
    static let location = NSToolbarItem.Identifier("location")
    static let actions = NSToolbarItem.Identifier("actions")
    static let search = NSToolbarItem.Identifier("search")
}

extension BrowserController: NSToolbarDelegate {
    func makeToolbar() -> NSToolbar {
        let toolbar = NSToolbar(identifier: "browser")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.showsBaselineSeparator = false
        searchField.delegate = self
        searchField.placeholderString = "Search files"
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
        return toolbar
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.sidebar, .sidebarEdge, .navigation, .location, .flexibleSpace, .actions, .search]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar) + [.space]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        switch identifier {
        case .sidebar:
            return item(identifier, "Sidebar", FlatButton("", symbol: "sidebar.left", target: self, action: #selector(toggleSidebarPane(_:))))
        case .sidebarEdge:
            guard let split = (window?.contentViewController as? NSSplitViewController)?.splitView else { return nil }
            return NSTrackingSeparatorToolbarItem(identifier: identifier, splitView: split, dividerIndex: 0)
        case .navigation:
            return item(identifier, "Back/Forward", row([backButton, forwardButton], spacing: 2))
        case .location:
            return item(identifier, "Folder", titleLabel)
        case .actions:
            let buttons = [
                FlatButton(DevApps.name(of: DevApps.terminal), symbol: "terminal", target: self, action: #selector(openInTerminal(_:))),
                FlatButton("Claude", symbol: "sparkle", target: self, action: #selector(startClaude(_:))),
                FlatButton("Preview", symbol: "sidebar.right", target: self, action: #selector(togglePreview(_:))),
            ]
            let layout = row([listButton, gridButton], spacing: 0)
            return item(identifier, "Actions", row([layout] + buttons, spacing: 6))
        case .search:
            return item(identifier, "Search", SearchBox(field: searchField, clear: clearSearchButton,
                                                       scope: [searchTextButton, searchHereButton, searchEverywhereButton]))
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

    private func row(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.spacing = spacing
        return stack
    }
}

private final class SearchBox: NSView {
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
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 360),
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
