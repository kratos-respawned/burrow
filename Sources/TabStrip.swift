import AppKit

final class TabStrip: FilledView {
    var onNewTab: () -> Void = {}
    var onSelect: (Int) -> Void = { _ in }
    var onClose: (Int) -> Void = { _ in }
    var onMove: (Int, Int) -> Void = { _, _ in }
    var onDetach: (Int, NSPoint) -> Void = { _, _ in }
    private let tabs = NSStackView()
    private lazy var newTab = FlatButton("", symbol: "plus", target: self, action: #selector(newTabClicked))

    init() {
        super.init(Theme.sidebar, line: .minY)
        tabs.orientation = .horizontal
        tabs.distribution = .fillEqually
        tabs.spacing = 4
        let row = NSStackView()
        row.setViews([tabs, newTab], in: .leading)
        row.orientation = .horizontal
        row.spacing = 6
        row.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor),
            row.trailingAnchor.constraint(equalTo: trailingAnchor),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: 36),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func show(_ titles: [String], current: Int) {
        isHidden = titles.count < 2
        tabs.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (index, title) in titles.enumerated() {
            let tab = TabButton(title: title, isCurrent: index == current)
            tab.onPress = { [weak self] event in self?.drag(index, from: event) }
            tab.onClose = { [weak self] in self?.onClose(index) }
            tabs.addArrangedSubview(tab)
        }
    }

    @objc private func newTabClicked() { onNewTab() }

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
        title.alignment = .center
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        close.isHidden = !isCurrent
        for view in [title, close] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 26),
            widthAnchor.constraint(greaterThanOrEqualToConstant: 80),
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
        width.priority = .init(700)
        return width
    }()

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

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
