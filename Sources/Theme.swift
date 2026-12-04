import AppKit

enum Theme {
    static let background = color(\.background)
    static let surface = color(\.surface)
    static let foreground = color(\.text)
    static let muted = color(\.muted)
    static let sidebar = color(\.sidebar)
    static let footer = color(\.sidebar)
    static let border = color(\.border)
    static let rowLine = color(\.rowLine)
    static let hover = color(\.hover)
    static let outline = color(\.outline)
    static let focusOutline = color(\.focus)
    static let cardShadow = color(\.shadow)
    static let primary = color(\.accent)
    static let online = NSColor(hex: "#00C950")!
    static let onPrimary = color(\.onAccent)

    static func mono(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        let family = Themes.current.font ?? Config.current.font
        if family == "System" { return .systemFont(ofSize: size, weight: weight) }
        guard family != "System Mono", let chosen = NSFont(name: family, size: size) else { return .monospacedSystemFont(ofSize: size, weight: weight) }
        return weight >= .semibold ? NSFontManager.shared.convert(chosen, toHaveTrait: .boldFontMask) : chosen
    }

    static func box(_ rect: NSRect) -> NSBezierPath {
        let radius = min(CGFloat(Themes.current.radius ?? 0), rect.height / 2)
        return NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    }

    static func label(_ text: String, size: CGFloat = 10, weight: NSFont.Weight = .bold, color: NSColor = muted) -> NSAttributedString {
        // Letters whose capital is two letters, like ß, stay as they are, so a name never changes spelling.
        let capitals = String(text.map { letter -> Character in
            let capital = letter.uppercased()
            return capital.count == 1 ? Character(capital) : letter
        })
        return NSAttributedString(string: capitals, attributes: [.font: mono(size, weight), .foregroundColor: color, .kern: 0.8,
                                                                 .paragraphStyle: singleLine])
    }

    private static let singleLine: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return style
    }()

    private static func color(_ pick: KeyPath<ThemeColors, NSColor>) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return (isDark ? Themes.darkColors : Themes.lightColors)[keyPath: pick]
        }
    }
}

extension NSView {
    var isUnderMouse: Bool {
        guard let window else { return false }
        return bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    // Rows scrolling under a still pointer never get their exit events, so hover views re-check on every scroll.
    func whenScrolled(_ scroll: NSScrollView, call action: Selector) {
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: action, name: NSView.boundsDidChangeNotification, object: scroll.contentView)
    }
}

final class FlatButton: NSButton {
    var isActive = false { didSet { needsDisplay = true } }
    var caption = "" { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    var isCompact = false { didSet { if isCompact != oldValue { invalidateIntrinsicContentSize(); needsDisplay = true } } }
    private var shownCaption: String { isCompact ? "" : caption }
    private var symbol: NSImage?
    private var isHovered = false { didSet { needsDisplay = true } }
    private let padding: CGFloat = 8, gap: CGFloat = 6

    override var isEnabled: Bool { didSet { needsDisplay = true } }

    convenience init(_ caption: String, symbol name: String? = nil, target: AnyObject?, action: Selector) {
        self.init(frame: .zero)
        self.caption = caption
        self.target = target
        self.action = action
        isBordered = false
        title = ""
        toolTip = caption.isEmpty ? name.map { $0.components(separatedBy: ".").first ?? $0 } : caption
        symbol = name.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: caption) }?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))
        setAccessibilityLabel(caption.isEmpty ? toolTip : caption)
        refusesFirstResponder = true
        focusRingType = .none
        setContentHuggingPriority(.required, for: .horizontal)
    }

    override var intrinsicContentSize: NSSize {
        let text = shownCaption.isEmpty ? 0 : label.size().width
        let icon = symbol?.size.width ?? 0
        return NSSize(width: padding * 2 + icon + text + (icon > 0 && text > 0 ? gap : 0), height: 26)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    func refreshHover() { isHovered = isUnderMouse }

    override func draw(_ dirtyRect: NSRect) {
        let box = bounds.insetBy(dx: 0.5, dy: 0.5)
        if isActive {
            Theme.primary.setFill()
            Theme.box(box).fill()
        } else if isHovered && isEnabled {
            Theme.focusOutline.setStroke()
            Theme.box(box).stroke()
        }
        var x = (bounds.width - intrinsicContentSize.width) / 2 + padding
        if let symbol {
            let tinted = symbol.tinted(color)
            tinted.draw(in: NSRect(x: x, y: (bounds.height - symbol.size.height) / 2, width: symbol.size.width, height: symbol.size.height))
            x += symbol.size.width + gap
        }
        guard !shownCaption.isEmpty else { return }
        let text = label
        text.draw(at: NSPoint(x: x, y: (bounds.height - text.size().height) / 2))
    }

    private var color: NSColor { isActive ? Theme.onPrimary : isEnabled ? Theme.foreground : Theme.muted.withAlphaComponent(0.5) }
    private var label: NSAttributedString { Theme.label(shownCaption, color: color) }
}

private extension NSImage {
    func tinted(_ color: NSColor) -> NSImage {
        NSImage(size: size, flipped: false) { rect in
            self.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
    }
}

class FilledView: NSView {
    var fill: NSColor { didSet { needsDisplay = true } }
    var edges: NSRectEdge?

    init(_ fill: NSColor, line edge: NSRectEdge? = nil) {
        self.fill = fill
        edges = edge
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        fill.setFill()
        bounds.fill()
        guard let edges else { return }
        Theme.border.setFill()
        switch edges {
        case .minY: NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
        case .maxY: NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1).fill()
        case .maxX: NSRect(x: bounds.width - 1, y: 0, width: 1, height: bounds.height).fill()
        default: NSRect(x: 0, y: 0, width: 1, height: bounds.height).fill()
        }
    }
}
