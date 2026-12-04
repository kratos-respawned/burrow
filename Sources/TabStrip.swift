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
    private var shown: (folders: [String], current: Int) = ([], 0)
    private let leadingFade = EdgeFade(darkensTowardsLeading: true)
    private let trailingFade = EdgeFade(darkensTowardsLeading: false)

    init() {
        super.init(Theme.sidebar, line: .minY)
        tabs.orientation = .horizontal
        tabs.distribution = .fillEqually
        tabs.spacing = 4
        scroll.documentView = tabs
        scroll.drawsBackground = false
        scroll.hasHorizontalScroller = false
        scroll.verticalScrollElasticity = .none
        scroll.horizontalLineScroll = 40
        whenScrolled(scroll, call: #selector(scrolled))
        for view in [tabs, scroll, newTab, leadingFade, trailingFade] as [NSView] { view.translatesAutoresizingMaskIntoConstraints = false }
        [scroll, newTab, leadingFade, trailingFade].forEach(addSubview)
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
            leadingFade.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            trailingFade.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            height,
        ])
        for fade in [leadingFade, trailingFade] {
            NSLayoutConstraint.activate([
                fade.topAnchor.constraint(equalTo: scroll.topAnchor),
                fade.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
                fade.widthAnchor.constraint(equalToConstant: 28),
            ])
        }
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        showFades()
    }

    // A single tab collapses the strip rather than hiding it, because a hidden stack view comes back without its full width.
    func show(_ folders: [String], current: Int) {
        shown = (folders, current)
        height.constant = folders.count < 2 ? 0 : 36
        scroll.isHidden = folders.count < 2
        newTab.isHidden = folders.count < 2
        tabs.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let names = folders.map(Self.name)
        for (index, folder) in folders.enumerated() {
            // Worktrees of one repo share a name, so those tabs also say which folder they sit in.
            let isShared = names.filter { $0 == names[index] }.count > 1
            let title = isShared ? Self.name(of: (folder as NSString).deletingLastPathComponent) + "/" + names[index] : names[index]
            let tab = TabButton(title: title, path: folder, isCurrent: index == current)
            tab.onPress = { [weak self] event in self?.drag(index, from: event) }
            tab.onClose = { [weak self] in self?.onClose(index) }
            tabs.addArrangedSubview(tab)
        }
        layoutSubtreeIfNeeded()
        if tabs.arrangedSubviews.indices.contains(current) { tabs.arrangedSubviews[current].scrollToVisible(tabs.arrangedSubviews[current].bounds) }
        showFades()
    }

    private static func name(of folder: String) -> String {
        folder == "/" ? "Macintosh HD" : FileManager.default.displayName(atPath: folder)
    }

    private func showFades() {
        let visible = scroll.contentView.bounds
        leadingFade.isHidden = scroll.isHidden || visible.minX < 1
        trailingFade.isHidden = scroll.isHidden || visible.maxX > tabs.frame.width - 1
    }

    @objc private func newTabClicked() { onNewTab() }

    @objc private func scrolled() {
        tabs.arrangedSubviews.forEach { ($0 as? TabButton)?.refreshHover() }
        showFades()
    }

    // A press picks the tab; dragging lifts it under the pointer and the others slide aside, pulling it down tears it into a window.
    private func drag(_ index: Int, from press: NSEvent) {
        guard let window else { return }
        onSelect(index)
        let start = press.locationInWindow
        var pointer = start
        var lift: Lift?
        // Periodic events keep the strip scrolling while a tab is held still against its edge.
        window.trackEvents(matching: [.leftMouseDragged, .leftMouseUp, .periodic], timeout: .infinity, mode: .eventTracking) { event, stop in
            guard let event else { return }
            if event.type != .periodic { pointer = event.locationInWindow }
            if event.type == .leftMouseUp {
                stop.pointee = true
                guard let lift else { return }
                NSEvent.stopPeriodicEvents()
                return drop(lift, at: window.convertPoint(toScreen: pointer))
            }
            if lift == nil {
                guard hypot(pointer.x - start.x, pointer.y - start.y) >= 4 else { return }
                lift = self.lift(index, grabbedAt: convert(start, from: nil).x)
                if lift != nil { NSEvent.startPeriodicEvents(afterDelay: 0.1, withPeriod: 1.0 / 60) }
            }
            if let lift { follow(lift, to: convert(pointer, from: nil)) }
        }
    }

    private func lift(_ index: Int, grabbedAt x: CGFloat) -> Lift? {
        guard tabs.arrangedSubviews.indices.contains(index) else { return nil }
        let tab = tabs.arrangedSubviews[index]
        let frame = convert(tab.frame, from: tabs)
        let lift = Lift(tab: tab, from: index, grab: x - frame.minX)
        tabs.insertArrangedSubview(lift.gap, at: index)
        tabs.removeArrangedSubview(tab)
        tab.translatesAutoresizingMaskIntoConstraints = true
        addSubview(tab)
        tab.frame = frame
        return lift
    }

    private func follow(_ lift: Lift, to point: NSPoint) {
        lift.isPulledOut = abs(point.y - bounds.midY) > 40
        lift.tab.alphaValue = lift.isPulledOut ? 0.5 : 1
        lift.tab.frame.origin.x = min(max(point.x - lift.grab, scroll.frame.minX), scroll.frame.maxX - lift.tab.frame.width)
        if lift.tab.frame.minX <= scroll.frame.minX { scroll.scroll(by: -8) }
        if lift.tab.frame.maxX >= scroll.frame.maxX { scroll.scroll(by: 8) }
        let slot = slot(for: tabs.convert(lift.tab.frame, from: self), from: lift.slot)
        guard slot != lift.slot else { return }
        lift.slot = slot
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            context.allowsImplicitAnimation = true
            tabs.removeArrangedSubview(lift.gap)
            tabs.insertArrangedSubview(lift.gap, at: slot)
            tabs.layoutSubtreeIfNeeded()
        }
    }

    private func drop(_ lift: Lift, at screenPoint: NSPoint) {
        guard !lift.isPulledOut else {
            lift.tab.removeFromSuperview()
            return onDetach(lift.from, screenPoint)
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.15
            lift.tab.animator().frame = convert(lift.gap.frame, from: tabs)
        }, completionHandler: { [self] in
            lift.tab.removeFromSuperview()
            if lift.slot == lift.from { show(shown.folders, current: shown.current) } else { onMove(lift.from, lift.slot) }
        })
    }

    // The dragged tab trades places with a neighbour once it covers half of it, as in Rook and Chrome.
    private func slot(for dragged: NSRect, from slot: Int) -> Int {
        let frames = tabs.arrangedSubviews.map(\.frame)
        var slot = slot
        while slot > 0, dragged.minX < frames[slot - 1].midX { slot -= 1 }
        while slot < frames.count - 1, dragged.maxX > frames[slot + 1].midX { slot += 1 }
        return slot
    }
}

private final class Lift {
    let tab: NSView
    let gap = NSView()
    let from: Int
    let grab: CGFloat
    var slot: Int
    var isPulledOut = false

    init(tab: NSView, from: Int, grab: CGFloat) {
        self.tab = tab
        self.from = from
        self.grab = grab
        slot = from
    }
}

private final class SidewaysScrollView: NSScrollView {
    // A plain mouse wheel only scrolls vertically, so the tab row turns it sideways.
    override func scrollWheel(with event: NSEvent) {
        guard abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) else { return super.scrollWheel(with: event) }
        scroll(by: -event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : horizontalLineScroll))
    }

    func scroll(by distance: CGFloat) {
        let overflow = max(0, (documentView?.frame.width ?? 0) - contentView.bounds.width)
        contentView.scroll(to: NSPoint(x: min(overflow, max(0, contentView.bounds.minX + distance)), y: 0))
        reflectScrolledClipView(contentView)
    }
}

private final class EdgeFade: NSView {
    private let darkensTowardsLeading: Bool

    init(darkensTowardsLeading: Bool) {
        self.darkensTowardsLeading = darkensTowardsLeading
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSGradient(starting: Theme.sidebar.withAlphaComponent(0), ending: Theme.sidebar)?.draw(in: bounds, angle: darkensTowardsLeading ? 180 : 0)
    }
}

private final class TabButton: NSView {
    var onPress: (NSEvent) -> Void = { _ in }
    var onClose: () -> Void = {}
    private let isCurrent: Bool
    private let title = NSTextField(labelWithString: "")
    private lazy var close = FlatButton("", symbol: "xmark", target: self, action: #selector(closeTab))
    private lazy var titleToEdge = title.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10)
    private lazy var titleToClose = title.trailingAnchor.constraint(equalTo: close.leadingAnchor, constant: -2)
    private var isHovered = false { didSet { needsDisplay = true; showClose(isHovered || isCurrent) } }

    init(title text: String, path: String, isCurrent: Bool) {
        self.isCurrent = isCurrent
        super.init(frame: .zero)
        let label = NSMutableAttributedString(attributedString: Theme.label(text, size: 11, weight: isCurrent ? .bold : .regular,
                                                                            color: isCurrent ? Theme.foreground : Theme.muted))
        // The middle goes first, so names that share a start, like ticket branches, keep the ends that tell them apart.
        let middle = NSMutableParagraphStyle()
        middle.lineBreakMode = .byTruncatingMiddle
        label.addAttribute(.paragraphStyle, value: middle, range: NSRange(location: 0, length: label.length))
        title.attributedStringValue = label
        title.maximumNumberOfLines = 1
        title.lineBreakMode = .byTruncatingMiddle
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        toolTip = (path as NSString).abbreviatingWithTildeInPath
        title.toolTip = toolTip
        for view in [title, close] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 26),
            widthAnchor.constraint(greaterThanOrEqualToConstant: 110),
            preferredWidth,
            title.centerYAnchor.constraint(equalTo: centerYAnchor),
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            close.centerYAnchor.constraint(equalTo: centerYAnchor),
            close.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
            close.heightAnchor.constraint(equalToConstant: 20),
        ])
        showClose(isCurrent)
    }

    private func showClose(_ shows: Bool) {
        close.isHidden = !shows
        NSLayoutConstraint.deactivate([shows ? titleToEdge : titleToClose])
        NSLayoutConstraint.activate([shows ? titleToClose : titleToEdge])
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
