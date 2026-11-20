import AppKit

protocol CornerSprite: AnyObject {
    var name: String { get }
    var aspect: CGFloat { get }
    var layer: CALayer { get }
    func layOut()
    func animate(_ isOn: Bool)
}

enum Sprites {
    static func make(_ name: String) -> CornerSprite? {
        switch name {
        case "cats": PixelCats()
        default: nil
        }
    }
}

enum PixelArt {
    static func loop(_ frames: [CGImage], _ duration: Double) -> CAKeyframeAnimation {
        let play = CAKeyframeAnimation(keyPath: "contents")
        play.values = frames
        play.calculationMode = .discrete
        play.duration = duration
        play.repeatCount = .infinity
        return play
    }

    static func image(_ rows: [String], colors: [Character: String], mirrored: Bool = false) -> CGImage? {
        let width = rows[0].count, height = rows.count
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        for (y, row) in rows.enumerated() {
            for (x, cell) in row.enumerated() {
                guard let hex = colors[cell], let color = NSColor(hex: hex) else { continue }
                context.setFillColor(color.cgColor)
                context.fill(CGRect(x: mirrored ? width - 1 - x : x, y: height - 1 - y, width: 1, height: 1))
            }
        }
        return context.makeImage()
    }
}

private final class PixelCats: CornerSprite {
    let name = "cats"
    let aspect = CGFloat(CatArt.width * 2 + CatArt.playGap) / CGFloat(CatArt.height)
    let layer = CALayer()
    private let left = CALayer(), right = CALayer(), ball = CALayer()

    init() {
        for part in [left, right, ball] {
            part.magnificationFilter = .nearest
            part.contentsGravity = .resize
            part.actions = ["contents": NSNull(), "position": NSNull(), "bounds": NSNull()]
            layer.addSublayer(part)
        }
        left.contents = CatArt.ginger.first
        right.contents = CatArt.gray.first
        ball.contents = CatArt.ball.first
    }

    func layOut() {
        let pixel = layer.bounds.height / CGFloat(CatArt.height)
        let catWidth = CGFloat(CatArt.width) * pixel
        left.frame = CGRect(x: 0, y: 0, width: catWidth, height: layer.bounds.height)
        right.frame = CGRect(x: layer.bounds.width - catWidth, y: 0, width: catWidth, height: layer.bounds.height)
        let ballSide = CGFloat(CatArt.ballSize) * pixel
        let near = catWidth + ballSide / 2, far = layer.bounds.width - catWidth - ballSide / 2
        ball.bounds = CGRect(x: 0, y: 0, width: ballSide, height: ballSide)
        ball.position = CGPoint(x: near, y: ballSide / 2)
    }

    func animate(_ isOn: Bool) {
        [left, right, ball].forEach { $0.removeAllAnimations() }
        guard isOn else { return }
        let pixel = layer.bounds.height / CGFloat(CatArt.height)
        let catWidth = CGFloat(CatArt.width) * pixel, ballSide = CGFloat(CatArt.ballSize) * pixel
        let near = catWidth + ballSide / 2, far = layer.bounds.width - catWidth - ballSide / 2
        let round = 2.4
        left.add(PixelArt.loop(CatArt.ginger, round), forKey: "play")
        let rightPlay = PixelArt.loop(CatArt.gray, round)
        rightPlay.timeOffset = round / 2
        right.add(rightPlay, forKey: "play")
        let roll = PixelArt.loop(CatArt.ball, 0.3)
        ball.add(roll, forKey: "roll")
        let travel = CAKeyframeAnimation(keyPath: "position")
        let floor = ballSide / 2, hop = floor + pixel * 3
        travel.values = [CGPoint(x: near, y: floor), CGPoint(x: (near + far) / 2, y: hop), CGPoint(x: far, y: floor),
                         CGPoint(x: (near + far) / 2, y: hop), CGPoint(x: near, y: floor)].map { NSValue(point: $0) }
        travel.calculationMode = .cubic
        travel.duration = round
        travel.repeatCount = .infinity
        ball.add(travel, forKey: "travel")
    }
}

private enum CatArt {
    static let width = 14, height = 12, playGap = 10, ballSize = 4

    // The left paw bats at the ball, then the tail swishes while the other cat takes its turn.
    static let ginger = frames(body: "#F0A04B", mirrored: true)
    static let gray = frames(body: "#9C97A8", mirrored: false)
    static let ball = [
        [" yy ", "yYyy", "yyYy", " yy "],
        [" yy ", "yyYy", "yYyy", " yy "],
    ].compactMap { PixelArt.image($0, colors: yarn) }

    private static let yarn: [Character: String] = ["y": "#E8506A", "Y": "#FFD0D8"]

    private static let head = [
        " O     O      ",
        " OO   OO      ",
        " OOOOOOO      ",
    ]
    private static let eyesOpen = " OeOOOeO      "
    private static let eyesShut = " OOOOOOO      "
    private static let face = [
        " OOOnOOO      ",
        "  OOOOO       ",
    ]

    private static let bat = [
        "  OOOOO   O   ",
        " OOOOOOO   O  ",
        "wOOOOOOO   O  ",
        "OOOOOOOOO O   ",
        "OOOOOOOOOO    ",
        "     ww       ",
    ]
    private static let tailUp = [
        "  OOOOO    O  ",
        " OOOOOOO  O   ",
        " OOOOOOOOO    ",
        "OOOOOOOOO     ",
        "OOOOOOOOO     ",
        "  ww ww       ",
    ]
    private static let tailOut = [
        "  OOOOO       ",
        " OOOOOOO      ",
        " OOOOOOO    O ",
        "OOOOOOOOO   O ",
        "OOOOOOOOOOOO  ",
        "  ww ww       ",
    ]
    private static let tailDown = [
        "  OOOOO       ",
        " OOOOOOO      ",
        " OOOOOOO      ",
        "OOOOOOOOO     ",
        "OOOOOOOOOOOOO ",
        "  ww ww     OO",
    ]

    private static func frames(body: String, mirrored: Bool) -> [CGImage] {
        let colors: [Character: String] = ["O": body, "e": "#2B2118", "n": "#F48FB1", "w": "#FFF4E6"]
        let open = head + [eyesOpen] + face, shut = head + [eyesShut] + face
        let poses = [open + bat, open + bat, open + tailUp, open + tailOut, open + tailDown, shut + tailDown,
                     open + tailOut, open + tailUp, open + tailOut, open + tailDown, open + tailOut, open + tailUp]
        return poses.compactMap { PixelArt.image($0, colors: colors, mirrored: mirrored) }
    }
}
