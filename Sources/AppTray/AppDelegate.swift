import AppKit
import ServiceManagement
import SwiftUI

/// Menu bar item that accepts dragged .app bundles and scripts and shows them in a tray panel.
/// Dragging-destination callbacks arrive via the status bar window's delegate.
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var panel: TrayPanel?
    private let position = PanelPosition()
    private let store = AppStore()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "tray.full", accessibilityDescription: "AppTray")
            button.action = #selector(toggleTray(_:))
            button.target = self
            button.window?.registerForDraggedTypes([.fileURL])
            button.window?.delegate = self
        }
        enableLaunchAtLoginOnFirstRun()
    }

    private func enableLaunchAtLoginOnFirstRun() {
        let key = "didSetUpLaunchAtLogin"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        try? SMAppService.mainApp.register()
    }

    // MARK: - Tray

    /// The tray closes when the status item is clicked, Esc is pressed, Close is clicked or an item is opened from it,
    /// but not when another app is activated.
    @objc private func toggleTray(_ sender: NSStatusBarButton) {
        if panel != nil {
            closeTray()
            return
        }
        // Fresh content each time so the launch-at-login state is current.
        let panel = TrayPanel(
            rootView: TrayView(
                store: store,
                position: position,
                onOpen: { [weak self] url in self?.open(url) },
                onClose: { [weak self] in self?.closeTray() },
                onResetPosition: { [weak self] in self?.panel?.resetPosition() },
                trayFrame: { [weak self] in self?.panel?.frame }
            ),
            anchor: sender,
            position: position,
            onEscape: { [weak self] in self?.closeTray() }
        )
        panel.show()
        self.panel = panel
    }

    private func closeTray() {
        panel?.orderOut(nil)
        panel = nil
    }

    private func open(_ url: URL) {
        closeTray()
        TrayItem.open(url)
    }

    // MARK: - Drag and drop onto the status item

    private func trayURLs(from info: NSDraggingInfo) -> [URL] {
        let urls = info.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []
        return urls.filter(TrayItem.isAccepted)
    }

    func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !trayURLs(from: sender).isEmpty else { return [] }
        statusItem.button?.highlight(true)
        return .copy
    }

    func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        trayURLs(from: sender).isEmpty ? [] : .copy
    }

    func draggingExited(_ sender: NSDraggingInfo?) {
        statusItem.button?.highlight(false)
    }

    func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        statusItem.button?.highlight(false)
        let urls = trayURLs(from: sender)
        urls.forEach { store.add($0) }
        return !urls.isEmpty
    }
}
