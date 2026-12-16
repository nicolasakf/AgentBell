import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let width = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: width,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = context
        let g = context.cgContext
        g.scaleBy(x: CGFloat(width)/1024, y: CGFloat(width)/1024)
        let shape = NSBezierPath(roundedRect: NSRect(x: 98, y: 98, width: 828, height: 828),
                                 xRadius: 194, yRadius: 194)
        g.saveGState()
        g.setShadow(offset: CGSize(width: 0, height: -14), blur: 24, color: NSColor.black.withAlphaComponent(0.3).cgColor)
        NSColor.black.setFill()
        shape.fill()
        g.restoreGState()
        NSGradient(starting: NSColor(srgbRed: 0.20, green: 0.28, blue: 0.67, alpha: 1),
                   ending: NSColor(srgbRed: 0.11, green: 0.12, blue: 0.29, alpha: 1))!.draw(in: shape, angle: -75)
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: 434, y: 238, width: 156, height: 150)).fill()
        let bell = NSBezierPath()
        bell.move(to: NSPoint(x: 300, y: 353))
        bell.curve(to: NSPoint(x: 268, y: 422), controlPoint1: NSPoint(x: 252, y: 353), controlPoint2: NSPoint(x: 239, y: 393))
        bell.curve(to: NSPoint(x: 323, y: 569), controlPoint1: NSPoint(x: 315, y: 469), controlPoint2: NSPoint(x: 323, y: 508))
        bell.curve(to: NSPoint(x: 701, y: 569), controlPoint1: NSPoint(x: 323, y: 827), controlPoint2: NSPoint(x: 701, y: 827))
        bell.curve(to: NSPoint(x: 756, y: 422), controlPoint1: NSPoint(x: 701, y: 508), controlPoint2: NSPoint(x: 709, y: 469))
        bell.curve(to: NSPoint(x: 724, y: 353), controlPoint1: NSPoint(x: 785, y: 393), controlPoint2: NSPoint(x: 772, y: 353))
        bell.close()
        bell.fill()
        NSColor(srgbRed: 0.17, green: 0.21, blue: 0.48, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 557, y: 552, width: 260, height: 260)).fill()
        NSColor(srgbRed: 1, green: 0.60, blue: 0.19, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(x: 587, y: 582, width: 200, height: 200)).fill()
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        try bitmap.representation(using: .png, properties: [:])!.write(
            to: output.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
