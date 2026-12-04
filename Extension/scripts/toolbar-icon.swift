// Appended to App/Clew/DarumaImage.swift by toolbar-icon.sh (its drawing is private to that file).
// The menu-bar daruma in the app icon's colours, transparent around it: render <stage> <pixels> <out.png>
extension DarumaImage {
    static func drawInColour(stage: Int) {
        let red = NSColor(srgbRed: 0.80, green: 0.29, blue: 0.18, alpha: 1)
        let cream = NSColor(srgbRed: 0.97, green: 0.93, blue: 0.84, alpha: 1)
        let ink = NSColor(srgbRed: 0.16, green: 0.13, blue: 0.12, alpha: 1)
        red.setFill(); darumaBodyPath().fill()
        cream.setFill(); darumaFaceWindowPath().fill()
        cream.setStroke(); for stripe in darumaBellyStripePaths() { stripe.stroke() }
        ink.setFill(); ink.setStroke()
        darumaBrowPath(stage: stage, mirrored: false).stroke()
        darumaBrowPath(stage: stage, mirrored: true).stroke()
        drawDarumaEye(center: NSPoint(x: 5.50, y: 6.55), painted: stage == 5)
        drawDarumaEye(center: NSPoint(x: 10.50, y: 6.55), painted: stage >= 2)
        drawDarumaMouth(stage: stage)
    }
}

@MainActor func render() {
    let args = CommandLine.arguments
    let stage = Int(args[1])!, px = Int(args[2])!, out = args[3]
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    // Flipped, as the menu-bar image is drawn, on its 16-point grid.
    context.cgContext.translateBy(x: 0, y: CGFloat(px))
    context.cgContext.scaleBy(x: CGFloat(px) / 16, y: -CGFloat(px) / 16)
    DarumaImage.drawInColour(stage: stage)
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
}
MainActor.assumeIsolated { render() }
