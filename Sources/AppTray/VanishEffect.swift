import AppKit

/// Silent replacement for NSAnimationEffect.poof (which always plays a sound):
/// shows `image` at `point` (screen coordinates), then scales it up and fades it out.
enum VanishEffect {
    private static var windows: Set<NSWindow> = []

    static func show(_ image: NSImage, at point: NSPoint, size: CGFloat = 48) {
        let frame = NSRect(x: point.x - size, y: point.y - size, width: size * 2, height: size * 2)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = .popUpMenu
        window.isReleasedWhenClosed = false

        let content = NSView(frame: NSRect(origin: .zero, size: frame.size))
        content.wantsLayer = true
        window.contentView = content

        let layer = CALayer()
        layer.frame = NSRect(x: size / 2, y: size / 2, width: size, height: size)
        layer.contents = image
        layer.contentsGravity = .resizeAspect
        content.layer?.addSublayer(layer)

        windows.insert(window)
        window.orderFrontRegardless()

        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 1
        scale.toValue = 1.8
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        let group = CAAnimationGroup()
        group.animations = [scale, fade]
        group.duration = 0.3
        group.timingFunction = CAMediaTimingFunction(name: .easeOut)

        CATransaction.begin()
        CATransaction.setCompletionBlock {
            window.orderOut(nil)
            windows.remove(window)
        }
        layer.opacity = 0
        layer.add(group, forKey: "vanish")
        CATransaction.commit()
    }
}
