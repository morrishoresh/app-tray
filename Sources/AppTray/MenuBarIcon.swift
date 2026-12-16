import AppKit

/// Menu-bar template image: two app icons fanned out of a tray.
enum MenuBarIcon {
    static func make() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            NSColor.black.setStroke()
            NSColor.black.setFill()

            /// Rounded square centered at `center`, rotated by `degrees`; filled solid or outlined,
            /// erasing what is behind it either way.
            func icon(at center: NSPoint, degrees: CGFloat, solid: Bool) {
                context.saveGState()
                context.translateBy(x: center.x, y: center.y)
                context.rotate(by: degrees * .pi / 180)
                let path = NSBezierPath(roundedRect: NSRect(x: -3.3, y: -3.3, width: 6.6, height: 6.6), xRadius: 1.9, yRadius: 1.9)
                context.setBlendMode(.clear)
                path.lineWidth = 1.8
                path.stroke()
                path.fill()
                context.setBlendMode(.normal)
                if solid {
                    path.fill()
                } else {
                    path.lineWidth = 1.3
                    path.stroke()
                }
                context.restoreGState()
            }
            icon(at: NSPoint(x: 6.6, y: 11.4), degrees: 14, solid: false)
            icon(at: NSPoint(x: 11.4, y: 10.6), degrees: -8, solid: true)

            // Tray: erase behind it, then a rounded U holding the icons.
            let trayBody = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 1.2, width: 15, height: 5.6), xRadius: 2.2, yRadius: 2.2)
            context.setBlendMode(.clear)
            trayBody.fill()
            context.setBlendMode(.normal)
            let tray = NSBezierPath()
            tray.move(to: NSPoint(x: 2, y: 7))
            tray.line(to: NSPoint(x: 2, y: 4))
            tray.appendArc(withCenter: NSPoint(x: 4.5, y: 4), radius: 2.5, startAngle: 180, endAngle: 270)
            tray.line(to: NSPoint(x: 13.5, y: 1.5))
            tray.appendArc(withCenter: NSPoint(x: 13.5, y: 4), radius: 2.5, startAngle: 270, endAngle: 360)
            tray.line(to: NSPoint(x: 16, y: 7))
            tray.line(to: NSPoint(x: 2, y: 7))
            tray.lineWidth = 1.5
            tray.lineCapStyle = .round
            tray.lineJoinStyle = .round
            tray.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "AppTray"
        return image
    }
}
