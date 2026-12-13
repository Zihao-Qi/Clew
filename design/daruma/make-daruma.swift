// Makes the Daruma badge images (SPEC "Daruma", 2026-12-10) from the app icon's doll and
// the traced words in words/. Run from the repository root:
//   swift design/daruma/make-daruma.swift
// It writes App/Clew/Assets.xcassets/Daruma/<name>.imageset (a PNG and Contents.json).
import AppKit

let root = FileManager.default.currentDirectoryPath
let source = "\(root)/design/app-icon/daruma-source.png"
let words = "\(root)/design/daruma/words"
let out = "\(root)/App/Clew/Assets.xcassets/Daruma"
let width = 300                                   // pixels; the frame is about square

// --- The icon's doll, once: background cut away, the three middle belly stripes painted out.
let src = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: source)))!
let W = src.pixelsWide, H = src.pixelsHigh
var px = [SIMD4<Double>](repeating: .zero, count: W * H)
for y in 0..<H { for x in 0..<W {
    let c = src.colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
    px[y * W + x] = SIMD4(c.redComponent, c.greenComponent, c.blueComponent, 1)
} }
func at(_ x: Int, _ y: Int) -> SIMD4<Double> { px[y * W + x] }
func dist(_ p: SIMD4<Double>, _ q: SIMD4<Double>) -> Double {
    let d = p - q; return (d.x * d.x + d.y * d.y + d.z * d.z).squareRoot()
}
let cream = at(20, 20), red = SIMD4<Double>(0.82, 0.40, 0.23, 1)
var background = [Bool](repeating: false, count: W * H)
var stack = [(0, 0), (W - 1, 0), (0, H - 1), (W - 1, H - 1)]
while let (x, y) = stack.popLast() {
    guard x >= 0, y >= 0, x < W, y < H, !background[y * W + x], dist(at(x, y), cream) < 0.08 else { continue }
    background[y * W + x] = true
    stack += [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]
}
let full = dist(red, cream)
for y in 0..<H { for x in 0..<W {
    let i = y * W + x
    if background[i] { px[i].w = 0; continue }
    var rim = false
    for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1), (2, 0), (-2, 0), (0, 2), (0, -2)] {
        let xx = x + dx, yy = y + dy
        if xx >= 0, yy >= 0, xx < W, yy < H, background[yy * W + xx] { rim = true; break }
    }
    if rim {   // the anti-aliased edge: as opaque as it is far from the cream, its colour kept
        let alpha = min(1, dist(px[i], cream) / full)
        if alpha > 0.05 { let c = (px[i] - cream * (1 - alpha)) / alpha; px[i] = SIMD4(c.x, c.y, c.z, alpha) } else { px[i].w = 0 }
    }
} }
func isGold(_ p: SIMD4<Double>) -> Bool { p.y > 0.44 && p.x > 0.6 && p.w > 0.5 }
let stripeRows = 585...840
for y in stripeRows {
    var x = 352
    while x <= 672 {
        if isGold(at(x, y)) {
            var e = x; while e < 672, isGold(at(e + 1, y)) { e += 1 }
            let l = max(0, x - 3), r = min(W - 1, e + 3)
            let pl = at(l, y), pr = at(r, y)
            if !isGold(pl), !isGold(pr) {
                for xx in l...r { let t = Double(xx - l) / Double(max(1, r - l)); px[y * W + xx] = pl * (1 - t) + pr * t }
            }
            x = e + 4
        } else { x += 1 }
    }
}

// --- The badge face (option C). Source pixels, y down. Pull the lower edge up 62 px,
// the crown only about 9. The eye rings and the blank-eye mask share the same centres.
let lift = 62.0, faceWidth = 0.926, faceHeight = 0.836
func raised(_ y: Double) -> Double { 595 - lift + (y - 595) * faceHeight }
let eyeOffset = 115 * faceWidth
let eyes = [CGPoint(x: 512 + eyeOffset, y: raised(406)), CGPoint(x: 512 - eyeOffset, y: raised(405))]

func liftFace() {
    let original = px
    func sample(_ x: Double, _ y: Double) -> SIMD4<Double> {
        let i = Int(y) * W + Int(x), a = x - floor(x), b = y - floor(y)
        let p = original[i] * (1 - a) + original[i + 1] * a
        let q = original[i + W] * (1 - a) + original[i + W + 1] * a
        return p * (1 - b) + q * b
    }
    func fade(_ value: Double) -> Double {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }
    for row in 225..<619 { for col in 215..<809 {
        let x = Double(col), y = Double(row), dx = abs(x - 512), i = row * W + col
        // Feather into the painted hood before the outline, and stop above the side stripes.
        let mask = fade((297 - dx) / 23) * fade((y - 225) / 16) * fade((285 - dx - max(0, 380 - y) * 0.65) / 17)
        let end = 602 + 17 * fade((237 - dx) / 24)
        guard mask > 0, y < end, original[i].w == 1 else { continue }

        // Sample backwards. Inside each gold ring use the width scale on both axes.
        let u = 512 + (x - 512) / faceWidth, v = 595 + (y - raised(595)) / faceHeight
        let eye = eyes[x < 512 ? 1 : 0]
        let radius = hypot(dx - eyeOffset, y - eye.y) / faceWidth
        let roundness = fade((88 - radius) / 27)
        let eyeRow = (x < 512 ? 405.0 : 406.0) + (y - eye.y) / faceWidth
        let dy = (min(v, 601) - y) * (1 - roundness) + (eyeRow - y) * roundness
        let face = sample(x + (u - x) * mask, y + dy * mask)

        // Fill the space left behind with the original paint just below the face.
        let under = 600 + (y - 600 + lift) * (end - 600) / (end - 600 + lift)
        let belly = sample(x, y + (under - y) * mask)
        let blend = fade((y - raised(596)) / 7)
        let color = face * (1 - blend) + belly * blend
        if color.w > 0.999999 { px[i] = SIMD4(color.x, color.y, color.z, 1) }
    } }
}
liftFace()

// --- Where the character may go: below the face (every pixel reached from its middle
// without crossing the red paint), between the gold stripes left on the belly, and not
// down at the doll's foot (user, 2026-12-10: as big as it can be, never touching the face,
// not too low).
func isPaint(_ p: SIMD4<Double>) -> Bool { p.x - p.y > 0.25 && p.w > 0.5 }
var inFace = [Bool](repeating: false, count: W * H)
var reach = [(512, 330)]
var faceBottom = 0
while let (x, y) = reach.popLast() {
    guard x >= 0, y >= 0, x < W, y < H, !inFace[y * W + x], !isPaint(at(x, y)), px[y * W + x].w > 0 else { continue }
    inFace[y * W + x] = true
    faceBottom = max(faceBottom, y)
    reach += [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]
}
let wordTop = faceBottom + 16, wordBottom = 812        // rows, from the top of the source
var wordLeft = 0, wordRight = W
for y in wordTop...wordBottom {                         // the stripes nearest the middle, less 10 px
    if let l = (330..<512).last(where: { isGold(at($0, y)) }) { wordLeft = max(wordLeft, l + 10) }
    if let r = (512..<700).first(where: { isGold(at($0, y)) }) { wordRight = min(wordRight, r - 10) }
}
let wordBox = CGRect(x: wordLeft, y: H - wordBottom, width: wordRight - wordLeft, height: wordBottom - wordTop)
print("the character's room: x \(wordLeft)–\(wordRight), y \(wordTop)–\(wordBottom) from the top")

// --- A colour per kind: the red paint recoloured, its shading kept.
func luminance(_ p: SIMD4<Double>) -> Double { 0.3 * p.x + 0.59 * p.y + 0.11 * p.z }
func doll(body: SIMD4<Double>?, darkerStripes: Bool) -> CGImage {
    var o = px
    for i in 0..<(W * H) where o[i].w > 0 {
        let p = o[i]
        // On a gold doll the gold stripes would vanish: they are painted a darker gold.
        // Only below the face: its blended lower edge looks gold too (a dark line, user).
        if darkerStripes, stripeRows.contains(i / W), i / W > faceBottom + 4, isGold(p) {
            o[i] = SIMD4(0.62, 0.45, 0.18, p.w); continue
        }
        if let body {
            let t = max(0, min(1, (p.x - p.y - 0.10) / 0.30))     // how much of it is the red paint
            if t > 0 {
                var c = body * (luminance(p) / luminance(red)); c.w = p.w
                o[i] = p * (1 - t) + c * t; o[i].w = p.w
                continue
            }
        }
    }
    var bytes = [UInt8](repeating: 0, count: W * H * 4)
    for i in 0..<(W * H) {
        let p = o[i], a = max(0, min(1, p.w))
        for (k, v) in [p.x, p.y, p.z].enumerated() { bytes[i * 4 + k] = UInt8(max(0, min(255, v * a * 255))) }
        bytes[i * 4 + 3] = UInt8(a * 255)
    }
    return CGContext(data: &bytes, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
                     space: CGColorSpace(name: CGColorSpace.sRGB)!,
                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
}

// --- The words: traced paths in a unit square, y up ("M x y L x y … Z").
func path(_ name: String) -> CGPath {
    let text = try! String(contentsOfFile: "\(words)/\(name).path", encoding: .utf8)
    let p = CGMutablePath(), scanner = Scanner(string: text)
    scanner.charactersToBeSkipped = CharacterSet(charactersIn: " \n")
    while !scanner.isAtEnd {
        guard let c = scanner.scanCharacter() else { break }
        if c == "M" || c == "L" {
            let x = scanner.scanDouble()!, y = scanner.scanDouble()!
            if c == "M" { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
        } else if c == "Z" { p.closeSubpath() }
    }
    return p
}
func fitted(_ path: CGPath, in box: CGRect) -> CGPath {
    let b = path.boundingBoxOfPath, s = min(box.width / b.width, box.height / b.height)
    var t = CGAffineTransform(translationX: box.midX, y: box.midY).scaledBy(x: s, y: s).translatedBy(x: -b.midX, y: -b.midY)
    return path.copy(using: &t)!
}

let gold = CGColor(red: 0.80, green: 0.66, blue: 0.43, alpha: 1)
let deepRed = CGColor(red: 0.62, green: 0.12, blue: 0.08, alpha: 1)
let faceCream = CGColor(red: 0.97, green: 0.93, blue: 0.83, alpha: 1)
// The whole doll with a little room, in the source (y up); it spans x 172–851, y 170–853
// from the top. The first crop was tighter and cut its sides (user, 2026-12-10).
let crop = CGRect(x: 160, y: 1024 - 866, width: 704, height: 708)

func render(_ name: String, base: CGImage, glyph: String, word: CGColor, paintedEyes: Int) {
    let height = Int((Double(width) * crop.height / crop.width).rounded())
    let g = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    g.interpolationQuality = .high
    let s = CGFloat(width) / crop.width
    g.scaleBy(x: s, y: s); g.translateBy(x: -crop.minX, y: -crop.minY)
    g.draw(base, in: CGRect(x: 0, y: 0, width: W, height: H))
    // Eyes: the doll's left eye (the viewer's right) is painted first; a blank eye is the
    // face's cream inside its gold ring.
    for eye in eyes.dropFirst(paintedEyes) {
        let r = 47.5 * faceWidth
        g.setFillColor(faceCream)
        g.fillEllipse(in: CGRect(x: eye.x - r, y: CGFloat(H) - eye.y - r, width: 2 * r, height: 2 * r))
    }
    let glyphPath = fitted(path(glyph), in: wordBox)
    precondition(glyphPath.boundingBoxOfPath.maxY < CGFloat(H - faceBottom), "\(name): the character touches the face")
    g.addPath(glyphPath); g.setFillColor(word); g.fillPath(using: .evenOdd)
    let image = g.makeImage()!
    let dir = "\(out)/\(name).imageset"
    try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let rep = NSBitmapImageRep(cgImage: image)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    let contents = """
    {
      "images" : [ { "filename" : "\(name).png", "idiom" : "universal" } ],
      "info" : { "author" : "xcode", "version" : 1 }
    }

    """
    try! contents.write(toFile: "\(dir)/Contents.json", atomically: true, encoding: .utf8)
}

try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
try! """
{
  "info" : { "author" : "xcode", "version" : 1 },
  "properties" : { "provides-namespace" : true }
}

""".write(toFile: "\(out)/Contents.json", atomically: true, encoding: .utf8)

let redDoll = doll(body: nil, darkerStripes: false)
let blue = doll(body: SIMD4(0.20, 0.36, 0.62, 1), darkerStripes: false)
let green = doll(body: SIMD4(0.22, 0.50, 0.36, 1), darkerStripes: false)
let goldDoll = doll(body: SIMD4(0.88, 0.70, 0.30, 1), darkerStripes: true)
let black = doll(body: SIMD4(0.22, 0.21, 0.22, 1), darkerStripes: false)
let purple = doll(body: SIMD4(0.33, 0.21, 0.46, 1), darkerStripes: false)
let white = doll(body: SIMD4(0.95, 0.93, 0.89, 1), darkerStripes: true)
let ink = CGColor(red: 0.13, green: 0.12, blue: 0.12, alpha: 1)

// One character each (user, 2026-12-10).
render("done-1", base: redDoll, glyph: "chuxin-1", word: gold, paintedEyes: 2)
render("done-10", base: redDoll, glyph: "shi", word: gold, paintedEyes: 2)
render("done-100", base: redDoll, glyph: "bai", word: gold, paintedEyes: 2)
render("done-500", base: redDoll, glyph: "deng", word: gold, paintedEyes: 2)
render("done-1000", base: redDoll, glyph: "qian", word: gold, paintedEyes: 2)
render("done-5000", base: redDoll, glyph: "yuan", word: gold, paintedEyes: 2)
render("done-10000", base: redDoll, glyph: "wan", word: gold, paintedEyes: 2)
render("goal-round", base: blue, glyph: "dacheng-2", word: gold, paintedEyes: 2)
render("goal-round-begun", base: blue, glyph: "dacheng-2", word: gold, paintedEyes: 1)
render("habit-7", base: green, glyph: "qi", word: gold, paintedEyes: 2)
render("habit-30", base: green, glyph: "hengxin-1", word: gold, paintedEyes: 2)
render("habit-100", base: green, glyph: "chang", word: gold, paintedEyes: 2)
render("habit-365", base: green, glyph: "nian", word: gold, paintedEyes: 2)
render("days-all-done-10", base: goldDoll, glyph: "fu", word: deepRed, paintedEyes: 2)
render("days-all-done-100", base: goldDoll, glyph: "he", word: deepRed, paintedEyes: 2)
render("days-all-done-365", base: goldDoll, glyph: "sui", word: deepRed, paintedEyes: 2)
render("goal-rounds-10", base: black, glyph: "mantang-1", word: gold, paintedEyes: 2)
render("goal-rounds-50", base: black, glyph: "da", word: gold, paintedEyes: 2)
render("goal-rounds-100", base: black, glyph: "gong", word: gold, paintedEyes: 2)
render("active-days-1000", base: purple, glyph: "yong", word: gold, paintedEyes: 2)
// 省, white with the word in ink (user, 2026-12-13): 歐陽詢 for 30, 宋高宗 for 100.
render("looked-back-30", base: white, glyph: "xing-ouyang", word: ink, paintedEyes: 2)
render("looked-back-100", base: white, glyph: "xing-gaozong", word: ink, paintedEyes: 2)
print("Wrote \(out)")
