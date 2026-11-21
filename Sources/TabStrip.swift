import AppKit

final class TabStrip: FilledView {
    var onNewTab: () -> Void = {}
    var onSelect: (Int) -> Void = { _ in }
    var onClose: (Int) -> Void = { _ in }
    var onMove: (Int, Int) -> Void = { _, _ in }
    var onDetach: (Int, NSPoint) -> Void = { _, _ in }
    private let tabs = NSStackView()
    private let scroll = SidewaysScrollView()
    private lazy var height = heightAnchor.constraint(equalToConstant: 0)
    private lazy var newTab = FlatButton("", symbol: "plus", target: self, action: #selector(newTabClicked))

    init() {
        super.init(Theme.sidebar, line: .minY)
        tabs.orientation = .horizontal
        tabs.distribution = .fillEqually
        tabs.spacing = 4
        scroll.documentView = tabs
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        scroll.verticalScrollElasticity = .none
        whenScrolled(scroll, call: #selector(refreshHover))
        for view in [tabs, scroll, newTab] as [NSView] { view.translatesAutoresizingMaskIntoConstraints = false }
        [scroll, newTab].forEach(addSubview)
        // Tabs hug their content, shrink to fit the strip, and only past their floor overflow into scrolling.
        let fitsStrip = tabs.widthAnchor.constraint(lessThanOrEqualTo: scroll.widthAnchor)
        fitsStrip.priority = .init(495)
        let hugsTabs = scroll.widthAnchor.constraint(equalTo: tabs.widthAnchor)
        hugsTabs.priority = .init(480)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1),
            tabs.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            tabs.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            tabs.heightAnchor.constraint(equalTo: scroll.contentView.heightAnchor),
            fitsStrip, hugsTabs,
            newTab.leadingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: 6),
            newTab.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8),
            newTab.centerYAnchor.constraint(equalTo: centerYAnchor),
            height,
        ])
    }

    required init?(coder: NSCoder) { nil }

    // A single tab collapses the strip rather than hiding it, because a hidden stack view comes back without its full width.
    func show(_ titles: [String], current: Int) {
        height.constant = titles.count < 2 ? 0 : 36
        scroll.isHidden = titles.count < 2
        newTab.isHidden = titles.count < 2
        tabs.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (index, title) in titles.enumerated() {
            let tab = TabButton(title: title, isCurrent: index == current)
            tab.onPress = { [weak self] event in self?.drag(index, from: event) }
            tab.onClose = { [weak self] in self?.onClose(index) }
            tabs.addArrangedSubview(tab)
        }
        layoutSubtreeIfNeeded()
        if tabs.arrangedSubviews.indices.contains(current) { tabs.arrangedSubviews[current].scrollToVisible(tabs.arrangedSubviews[current].bounds) }
    }

    @objc private func newTabClicked() { onNewTab() }
    @objc private func refreshHover() { tabs.arrangedSubviews.forEach { ($0 as? TabButton)?.refreshHover() } }

    private func drag(_ index: Int, from press: NSEvent) {
        guard let window else { return }
        onSelect(index)
        let start = press.locationInWindow
        var current = index, isDragging = false, isPulledOut = false
        window.trackEvents(matching: [.leftMouseDragged, .leftMouseUp], timeout: .infinity, mode: .eventTracking) { event, stop in
            guard let event else { return }
            let point = event.locationInWindow
            if event.type == .leftMouseUp {
                stop.pointee = true
                if isPulledOut { onDetach(current, window.convertPoint(toScreen: point)) }
                return
            }
            if !isDragging && hypot(point.x - start.x, point.y - start.y) < 4 { return }
            isDragging = true
            isPulledOut = abs(convert(point, from: nil).y - bounds.midY) > 40
            guard !isPulledOut else { return }
            let target = tabIndex(at: tabs.convert(point, from: nil).x)
            guard target != current else { return }
            onMove(current, target)
            current = target
            layoutSubtreeIfNeeded()
        }
    }

    private func tabIndex(at x: CGFloat) -> Int {
        let frames = tabs.arrangedSubviews.map(\.frame)
        return frames.firstIndex { x < $0.maxX } ?? frames.count - 1
    }
}

private final class SidewaysScrollView: NSScrollView {
    // A plain mouse wheel only scrolls vertically, so the tab row turns it sideways.
    override func scrollWheel(with event: NSEvent) {
        guard abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) else { return super.scrollWheel(with: event) }
        let overflow = max(0, (documentView?.frame.width ?? 0) - contentView.bounds.width)
        contentView.scroll(to: NSPoint(x: min(overflow, max(0, contentView.bounds.minX - event.scrollingDeltaY)), y: 0))
        reflectScrolledClipView(contentView)
    }
}

private final class TabButton: NSView {
    var onPress: (NSEvent) -> Void = { _ in }
    var onClose: () -> Void = {}
    private let isCurrent: Bool
    private let title = NSTextField(labelWithString: "")
    private lazy var close = FlatButton("", symbol: "xmark", target: self, action: #selector(closeTab))
    private var isHovered = false { didSet { needsDisplay = true; close.isHidden = !isHovered && !isCurrent } }

    init(title text: String, isCurrent: Bool) {
        self.isCurrent = isCurrent
        super.init(frame: .zero)
        title.attributedStringValue = Theme.label(text, size: 11, weight: isCurrent ? .bold : .regular,
                                                  color: isCurrent ? Theme.foreground : Theme.muted)
        title.maximumNumberOfLines = 1
        title.lineBreakMode = .byTruncatingTail
        title.allowsExpansionToolTips = true
        title.alignment = .center
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        close.isHidden = !isCurrent
        for view in [title, close] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 26),
            widthAnchor.constraint(greaterThanOrEqualToConstant: 110),
            preferredWidth,
            title.centerYAnchor.constraint(equalTo: centerYAnchor),
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            title.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
            close.centerYAnchor.constraint(equalTo: centerYAnchor),
            close.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
            close.heightAnchor.constraint(equalToConstant: 20),
        ])
    }

    required init?(coder: NSCoder) { nil }

    private lazy var preferredWidth: NSLayoutConstraint = {
        let width = widthAnchor.constraint(equalToConstant: 180)
        width.priority = .init(490)
        return width
    }()

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    func refreshHover() {
        isHovered = isUnderMouse
        close.refreshHover()
    }

    override func mouseDown(with event: NSEvent) {
        onPress(event)
    }

    override func draw(_ dirtyRect: NSRect) {
        let box = Theme.box(bounds.insetBy(dx: 0.5, dy: 0.5))
        if isCurrent {
            Theme.background.setFill()
            box.fill()
            Theme.outline.setStroke()
            box.stroke()
            Theme.primary.setFill()
            NSRect(x: 0, y: bounds.maxY - 3, width: bounds.width, height: 3).fill()
        } else if isHovered {
            Theme.border.setStroke()
            box.stroke()
        }
    }

    @objc private func closeTab() {
        onClose()
    }
}
