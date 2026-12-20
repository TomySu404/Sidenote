import AppKit

let dest = URL(fileURLWithPath: ".build/AppIcon.iconset")
try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let size = base * scale
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let g = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.current = g
        g.cgContext.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
        let tile = NSBezierPath(
            roundedRect: CGRect(x: 86, y: 86, width: 852, height: 852), xRadius: 198, yRadius: 198)
        NSColor(srgbRed: 0.66, green: 0.17, blue: 0.095, alpha: 1).setFill()
        tile.fill()
        NSColor(srgbRed: 1, green: 0.967, blue: 0.907, alpha: 1).setFill()
        // The spine and the curved edge of the turning page share one baseline.
        let cover = NSBezierPath()
        cover.move(to: .init(x: 301, y: 220))
        cover.line(to: .init(x: 704, y: 220))
        cover.curve(to: .init(x: 758, y: 274), controlPoint1: .init(x: 741, y: 220), controlPoint2: .init(x: 758, y: 237))
        cover.line(to: .init(x: 758, y: 548))
        cover.curve(to: .init(x: 722, y: 608), controlPoint1: .init(x: 758, y: 578), controlPoint2: .init(x: 746, y: 598))
        cover.line(to: .init(x: 620, y: 650))
        cover.line(to: .init(x: 620, y: 253))
        cover.line(to: .init(x: 369, y: 253))
        cover.close()
        cover.fill()
        let page = NSBezierPath()
        page.move(to: .init(x: 268, y: 285))
        page.line(to: .init(x: 268, y: 602))
        page.curve(to: .init(x: 319, y: 680), controlPoint1: .init(x: 268, y: 643), controlPoint2: .init(x: 283, y: 665))
        page.line(to: .init(x: 568, y: 790))
        page.curve(to: .init(x: 594, y: 773), controlPoint1: .init(x: 586, y: 798), controlPoint2: .init(x: 594, y: 792))
        page.line(to: .init(x: 594, y: 427))
        page.curve(to: .init(x: 548, y: 356), controlPoint1: .init(x: 594, y: 390), controlPoint2: .init(x: 582, y: 371))
        page.line(to: .init(x: 301, y: 250))
        page.curve(to: .init(x: 268, y: 285), controlPoint1: .init(x: 276, y: 240), controlPoint2: .init(x: 268, y: 256))
        page.fill()
        NSGraphicsContext.restoreGraphicsState()
        try rep.representation(using: .png, properties: [:])!.write(
            to: dest.appendingPathComponent("icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"))
    }
}
