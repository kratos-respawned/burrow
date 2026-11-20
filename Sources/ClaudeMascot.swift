import AppKit

final class ClaudeMascot: NSView {
    var isWorking = false {
        didSet { if isWorking != oldValue { updateAnimation() } }
    }
    private let height: CGFloat

    init(size: CGFloat) {
        height = size
        super.init(frame: NSRect(x: 0, y: 0, width: size * Pixels.aspect, height: size))
        wantsLayer = true
        layer?.magnificationFilter = .nearest
        layer?.contentsGravity = .resizeAspect
        layer?.contents = Pixels.frames[0]
        setContentHuggingPriority(.required, for: .horizontal)
        toolTip = "Claude is working here"
    }

    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize { NSSize(width: height * Pixels.aspect, height: height) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateAnimation()
    }

    // Core Animation swaps the frames in the render server, so a working mascot costs the main thread nothing.
    private func updateAnimation() {
        guard let layer else { return }
        layer.removeAllAnimations()
        guard isWorking, window != nil else { return }
        let walk = CAKeyframeAnimation(keyPath: "contents")
        walk.values = Pixels.frames
        walk.calculationMode = .discrete
        walk.duration = 0.9
        walk.repeatCount = .infinity
        layer.add(walk, forKey: "walk")
    }
}

private enum Pixels {
    static let aspect = CGFloat(width) / CGFloat(rows.count)

    static let frames: [CGImage] = [
        body + [" O O   O O ", " O O   O O "],
        body + [" O O   O O ", " O       O "],
        blink + [" O O   O O ", " O O   O O "],
        body + [" O O   O O ", "   O   O   "],
    ].compactMap(image)

    private static let body = [
        "  OOOOOOO  ",
        " OOOOOOOOO ",
        " OO OOO OO ",
        "OOOOOOOOOOO",
        " OOOOOOOOO ",
    ]
    private static let blink = [
        "  OOOOOOO  ",
        " OOOOOOOOO ",
        " OOOOOOOOO ",
        "OOOOOOOOOOO",
        " OOOOOOOOO ",
    ]
    private static let rows = body + ["", ""]
    private static let width = body[0].count

    private static func image(_ rows: [String]) -> CGImage? {
        let height = rows.count
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(NSColor(hex: "#D97757")!.cgColor)
        for (y, row) in rows.enumerated() {
            for (x, cell) in row.enumerated() where cell == "O" {
                context.fill(CGRect(x: x, y: height - 1 - y, width: 1, height: 1))
            }
        }
        return context.makeImage()
    }
}
