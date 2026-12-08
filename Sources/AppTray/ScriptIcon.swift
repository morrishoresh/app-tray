import AppKit

/// Icon for scripts in the tray: a small terminal window showing a prompt (or the AppleScript
/// symbol), labeled with the file extension. Drawn on a 1024-unit canvas like an app icon.
enum ScriptIcon {
    private static var cache: [String: NSImage] = [:]

    static func make(for url: URL) -> NSImage {
        let label = url.pathExtension.uppercased()
        let appleScript = TrayItem.isAppleScript(url)
        let key = "\(label)|\(appleScript)"
        if let cached = cache[key] { return cached }

        let image = NSImage(size: NSSize(width: 1024, height: 1024), flipped: false) { _ in
            draw(label: label, appleScript: appleScript)
            return true
        }
        cache[key] = image
        return image
    }

    private static func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    private static func draw(label: String, appleScript: Bool) {
        // Window body with drop shadow.
        let body = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
        shadow.shadowOffset = NSSize(width: 0, height: -10)
        shadow.shadowBlurRadius = 24
        shadow.set()
        color(0x1E222B).setFill()
        body.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting: color(0x3A4150), ending: color(0x15181F))!.draw(in: body, angle: -90)

        // Title bar with traffic lights.
        NSGraphicsContext.saveGraphicsState()
        body.addClip()
        color(0xFFFFFF, 0.08).setFill()
        NSRect(x: 100, y: 784, width: 824, height: 140).fill()
        color(0x000000, 0.35).setFill()
        NSRect(x: 100, y: 780, width: 824, height: 4).fill()
        NSGraphicsContext.restoreGraphicsState()
        for (index, hex) in [UInt32(0xFF5F57), 0xFEBC2E, 0x28C840].enumerated() {
            color(hex).setFill()
            NSBezierPath(ovalIn: NSRect(x: 190 + CGFloat(index) * 80, y: 826, width: 56, height: 56)).fill()
        }

        // Content: prompt, or the AppleScript symbol.
        let accent = appleScript ? color(0xB9A4FF) : color(0x5BE38A)
        if appleScript, let symbol = symbolImage("applescript.fill", color: accent, pointSize: 340) {
            let size = symbol.size
            symbol.draw(in: NSRect(x: 512 - size.width / 2, y: label.isEmpty ? 440 - size.height / 2 : 530 - size.height / 2,
                                   width: size.width, height: size.height))
        } else {
            let prompt = NSAttributedString(string: ">_", attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 300, weight: .bold),
                .foregroundColor: accent,
            ])
            let size = prompt.size()
            prompt.draw(at: NSPoint(x: 200, y: (label.isEmpty ? 440 : 530) - size.height / 2))
        }

        // Extension label.
        guard !label.isEmpty else { return }
        let text = NSAttributedString(string: label, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: label.count > 5 ? 90 : 120, weight: .semibold),
            .foregroundColor: color(0xFFFFFF, 0.55),
        ])
        let size = text.size()
        text.draw(at: NSPoint(x: 512 - size.width / 2, y: 170))
    }

    private static func symbolImage(_ name: String, color: NSColor, pointSize: CGFloat) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
    }
}
