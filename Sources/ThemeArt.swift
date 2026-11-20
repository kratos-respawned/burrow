import AppKit
import ImageIO

final class ThemeArtView: NSView {
    private let wallpaper = CALayer()
    private let critter = CALayer()
    private var sprite: CornerSprite?
    private var wallpaperSize = CGSize.zero
    private var critterSize = CGSize.zero
    private var critterFrames: ArtFrames?
    private static let critterOpacity: Float = 0.55
    var bottomInset: CGFloat = 0 { didSet { if bottomInset != oldValue { placeArt() } } }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        wallpaper.contentsGravity = .resizeAspectFill
        wallpaper.masksToBounds = true
        critter.contentsGravity = .resizeAspect
        critter.magnificationFilter = .nearest
        critter.opacity = Self.critterOpacity
        for art in [critter, wallpaper] {
            art.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "opacity": NSNull()]
            layer?.insertSublayer(art, at: 0)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(themeChanged), name: .themeChanged, object: nil)
        showTheme()
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance { layer?.backgroundColor = Theme.background.cgColor }
    }

    override func layout() {
        super.layout()
        placeArt()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        if let window {
            NotificationCenter.default.addObserver(self, selector: #selector(visibilityChanged), name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
        animate()
    }

    @objc private func themeChanged() { showTheme() }
    @objc private func visibilityChanged() { animate() }

    private func showTheme() {
        let theme = Themes.current
        wallpaper.contents = nil
        critter.contents = nil
        critterFrames = nil
        wallpaper.opacity = Float(theme.wallpaper?.opacity ?? 0.2)
        let spriteName = theme.critter?.image == nil ? theme.critter?.sprite : nil
        if spriteName != sprite?.name {
            sprite?.layer.removeFromSuperlayer()
            sprite = spriteName.flatMap(Sprites.make)
            sprite.map { $0.layer.opacity = Self.critterOpacity; layer?.insertSublayer($0.layer, above: wallpaper) }
        }
        if let name = theme.wallpaper?.image, let url = theme.imageURL(name) {
            ArtLoader.load(url, longestSide: 1600, framesLimit: 1) { [weak self] frames in
                self?.wallpaper.contents = frames?.images.first
                self?.wallpaperSize = frames?.size ?? .zero
                self?.placeArt()
            }
        }
        if let name = theme.critter?.image, let url = theme.imageURL(name) {
            ArtLoader.load(url, longestSide: 320, framesLimit: 120) { [weak self] frames in
                self?.critterFrames = frames
                self?.critterSize = frames?.size ?? .zero
                self?.placeArt()
                self?.animate()
            }
        }
        needsDisplay = true
        placeArt()
        animate()
    }

    private func placeArt() {
        let theme = Themes.current
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let area = CGRect(x: 0, y: bottomInset, width: bounds.width, height: max(0, bounds.height - bottomInset - safeAreaInsets.top))
        wallpaper.frame = wallpaperFrame(place: theme.wallpaper?.place ?? "fill", in: area)
        let height = CGFloat(theme.critter?.height ?? 56)
        let isLeft = theme.critter?.corner == "bottom-left"
        let inset: CGFloat = 14, floor = bottomInset + 10
        if critterSize.height > 0 {
            let width = height * critterSize.width / critterSize.height
            critter.frame = CGRect(x: isLeft ? inset : bounds.width - width - inset, y: floor, width: width, height: height)
        }
        if let sprite {
            let width = height * sprite.aspect
            sprite.layer.frame = CGRect(x: isLeft ? inset : bounds.width - width - inset, y: floor, width: width, height: height)
            sprite.layOut()
        }
        CATransaction.commit()
    }

    private func wallpaperFrame(place: String, in area: CGRect) -> CGRect {
        guard place != "fill", wallpaperSize.height > 0 else { return area }
        let width = min(area.width, area.height * wallpaperSize.width / wallpaperSize.height)
        let x = place == "left" ? 0 : place == "right" ? area.width - width : (area.width - width) / 2
        return CGRect(x: x, y: area.minY, width: width, height: area.height)
    }

    // Core Animation plays the frames in the render server, so idle art costs the app no CPU; hidden windows stop it entirely.
    private func animate() {
        critter.removeAllAnimations()
        let isShowing = window?.occlusionState.contains(.visible) == true && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        sprite?.animate(isShowing)
        guard let frames = critterFrames else { return }
        critter.contents = frames.images.first
        guard isShowing, frames.images.count > 1 else { return }
        let play = CAKeyframeAnimation(keyPath: "contents")
        play.values = frames.images
        play.keyTimes = frames.keyTimes
        play.calculationMode = .discrete
        play.duration = frames.duration
        play.repeatCount = .infinity
        critter.add(play, forKey: "play")
    }
}

struct ArtFrames {
    let images: [CGImage]
    let keyTimes: [NSNumber]
    let duration: Double
    var size: CGSize { images.first.map { CGSize(width: $0.width, height: $0.height) } ?? .zero }
}

private enum ArtLoader {
    private static var loaded: [URL: ArtFrames] = [:]
    private static var waiting: [URL: [(ArtFrames?) -> Void]] = [:]

    static func load(_ url: URL, longestSide: Int, framesLimit: Int, done: @escaping (ArtFrames?) -> Void) {
        loaded = loaded.filter { Themes.current.imageNames.map { Themes.current.imageURL($0) }.contains($0.key) }
        if let frames = loaded[url] { return done(frames) }
        let isLoading = waiting[url] != nil
        waiting[url, default: []].append(done)
        guard !isLoading else { return }
        DispatchQueue.global(qos: .utility).async {
            let frames = decode(url, longestSide: longestSide, framesLimit: framesLimit)
            DispatchQueue.main.async {
                if frames != nil { loaded[url] = frames }
                waiting.removeValue(forKey: url)?.forEach { $0(frames) }
            }
        }
    }

    private static func decode(_ url: URL, longestSide: Int, framesLimit: Int) -> ArtFrames? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: longestSide] as CFDictionary
        var images: [CGImage] = [], delays: [Double] = []
        for index in 0..<min(CGImageSourceGetCount(source), framesLimit) {
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options) else { continue }
            images.append(image)
            delays.append(delay(source, at: index))
        }
        guard !images.isEmpty else { return nil }
        let duration = delays.reduce(0, +)
        var elapsed = 0.0
        let keyTimes = delays.map { delay in
            defer { elapsed += delay }
            return NSNumber(value: elapsed / duration)
        } + [NSNumber(value: 1)]
        return ArtFrames(images: images, keyTimes: keyTimes, duration: duration)
    }

    private static func delay(_ source: CGImageSource, at index: Int) -> Double {
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let frame = (properties?[kCGImagePropertyGIFDictionary] ?? properties?[kCGImagePropertyPNGDictionary]
                     ?? properties?[kCGImagePropertyWebPDictionary]) as? [CFString: Any]
        let seconds = [kCGImagePropertyGIFUnclampedDelayTime, kCGImagePropertyGIFDelayTime, kCGImagePropertyAPNGUnclampedDelayTime,
                       kCGImagePropertyWebPUnclampedDelayTime].lazy.compactMap { frame?[$0] as? Double }.first ?? 0.1
        return max(seconds, 0.02)
    }
}
