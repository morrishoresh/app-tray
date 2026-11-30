import AppKit

// Usage: icon-renderer <output.iconset> [preview.png]

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

/// Draws the icon on a 1024-unit canvas scaled to `side` pixels.
func drawIcon(side: CGFloat) {
    let transform = NSAffineTransform()
    transform.scale(by: side / 1024)
    transform.concat()

    // Body with drop shadow.
    let body = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
    shadow.shadowOffset = NSSize(width: 0, height: -10 * side / 1024)
    shadow.shadowBlurRadius = 24 * side / 1024
    shadow.set()
    color(0x3A4FC7).setFill()
    body.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: color(0x6A9BF4), ending: color(0x3B44B8))!.draw(in: body, angle: -90)

    // Back rim of the tray, behind the tiles.
    color(0x1E2A80, 0.55).setFill()
    NSBezierPath(roundedRect: NSRect(x: 222, y: 440, width: 580, height: 60), xRadius: 30, yRadius: 30).fill()

    // App tiles standing in the tray.
    let tiles: [(x: CGFloat, y: CGFloat, angle: CGFloat, top: UInt32, bottom: UInt32)] = [
        (250, 430, 8, 0xFFB861, 0xFF7A2F),
        (412, 480, 0, 0x6FE3A0, 0x1FB86A),
        (574, 430, -8, 0xFF8FA6, 0xF0476A),
    ]
    for tile in tiles {
        NSGraphicsContext.saveGraphicsState()
        let rotate = NSAffineTransform()
        rotate.translateX(by: tile.x + 100, yBy: tile.y + 100)
        rotate.rotate(byDegrees: tile.angle)
        rotate.translateX(by: -100, yBy: -100)
        rotate.concat()
        let rect = NSRect(x: 0, y: 0, width: 200, height: 200)
        let path = NSBezierPath(roundedRect: rect, xRadius: 46, yRadius: 46)
        let tileShadow = NSShadow()
        tileShadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
        tileShadow.shadowOffset = NSSize(width: 0, height: -6 * side / 1024)
        tileShadow.shadowBlurRadius = 14 * side / 1024
        tileShadow.set()
        color(tile.bottom).setFill()
        path.fill()
        NSShadow().set()
        NSGradient(starting: color(tile.top), ending: color(tile.bottom))!.draw(in: path, angle: -90)
        // Simple glyph: a white circle inside each tile.
        NSColor.white.withAlphaComponent(0.9).setFill()
        NSBezierPath(ovalIn: NSRect(x: 64, y: 64, width: 72, height: 72)).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    // Front of the tray, covering the bottom of the tiles.
    let front = NSBezierPath()
    front.move(to: NSPoint(x: 196, y: 500))
    front.line(to: NSPoint(x: 828, y: 500))
    front.curve(to: NSPoint(x: 792, y: 300), controlPoint1: NSPoint(x: 820, y: 420), controlPoint2: NSPoint(x: 810, y: 330))
    front.curve(to: NSPoint(x: 232, y: 300), controlPoint1: NSPoint(x: 700, y: 268), controlPoint2: NSPoint(x: 324, y: 268))
    front.curve(to: NSPoint(x: 196, y: 500), controlPoint1: NSPoint(x: 214, y: 330), controlPoint2: NSPoint(x: 204, y: 420))
    front.close()
    NSGraphicsContext.saveGraphicsState()
    let trayShadow = NSShadow()
    trayShadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
    trayShadow.shadowOffset = NSSize(width: 0, height: -8 * side / 1024)
    trayShadow.shadowBlurRadius = 20 * side / 1024
    trayShadow.set()
    color(0xE6EAF5).setFill()
    front.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: color(0xFFFFFF), ending: color(0xD5DCEE))!.draw(in: front, angle: -90)
}

func renderPNG(pixels: Int, to url: URL) throws {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    drawIcon(side: CGFloat(pixels))
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: url)
}

let args = CommandLine.arguments
guard args.count >= 2 else {
    FileHandle.standardError.write("usage: icon-renderer <output.iconset> [preview.png]\n".data(using: .utf8)!)
    exit(2)
}
let out = URL(fileURLWithPath: args[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let name = factor == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        try renderPNG(pixels: points * factor, to: out.appendingPathComponent(name))
    }
}
if args.count >= 3 {
    try renderPNG(pixels: 512, to: URL(fileURLWithPath: args[2]))
}
