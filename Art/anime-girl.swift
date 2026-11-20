import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let width = 64, height = 56
let frameCount = 16

let palette: [Character: UInt32] = [
    "O": 0x2B1D3A, "H": 0xA58BE0, "h": 0x7458B8, "L": 0xD8CCFA,
    "s": 0xFFE6D5, "z": 0xF4BFA6, "b": 0xFF9FB0, "r": 0xE0607A,
    "E": 0x2E2457, "I": 0x4F86E0, "J": 0x8FD6F0, "W": 0xFFFFFF,
    "P": 0xFF7FA8, "p": 0xD9557F, "Q": 0xFFC2D6,
    "M": 0x9FE3CF, "m": 0x63B9A3,
    "G": 0x6E6491, "K": 0x4A4068, "k": 0xF2ECFA, "q": 0xB6A9D4,
    "Y": 0xFFD86E, "c": 0xFFC9DA, "C": 0xFFE6EE,
]

struct Picture {
    var pixels = [Character](repeating: ".", count: width * height)

    subscript(x: Int, y: Int) -> Character {
        get { x >= 0 && x < width && y >= 0 && y < height ? pixels[y * width + x] : "." }
        set { if x >= 0 && x < width && y >= 0 && y < height { pixels[y * width + x] = newValue } }
    }

    mutating func stamp(_ rows: [String], x: Int, y: Int) {
        for (row, line) in rows.enumerated() {
            for (column, color) in line.enumerated() where color != "." { self[x + column, y + row] = color }
        }
    }

    mutating func span(_ y: Int, _ from: Int, _ to: Int, _ color: Character) {
        guard from <= to else { return }
        for x in from...to { self[x, y] = color }
    }

    mutating func place(_ top: Picture) {
        for y in 0..<height {
            for x in 0..<width where top[x, y] == "." {
                if top[x - 1, y] != "." || top[x + 1, y] != "." || top[x, y - 1] != "." || top[x, y + 1] != "." { self[x, y] = "O" }
            }
        }
        for index in top.pixels.indices where top.pixels[index] != "." { pixels[index] = top.pixels[index] }
    }
}

enum Eyes { case open, half, closed }

let headX = 17, headY = 4

func bangsBottom(_ column: Int) -> Int {
    let tips = [(4, 20), (8, 15), (12, 16), (16, 14), (20, 15), (25, 20)]
    return tips.map { $0.1 - 2 * abs(column - $0.0) }.max()!
}

func faceSpan(_ row: Int) -> ClosedRange<Int>? {
    switch row {
    case 10...23: 5...24
    case 24: 6...23
    case 25: 7...22
    case 26: 9...20
    case 27: 11...18
    default: nil
    }
}

func lockSpan(_ row: Int) -> ClosedRange<Int>? {
    switch row {
    case 12...21: 2...5
    case 22...25: 1...5
    case 26...27: 1...4
    case 28: 1...3
    case 29: 1...2
    default: nil
    }
}

func backHair(bob: Int) -> Picture {
    var hair = Picture()
    let top = headY + 14 + bob
    for row in 0...17 {
        hair.span(top + row, headX + 2, headX + 27, "h")
    }
    for (index, column) in (headX + 2...headX + 27).enumerated() {
        let trim = [3, 1, 0, 1, 2, 4][index % 6]
        for row in 0..<trim { hair[column, top + 17 - row] = "." }
    }
    return hair
}

func head(bob: Int, eyes: Eyes, singing: Bool) -> Picture {
    var head = Picture()
    let x0 = headX, y0 = headY + bob
    for row in 0..<32 {
        for column in -2..<32 {
            let dx = (Double(column) + 0.5 - 15) / 15, dy = (Double(row) + 0.5 - 15) / 14
            let inDome = dx * dx + dy * dy <= 1
            let inFace = faceSpan(row)?.contains(column) ?? false
            let inLock = (lockSpan(row)?.contains(column) ?? false) || (lockSpan(row)?.contains(29 - column) ?? false)
            if inLock || (inDome && (!inFace || row <= bangsBottom(column))) {
                head[x0 + column, y0 + row] = row > 21 || column < 3 || column > 26 ? "h" : "H"
            } else if inFace {
                head[x0 + column, y0 + row] = "s"
            }
        }
    }
    for row in 11..<28 {
        for column in 1...28 where head[x0 + column, y0 + row] == "H" {
            let besideSkin = head[x0 + column - 1, y0 + row] == "s" || head[x0 + column + 1, y0 + row] == "s"
            let aboveSkin = head[x0 + column, y0 + row + 1] == "s"
            if besideSkin || aboveSkin { head[x0 + column, y0 + row] = "h" }
        }
    }
    for column in 6...23 where ![11, 12, 18].contains(column) {
        let lift = Double(column) - 14.5
        head[x0 + column, y0 + 6 + Int((lift * lift / 28).rounded())] = "L"
    }
    for row in 0...14 {
        for column in 0...29 {
            let dx = (Double(column) + 0.5 - 15) / 13.5, dy = (Double(row) + 0.5 - 15) / 15
            let distance = (dx * dx + dy * dy).squareRoot()
            if distance > 0.92 && distance <= 1.0 {
                head[x0 + column, y0 + row] = "P"
            } else if distance > 0.86 && distance <= 0.92 && head[x0 + column, y0 + row] != "." { head[x0 + column, y0 + row] = "p" }
        }
    }
    head.stamp(bob == 0 ? ["....HH", "...HH.", "..HH..", "..H..."] : [".....H", "...HHH", "..HH..", "..H..."], x: x0 + 12, y: y0 - 3)
    head.stamp([".Y.", "YYY", ".Y."], x: x0 + 6, y: y0 + 11)

    let eye: [String]
    switch eyes {
    case .open: eye = ["OOOOOO", "OEWWEE", ".EWWIE", ".EIIIE", ".EIIJE", ".EJJWE", "..EEE."]
    case .half: eye = ["ssssss", "ssssss", "OOOOOO", ".EIIIE", ".EIIJE", ".EJJWE", "..EEE."]
    case .closed: eye = ["ssssss", "ssssss", "ssssss", "OOsssO", "ssOOOs", "ssssss", "ssssss"]
    }
    head.stamp(eye, x: x0 + 7, y: y0 + 16)
    head.stamp(eye.map { String($0.dropFirst()) + String($0.first!) }, x: x0 + 17, y: y0 + 16)
    head.stamp(["bb"], x: x0 + 7, y: y0 + 23)
    head.stamp(["bb"], x: x0 + 21, y: y0 + 23)
    head.stamp(singing ? ["OrrO", ".OO."] : ["O..O", ".OO."], x: x0 + 13, y: y0 + 24)
    return head
}

func headphones(bob: Int) -> Picture {
    var phones = Picture()
    let cup = [".QPP.", "QPPPp", "PPPPp", "PPPPp", "PPPPp", "PPPPp", "PPPpp", ".ppp."]
    phones.stamp(cup, x: headX - 1, y: headY + bob + 14)
    phones.stamp(cup.map { String($0.reversed()) }, x: headX + 26, y: headY + bob + 14)
    return phones
}

func body() -> Picture {
    var body = Picture()
    body.span(31, 30, 33, "z")
    body.span(32, 30, 33, "s")
    let torso: [(Int, Int, Int)] = [(32, 25, 38), (33, 23, 40)]
    for (y, from, to) in torso { body.span(y, from, to, "M") }
    for y in 34...44 { body.span(y, 22, 41, "M") }
    for y in 33...44 { body.span(y, 39, 41, "m") }
    body.span(33, 28, 35, "m")
    for y in 34...37 { body[29, y] = "k"; body[34, y] = "k" }
    return body
}

func cushion() -> Picture {
    var cushion = Picture()
    let rows: [(Int, Int, Character)] = [(47, 14, "c"), (48, 12, "c"), (49, 11, "c"), (50, 11, "c"), (51, 11, "c"), (52, 11, "Q"), (53, 12, "p"), (54, 14, "p")]
    for (y, inset, color) in rows { cushion.span(y, inset, 63 - inset, color) }
    cushion.span(48, 14, 49, "C")
    cushion.span(52, 11, 52, "P")
    cushion.span(52, 52, 52, "P")
    return cushion
}

func keyboard(pressed: [Int]) -> Picture {
    var board = Picture()
    for y in 43...47 { board.span(y, 16, 47, "G") }
    for y in 48...49 { board.span(y, 16, 47, "K") }
    for (y, shift) in [(44, 0), (46, 1)] {
        for x in 18...45 where (x - 18 + shift) % 3 != 2 { board[x, y] = "k"; board[x, y + 1] = "q" }
    }
    board.span(46, 26, 37, "k")
    board.span(47, 26, 37, "q")
    for x in pressed { board.span(46, x, x + 1, "P") }
    return board
}

let leftSleeve: [(Int, Int)] = [(21, 24), (20, 24), (20, 24), (19, 24), (19, 25), (19, 25), (20, 26), (21, 27), (22, 27), (22, 27)]

func arms(leftDown: Bool, rightDown: Bool) -> Picture {
    var arms = Picture()
    for (isDown, isRight) in [(leftDown, false), (rightDown, true)] {
        let handY = isDown ? 44 : 43
        for (offset, sleeve) in leftSleeve.enumerated() where 34 + offset < handY {
            let y = 34 + offset
            if isRight {
                arms.span(y, 63 - sleeve.1, 63 - sleeve.0, "M")
                arms.span(y, 63 - sleeve.0 - 1, 63 - sleeve.0, "m")
            } else {
                arms.span(y, sleeve.0, sleeve.1, "M")
                arms[sleeve.0, y] = "m"
            }
        }
        arms.stamp(["ssss", "zssz"], x: isRight ? 36 : 24, y: handY)
    }
    return arms
}

let singleNote = ["..P..", "..PP.", "..P.P", "..P..", "PPP..", "PPP.."]
let pairedNotes = ["..IIIII", "..I...I", "..I...I", "III.III", "III.III"]

func notes(_ frame: Int) -> Picture {
    var notes = Picture()
    for (shape, offset) in [(singleNote, 0), (pairedNotes, 8)] {
        let progress = (frame + offset) % frameCount
        guard progress < 13 else { continue }
        let sway = Int((sin(Double(progress) / 13 * .pi * 2) * 1.5).rounded())
        notes.stamp(shape, x: 50 + sway + progress / 4, y: 22 - progress * 3 / 2)
    }
    return notes
}

func frame(_ index: Int) -> Picture {
    let bob = index % 8 < 3 ? 1 : 0
    let eyes: Eyes = index == 13 ? .half : index == 14 ? .closed : .open
    let typing = index % 8 < 6
    let leftDown = typing && index % 2 == 0, rightDown = typing && index % 2 == 1
    var picture = Picture()
    picture.place(backHair(bob: bob))
    picture.place(cushion())
    picture.place(body())
    picture.place(head(bob: bob, eyes: eyes, singing: index % 8 < 2))
    picture.place(headphones(bob: bob))
    picture.place(keyboard(pressed: (leftDown ? [21] : []) + (rightDown ? [41] : [])))
    picture.place(arms(leftDown: leftDown, rightDown: rightDown))
    picture.place(notes(index))
    return picture
}

func image(_ picture: Picture) -> CGImage {
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    for (index, color) in picture.pixels.enumerated() where color != "." {
        let rgb = palette[color]!
        bytes[index * 4] = UInt8(rgb >> 16 & 0xFF)
        bytes[index * 4 + 1] = UInt8(rgb >> 8 & 0xFF)
        bytes[index * 4 + 2] = UInt8(rgb & 0xFF)
        bytes[index * 4 + 3] = 255
    }
    let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    return context.makeImage()!
}

func delay(_ index: Int) -> Double {
    index == 13 ? 0.06 : 0.09
}

let defaultOutput = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../Resources/Art/anime-girl.gif").standardized
let output = CommandLine.arguments.count > 1 ? URL(fileURLWithPath: CommandLine.arguments[1]) : defaultOutput
let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.gif.identifier as CFString, frameCount, nil)!
CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
for index in 0..<frameCount {
    let timing = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay(index), kCGImagePropertyGIFUnclampedDelayTime: delay(index)]]
    CGImageDestinationAddImage(destination, image(frame(index)), timing as CFDictionary)
}
guard CGImageDestinationFinalize(destination) else { fatalError("Could not write \(output.path)") }
