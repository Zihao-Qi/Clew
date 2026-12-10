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

// --- A colour per kind: the red paint recoloured, its shading kept.
func luminance(_ p: SIMD4<Double>) -> Double { 0.3 * p.x + 0.59 * p.y + 0.11 * p.z }
func doll(body: SIMD4<Double>?, darkerStripes: Bool) -> CGImage {
    var o = px
    for i in 0..<(W * H) where o[i].w > 0 {
        let p = o[i]
        // On a gold doll the gold stripes would vanish: they are painted a darker gold.
        if darkerStripes, stripeRows.contains(i / W), isGold(p) {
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
// The doll is shown smaller than before (64 pt for 704 source pixels, was 72 for 644); the
// word is drawn this much larger on the belly so it keeps its size on screen (user).
let wordScale: CGFloat = (72.0 / 644) / (64.0 / 704)

func render(_ name: String, base: CGImage, glyphs: [String], word: CGColor, paintedEyes: Int) {
    let height = Int((Double(width) * crop.height / crop.width).rounded())
    let g = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    g.interpolationQuality = .high
    let s = CGFloat(width) / crop.width
    g.scaleBy(x: s, y: s); g.translateBy(x: -crop.minX, y: -crop.minY)
    g.draw(base, in: CGRect(x: 0, y: 0, width: W, height: H))
    // The word across the belly; the first of two characters a little higher and larger (user).
    let belly = CGRect(x: 385, y: 1024 - 805, width: 255, height: 190)
        .insetBy(dx: -255 * (wordScale - 1) / 2, dy: -190 * (wordScale - 1) / 2)
        .offsetBy(dx: 0, dy: 16)   // grown, it sits a little higher, clear of the doll's foot
    let n = CGFloat(glyphs.count)
    for (i, glyph) in glyphs.enumerated() {
        let cw = belly.width / n
        var cell = CGRect(x: belly.minX + cw * CGFloat(i), y: belly.minY, width: cw, height: belly.height).insetBy(dx: cw * 0.06, dy: 6)
        if n > 1 && i == 0 { cell = cell.insetBy(dx: -cell.width * 0.04, dy: -cell.height * 0.04).offsetBy(dx: 0, dy: belly.height * 0.06) }
        g.addPath(fitted(path(glyph), in: cell)); g.setFillColor(word); g.fillPath(using: .evenOdd)
    }
    // Eyes: the doll's left eye (the viewer's right) is painted first; a blank eye is the
    // face's cream inside its gold ring.
    for (i, c) in [CGPoint(x: 627, y: 1024 - 406), CGPoint(x: 397, y: 1024 - 405)].enumerated() where i >= paintedEyes {
        g.setFillColor(faceCream); g.fillEllipse(in: CGRect(x: c.x - 47.5, y: c.y - 47.5, width: 95, height: 95))
    }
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

render("done-1", base: redDoll, glyphs: ["chuxin-1", "chuxin-2"], word: gold, paintedEyes: 2)
render("done-10", base: redDoll, glyphs: ["qibu-1", "qibu-2"], word: gold, paintedEyes: 2)
render("done-100", base: redDoll, glyphs: ["bai"], word: gold, paintedEyes: 2)
render("done-1000", base: redDoll, glyphs: ["qian"], word: gold, paintedEyes: 2)
render("done-10000", base: redDoll, glyphs: ["wan"], word: gold, paintedEyes: 2)
render("goal-round", base: blue, glyphs: ["dacheng-1", "dacheng-2"], word: gold, paintedEyes: 2)
render("goal-round-begun", base: blue, glyphs: ["dacheng-1", "dacheng-2"], word: gold, paintedEyes: 1)
render("habit-30", base: green, glyphs: ["hengxin-1", "hengxin-2"], word: gold, paintedEyes: 2)
render("habit-365", base: green, glyphs: ["nian"], word: gold, paintedEyes: 2)
render("days-all-done-10", base: goldDoll, glyphs: ["fu"], word: deepRed, paintedEyes: 2)
render("goal-rounds-10", base: black, glyphs: ["mantang-1", "mantang-2"], word: gold, paintedEyes: 2)
print("Wrote \(out)")
