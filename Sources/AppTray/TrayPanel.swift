import AppKit
import SwiftUI

/// Top-left corner the tray was dragged to, in screen coordinates, kept across launches; nil puts it under the status item.
final class PanelPosition: ObservableObject {
    private static let key = "trayTopLeft"

    @Published var topLeft: NSPoint? = UserDefaults.standard.string(forKey: PanelPosition.key).map(NSPointFromString) {
        didSet { UserDefaults.standard.set(topLeft.map(NSStringFromPoint), forKey: Self.key) }
    }
}

/// Borderless floating panel used for the tray instead of NSPopover, which closes itself
/// when other apps activate. This panel only closes when AppDelegate orders it out.
final class TrayPanel: NSPanel {
    private weak var anchor: NSStatusBarButton?
    private let position: PanelPosition
    private var resizeObserver: NSObjectProtocol?
    private let onEscape: () -> Void

    init<Content: View>(rootView: Content, anchor: NSStatusBarButton, position: PanelPosition, onEscape: @escaping () -> Void) {
        self.anchor = anchor
        self.position = position
        self.onEscape = onEscape
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let content = rootView
            .background(GlassBackground(cornerRadius: 12))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        contentView = TrayHostingView(rootView: AnyView(content))

        // The grid grows as apps are added; keep the top edge where it is, below the menu bar or where it was dragged.
        resizeObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: self, queue: .main) { [weak self] _ in
            self?.reposition()
        }
    }

    deinit {
        if let resizeObserver { NotificationCenter.default.removeObserver(resizeObserver) }
    }

    override var canBecomeKey: Bool { true }

    /// Esc closes the panel while it is key. Being non-activating, it can be key without activating the app.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53 {
            onEscape()
            return
        }
        super.sendEvent(event)
    }

    func show() {
        setContentSize(contentView?.fittingSize ?? .zero)
        reposition()
        orderFrontRegardless()
        makeKey()
    }

    /// Called when the header's move handle finishes dragging the tray.
    func endMove() {
        position.topLeft = NSPoint(x: frame.minX, y: frame.maxY)
        reposition()
    }

    func resetPosition() {
        position.topLeft = nil
        reposition()
    }

    /// Puts the panel where it was dragged, or centers it under the status item; kept on screen either way.
    func reposition() {
        // A dragged position on a screen that is no longer attached falls back to the status item.
        if let topLeft = position.topLeft,
           let screen = NSScreen.screens.first(where: { $0.frame.insetBy(dx: -1, dy: -1).contains(topLeft) }) {
            let visible = screen.visibleFrame
            let origin = NSPoint(x: min(max(topLeft.x, visible.minX), visible.maxX - frame.width),
                                 y: max(min(topLeft.y, visible.maxY) - frame.height, visible.minY))
            if frame.origin != origin { setFrameOrigin(origin) }
            invalidateShadow()
            return
        }
        guard let button = anchor, let buttonWindow = button.window else { return }
        let buttonFrame = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let visible = (buttonWindow.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        var origin = NSPoint(x: buttonFrame.midX - frame.width / 2, y: buttonFrame.minY - frame.height - 6)
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - frame.width - 8)
        if frame.origin != origin { setFrameOrigin(origin) }
        invalidateShadow()
    }
}

/// Hosting view that keeps tray items from being dropped outside the app. It is the dragging source of SwiftUI's
/// .onDrag, so its operation mask decides which destinations may accept the drag. Outside the app the mask is empty:
/// the desktop, the Trash and other apps refuse the drop, and the tray removes the item on release instead.
/// NSHostingView's NSDraggingSource methods are public but not open, so the override is added through the runtime.
final class TrayHostingView: NSHostingView<AnyView> {
    private typealias MaskFunction = @convention(c) (AnyObject, Selector, NSDraggingSession, NSDraggingContext) -> NSDragOperation

    private static let selector = #selector(NSDraggingSource.draggingSession(_:sourceOperationMaskFor:))

    /// NSHostingView's own implementation, used within the app.
    private static let inheritedMask: MaskFunction? = {
        guard let imp = class_getMethodImplementation(NSHostingView<AnyView>.self, selector) else { return nil }
        return unsafeBitCast(imp, to: MaskFunction.self)
    }()

    private static let installOverride: Void = {
        guard let method = class_getInstanceMethod(NSHostingView<AnyView>.self, selector) else { return }
        let block: @convention(block) (AnyObject, NSDraggingSession, NSDraggingContext) -> NSDragOperation = { view, session, context in
            // No slide back to the tray when nothing accepts the drop: the item is removed on release.
            session.animatesToStartingPositionsOnCancelOrFail = false
            guard context == .withinApplication else { return [] }
            return inheritedMask?(view, selector, session, context) ?? .move
        }
        class_addMethod(TrayHostingView.self, selector, imp_implementationWithBlock(block), method_getTypeEncoding(method))
    }()

    required init(rootView: AnyView) {
        _ = Self.installOverride
        super.init(rootView: rootView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// The system glass material (macOS 26+), falling back to the popover material on older systems.
private struct GlassBackground: NSViewRepresentable {
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSView {
        if #available(macOS 26.0, *) {
            let view = NSGlassEffectView()
            view.style = .regular
            view.cornerRadius = cornerRadius
            return view
        }
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        // Panel loses key when another app is clicked; keep the material from going flat when inactive.
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
