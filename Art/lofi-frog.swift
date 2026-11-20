import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let canvasWidth = 212, canvasHeight = 168
let frameCount = 24
let frameDelay = 1.0 / 12
let beatsPerLoop = 2.0

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let ink = color(0x2E2540)
let frogTop = color(0xA8E08F), frogBottom = color(0x5DB471)
let belly = color(0xF2F6D5)
let blush = color(0xFFA7B6)
let phones = color(0xFF8B78), phonesShade = color(0xE0605C), phonesPad = color(0x4B3D66)
let cushionTop = color(0xCDBDFF), cushionBottom = color(0x9C86EE)
let mugBody = color(0xFFF5E8), tea = color(0x9A6248)
let noteColors = [color(0xB09CFF), phones]
let steamColor = color(0xB4AAD6)
let gloss = color(0xFFFFFF, 0.45)
let outline: CGFloat = 3
let space = CGColorSpace(name: CGColorSpace.sRGB)!

let frogX: CGFloat = 112
let seatY: CGFloat = 148

func ellipse(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> CGPath {
    CGPath(ellipseIn: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2), transform: nil)
}

func ease(_ phase: Double) -> CGFloat { CGFloat(0.5 - 0.5 * cos(2 * .pi * phase)) }

extension CGContext {
    func fill(_ path: CGPath, _ fillColor: CGColor) {
        addPath(path)
        setFillColor(fillColor)
        fillPath()
    }

    func fill(_ path: CGPath, from top: CGColor, to bottom: CGColor, topY: CGFloat, bottomY: CGFloat) {
        saveGState()
        addPath(path)
        clip()
        let gradient = CGGradient(colorsSpace: space, colors: [top, bottom] as CFArray, locations: [0, 1])!
        drawLinearGradient(gradient, start: CGPoint(x: 0, y: topY), end: CGPoint(x: 0, y: bottomY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        restoreGState()
    }

    func stroke(_ path: CGPath, _ strokeColor: CGColor, width: CGFloat) {
        addPath(path)
        setStrokeColor(strokeColor)
        setLineWidth(width)
        setLineCap(.round)
        setLineJoin(.round)
        strokePath()
    }

    func transformed(_ draw: () -> Void, _ change: (CGContext) -> Void) {
        saveGState()
        change(self)
        draw()
        restoreGState()
    }
}

struct Pose {
    let dip: CGFloat
    let tilt: CGFloat
    let toeLift: CGFloat
    let loop: Double

    init(_ loop: Double) {
        self.loop = loop
        dip = ease(loop * beatsPerLoop)
        tilt = CGFloat(sin(2 * .pi * loop * beatsPerLoop / 2)) * 0.1
        toeLift = 1 - dip
    }

    func body(_ context: CGContext) {
        context.translateBy(x: frogX, y: seatY)
        context.scaleBy(x: 1 + 0.03 * dip, y: 1 - 0.04 * dip)
        context.translateBy(x: -frogX, y: -seatY)
    }

    func head(_ context: CGContext) {
        body(context)
        context.translateBy(x: frogX, y: 122 + 4 * dip)
        context.rotate(by: tilt)
        context.translateBy(x: -frogX, y: -122)
    }

    func rightFoot(_ context: CGContext) {
        body(context)
        context.translateBy(x: frogX + 22, y: seatY)
        context.rotate(by: -0.28 * toeLift)
        context.translateBy(x: -(frogX + 22), y: -seatY)
    }
}

let bodyShape = ellipse(frogX, 124, 42, 26)
let headShape = ellipse(frogX, 90, 55, 34)
let leftEye = ellipse(frogX - 25, 60, 17, 17)
let rightEye = ellipse(frogX + 25, 60, 17, 17)
let leftFoot = ellipse(frogX - 38, seatY - 2, 14, 7)
let rightFoot = ellipse(frogX + 38, seatY - 2, 14, 7)

func headParts() -> CGPath {
    let parts = CGMutablePath()
    parts.addPath(headShape)
    parts.addPath(leftEye)
    parts.addPath(rightEye)
    return parts
}

func drawCushion(_ context: CGContext) {
    let pillow = CGPath(roundedRect: CGRect(x: frogX - 66, y: 136, width: 132, height: 28), cornerWidth: 14, cornerHeight: 13, transform: nil)
    context.fill(pillow, from: cushionTop, to: cushionBottom, topY: 136, bottomY: 164)
    let seam = CGMutablePath()
    seam.move(to: CGPoint(x: frogX - 54, y: 142))
    seam.addLine(to: CGPoint(x: frogX + 54, y: 142))
    context.stroke(seam, color(0xFFFFFF, 0.5), width: 2.5)
    context.stroke(pillow, ink, width: outline)
}

func drawMug(_ context: CGContext, loop: Double) {
    let handle = CGMutablePath()
    handle.addEllipse(in: CGRect(x: 6, y: 136, width: 15, height: 15))
    context.stroke(handle, ink, width: outline + 5)
    context.stroke(handle, mugBody, width: 5)
    let cup = CGMutablePath()
    cup.move(to: CGPoint(x: 12, y: 128))
    cup.addLine(to: CGPoint(x: 40, y: 128))
    cup.addLine(to: CGPoint(x: 40, y: 154))
    cup.addQuadCurve(to: CGPoint(x: 34, y: 162), control: CGPoint(x: 40, y: 162))
    cup.addLine(to: CGPoint(x: 18, y: 162))
    cup.addQuadCurve(to: CGPoint(x: 12, y: 154), control: CGPoint(x: 12, y: 162))
    cup.closeSubpath()
    context.fill(cup, mugBody)
    context.saveGState()
    context.addPath(cup)
    context.clip()
    context.fill(CGPath(rect: CGRect(x: 0, y: 140, width: 60, height: 7), transform: nil), phones)
    context.fill(ellipse(26, 128, 14, 3.5), tea)
    context.restoreGState()
    context.stroke(cup, ink, width: outline)
    for (index, baseX) in [20.0, 31.0].enumerated() {
        drawSteam(context, baseX: baseX, phase: loop + Double(index) * 0.37)
    }
}

func drawSteam(_ context: CGContext, baseX: CGFloat, phase: Double) {
    let wisp = CGMutablePath()
    let bottom: CGFloat = 122, rise: CGFloat = 34
    for step in 0...24 {
        let along = CGFloat(step) / 24
        let y = bottom - along * rise
        let x = baseX + 3.2 * along * CGFloat(sin(2 * .pi * (Double(along) * 1.2 - phase)))
        step == 0 ? wisp.move(to: CGPoint(x: x, y: y)) : wisp.addLine(to: CGPoint(x: x, y: y))
    }
    context.saveGState()
    context.addPath(wisp)
    context.setLineWidth(3.5)
    context.setLineCap(.round)
    context.replacePathWithStrokedPath()
    context.clip()
    let fade = CGGradient(colorsSpace: space, colors: [steamColor.copy(alpha: 0)!, steamColor, steamColor.copy(alpha: 0)!] as CFArray, locations: [0, 0.3, 1])!
    context.drawLinearGradient(fade, start: CGPoint(x: 0, y: bottom), end: CGPoint(x: 0, y: bottom - rise), options: [])
    context.restoreGState()
}

func drawFrog(_ context: CGContext, pose: Pose) {
    context.transformed({ context.stroke(bodyShape, ink, width: outline * 2) }, pose.body)
    context.transformed({ context.stroke(leftFoot, ink, width: outline * 2) }, pose.body)
    context.transformed({ context.stroke(rightFoot, ink, width: outline * 2) }, pose.rightFoot)
    context.transformed({ context.stroke(headParts(), ink, width: outline * 2) }, pose.head)

    context.transformed({
        context.fill(bodyShape, from: frogTop, to: frogBottom, topY: 90, bottomY: 150)
        context.saveGState()
        context.addPath(bodyShape)
        context.clip()
        context.fill(ellipse(frogX, 136, 28, 16), belly)
        context.restoreGState()
        context.fill(leftFoot, from: frogTop, to: frogBottom, topY: 138, bottomY: 154)
    }, pose.body)
    context.transformed({ context.fill(rightFoot, from: frogTop, to: frogBottom, topY: 138, bottomY: 154) }, pose.rightFoot)

    context.transformed({ drawHead(context) }, pose.head)

    context.transformed({
        for side: CGFloat in [-1, 1] {
            let arm = CGMutablePath()
            arm.move(to: CGPoint(x: frogX + side * 32, y: 121))
            arm.addQuadCurve(to: CGPoint(x: frogX + side * 20, y: 133), control: CGPoint(x: frogX + side * 31, y: 132))
            context.stroke(arm, ink, width: 7 + outline * 2)
            context.stroke(arm, frogBottom, width: 7)
        }
    }, pose.body)
}

func drawHead(_ context: CGContext) {
    context.fill(headParts(), from: frogTop, to: frogBottom, topY: 44, bottomY: 150)
    drawHeadband(context)
    redrawEyesOverBand(context)

    context.fill(ellipse(frogX - 32, 100, 9, 5.5), blush)
    context.fill(ellipse(frogX + 32, 100, 9, 5.5), blush)
    for side: CGFloat in [-1, 1] {
        let lid = CGMutablePath()
        let eyeX = frogX + side * 25
        lid.move(to: CGPoint(x: eyeX - 7, y: 63))
        lid.addQuadCurve(to: CGPoint(x: eyeX + 7, y: 63), control: CGPoint(x: eyeX, y: 55))
        context.stroke(lid, ink, width: outline)
        context.fill(ellipse(eyeX - 6, 50, 4.5, 2.6), gloss)
    }
    let smile = CGMutablePath()
    smile.move(to: CGPoint(x: frogX - 9, y: 99))
    smile.addQuadCurve(to: CGPoint(x: frogX + 9, y: 99), control: CGPoint(x: frogX, y: 107))
    context.stroke(smile, ink, width: outline)
    context.fill(ellipse(frogX - 5, 86, 1.6, 1.3), ink)
    context.fill(ellipse(frogX + 5, 86, 1.6, 1.3), ink)

    drawEarCup(context, side: -1)
    drawEarCup(context, side: 1)
}

func headbandPath() -> CGPath {
    let band = CGMutablePath()
    band.move(to: CGPoint(x: frogX - 54, y: 84))
    band.addCurve(to: CGPoint(x: frogX + 54, y: 84), control1: CGPoint(x: frogX - 54, y: 22), control2: CGPoint(x: frogX + 54, y: 22))
    return band
}

func drawHeadband(_ context: CGContext) {
    context.stroke(headbandPath(), ink, width: 8 + outline * 2)
    context.stroke(headbandPath(), phones, width: 8)
}

// The band runs behind the eye bumps, so they are painted again on top, outlined only where they rise above the head.
func redrawEyesOverBand(_ context: CGContext) {
    let eyes = CGMutablePath()
    eyes.addPath(leftEye)
    eyes.addPath(rightEye)
    context.saveGState()
    let outsideHead = CGMutablePath()
    outsideHead.addRect(CGRect(x: 0, y: 0, width: 300, height: 300))
    outsideHead.addPath(headShape)
    context.addPath(outsideHead)
    context.clip(using: .evenOdd)
    context.stroke(eyes, ink, width: outline * 2)
    context.restoreGState()
    context.fill(eyes, from: frogTop, to: frogBottom, topY: 44, bottomY: 150)
}

func drawEarCup(_ context: CGContext, side: CGFloat) {
    let centerX = frogX + side * 55
    let cup = CGPath(roundedRect: CGRect(x: centerX - 9, y: 76, width: 18, height: 30), cornerWidth: 8, cornerHeight: 9, transform: nil)
    context.fill(cup, phones)
    context.saveGState()
    context.addPath(cup)
    context.clip()
    context.fill(CGPath(rect: CGRect(x: centerX + side * 3, y: 70, width: side * 12, height: 40).standardized, transform: nil), phonesShade)
    context.restoreGState()
    context.stroke(cup, ink, width: outline)
    context.fill(ellipse(centerX - side * 3, 84, 2, 4), gloss)
}

func noteParts(beamed: Bool) -> (heads: CGPath, stems: CGPath) {
    let heads = CGMutablePath(), stems = CGMutablePath()
    let tilt = CGAffineTransform(rotationAngle: -0.35)
    heads.addEllipse(in: CGRect(x: -6, y: -4.5, width: 12, height: 9), transform: tilt)
    stems.move(to: CGPoint(x: 4.5, y: -2))
    stems.addLine(to: CGPoint(x: 4.5, y: -22))
    if beamed {
        heads.addEllipse(in: CGRect(x: -6, y: -4.5, width: 12, height: 9), transform: tilt.concatenating(CGAffineTransform(translationX: 16, y: -4)))
        stems.addLine(to: CGPoint(x: 20.5, y: -26))
        stems.addLine(to: CGPoint(x: 20.5, y: -6))
    } else {
        stems.addQuadCurve(to: CGPoint(x: 13, y: -10), control: CGPoint(x: 14, y: -17))
    }
    return (heads, stems)
}

func drawNotes(_ context: CGContext, loop: Double) {
    for index in 0..<noteColors.count {
        let life = (loop + Double(index) / Double(noteColors.count)).truncatingRemainder(dividingBy: 1)
        let grow = CGFloat(min(1, life / 0.18))
        let alpha = CGFloat(min(1, (1 - life) / 0.35))
        let x = frogX + 64 + CGFloat(life) * 10 + 5 * CGFloat(sin(2 * .pi * life))
        let y = 96 - CGFloat(life) * 70
        context.saveGState()
        context.setAlpha(alpha)
        context.translateBy(x: x, y: y)
        context.rotate(by: CGFloat(sin(2 * .pi * life)) * 0.2)
        context.scaleBy(x: 0.55 + 0.45 * grow, y: 0.55 + 0.45 * grow)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        let note = noteParts(beamed: index == 1)
        context.stroke(note.stems, ink, width: 3 + outline * 2)
        context.stroke(note.heads, ink, width: outline * 2)
        context.fill(note.heads, noteColors[index])
        context.stroke(note.stems, noteColors[index], width: 3)
        context.endTransparencyLayer()
        context.restoreGState()
    }
}

func render(loop: Double) -> CGImage {
    let context = CGContext(data: nil, width: canvasWidth, height: canvasHeight, bitsPerComponent: 16, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.translateBy(x: 0, y: CGFloat(canvasHeight))
    context.scaleBy(x: 1, y: -1)
    context.setShouldAntialias(true)
    drawMug(context, loop: loop)
    drawCushion(context)
    drawFrog(context, pose: Pose(loop))
    drawNotes(context, loop: loop)
    return flattened(context.makeImage()!)
}

// Drawing at 16 bits and flattening once keeps gradients free of dither noise, which PNG compresses badly.
func flattened(_ image: CGImage) -> CGImage {
    let context = CGContext(data: nil, width: canvasWidth, height: canvasHeight, bitsPerComponent: 8, bytesPerRow: 0,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: canvasWidth, height: canvasHeight))
    return context.makeImage()!
}

let defaultOutput = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("Resources/Art/lofi-frog.png")
let output = CommandLine.arguments.count > 1 ? URL(fileURLWithPath: CommandLine.arguments[1]) : defaultOutput
try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, frameCount, nil)!
CGImageDestinationSetProperties(destination, [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGLoopCount: 0]] as CFDictionary)
let timing = [kCGImagePropertyPNGDictionary: [kCGImagePropertyAPNGDelayTime: frameDelay, kCGImagePropertyAPNGUnclampedDelayTime: frameDelay]] as CFDictionary
for frame in 0..<frameCount {
    CGImageDestinationAddImage(destination, render(loop: Double(frame) / Double(frameCount)), timing)
}
guard CGImageDestinationFinalize(destination) else { fatalError("could not write \(output.path)") }
print(output.path)
