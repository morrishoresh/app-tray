import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

/// View state held in ObservableObjects: @State is a macro whose plugin ships only with Xcode,
/// not the Command Line Tools that build.sh uses.
final class TrayState: ObservableObject {
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var dropTargeted = false
    /// App being dragged to a new position within the tray.
    @Published var dragging: URL?

    private var releaseTimer: Timer?

    /// SwiftUI has no drag-ended callback, so poll the mouse button and call `handler` when it is released.
    func onMouseRelease(_ handler: @escaping () -> Void) {
        releaseTimer?.invalidate()
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] timer in
            guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
            timer.invalidate()
            self?.releaseTimer = nil
            handler()
        }
        RunLoop.main.add(timer, forMode: .common)
        releaseTimer = timer
    }
}

/// Pasteboard type for reordering. Visible only to this process, so other apps
/// (e.g. Finder making a text clipping) never accept the drop.
let trayItemType = UTType(exportedAs: "com.morrishoresh.AppTray.item")

private final class HoverState: ObservableObject {
    @Published var hovering = false
}

/// Bundle identifiers of running apps, for the dot under their icons.
private final class RunningApps: ObservableObject {
    @Published private(set) var bundleIDs: Set<String> = []
    private var observers: [NSObjectProtocol] = []

    init() {
        refresh()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.refresh() })
        }
    }

    deinit {
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
    }

    func isRunning(_ url: URL) -> Bool {
        guard let id = Bundle(url: url)?.bundleIdentifier else { return false }
        return bundleIDs.contains(id)
    }

    private func refresh() {
        bundleIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }
}

/// Grid of added apps and scripts shown in the tray panel.
struct TrayView: View {
    @ObservedObject var store: AppStore
    let position: PanelPosition
    let onOpen: (URL) -> Void
    let onClose: () -> Void
    /// Puts the tray back under the status item after it was dragged elsewhere.
    let onResetPosition: () -> Void
    /// Screen frame of the tray's window, to tell whether a drag was released outside it.
    let trayFrame: () -> NSRect?

    @StateObject private var state = TrayState()
    @StateObject private var running = RunningApps()

    private static let columns = 4
    private static let cellSize = CGSize(width: 84, height: 96)

    var body: some View {
        let apps = store.apps
        VStack(spacing: 0) {
            TrayHeader(position: position, onClose: onClose, onResetPosition: onResetPosition)
            if apps.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "plus.app")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(state.dropTargeted ? Color.accentColor : Color.secondary)
                    Text("Drag apps or scripts here or onto the menu bar icon")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 140)
                // Drop zone; the tray-wide drop highlight replaces it while a drag is over the tray.
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.04)))
                        .opacity(state.dropTargeted ? 0 : 1)
                )
                .padding(12)
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.fixed(Self.cellSize.width), spacing: 4), count: Self.columns),
                        spacing: 4
                    ) {
                        ForEach(apps, id: \.self) { url in
                            AppCell(url: url, running: running.isRunning(url), dragged: state.dragging == url,
                                    open: { onOpen(url) }, remove: { store.remove(url) })
                                .onDrag { beginDrag(url) }
                                .onDrop(of: [trayItemType, .fileURL], delegate: GridDropDelegate(target: url, store: store, state: state))
                        }
                    }
                    .padding(12)
                }
                .frame(height: gridHeight(count: apps.count))
                // Drops between cells. The grid's drop targets hide the outer .onDrop, so handle both kinds here.
                .onDrop(of: [trayItemType, .fileURL], isTargeted: nil) { providers in
                    if state.dragging != nil {
                        state.dragging = nil
                        return true
                    }
                    return addApps(from: providers, before: nil, store: store)
                }
            }

            Divider()

            HStack {
                Toggle("Launch at Login", isOn: $state.launchAtLogin)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .onChange(of: state.launchAtLogin, perform: setLaunchAtLogin)
                Spacer()
                if !apps.isEmpty {
                    Text("Drag out to remove")
                        .foregroundStyle(.tertiary)
                }
                Button("Quit") {
                    // Quitting while the tray is open can leave the auto-hidden Dock unable to slide in, so it closes first.
                    onClose()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { NSApp.terminate(nil) }
                }
            }
            .font(.caption)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(width: CGFloat(Self.columns) * (Self.cellSize.width + 4) + 20)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.accentColor.opacity(0.08))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [7, 4])))
                .shadow(color: Color.accentColor.opacity(0.5), radius: 6)
                .padding(5)
                .opacity(state.dropTargeted ? 1 : 0)
                .allowsHitTesting(false)
                .animation(.easeOut(duration: 0.15), value: state.dropTargeted)
        )
        .onDrop(of: [.fileURL], isTargeted: $state.dropTargeted) { addApps(from: $0, before: nil, store: store) }
    }

    private func beginDrag(_ url: URL) -> NSItemProvider {
        state.dragging = url
        state.onMouseRelease {
            state.dragging = nil
            let point = NSEvent.mouseLocation
            guard let frame = trayFrame(), !frame.contains(point) else { return }
            VanishEffect.show(TrayItem.icon(for: url), at: point)
            withAnimation { store.remove(url) }
        }
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: trayItemType.identifier, visibility: .ownProcess) { completion in
            completion(Data(url.path.utf8), nil)
            return nil
        }
        return provider
    }

    private func gridHeight(count: Int) -> CGFloat {
        let rows = (count + Self.columns - 1) / Self.columns
        return min(CGFloat(rows) * (Self.cellSize.height + 4) + 20, 420)
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        do {
            if enabled { try service.register() } else { try service.unregister() }
        } catch {
            NSAlert(error: error).runModal()
        }
        let actual = service.status == .enabled
        if state.launchAtLogin != actual { state.launchAtLogin = actual }
    }
}

/// Pointer over the header's buttons or move handle, and whether the tray is being dragged.
private final class HeaderState: ObservableObject {
    @Published var closeHovered = false
    @Published var resetHovered = false
    @Published var handleHovered = false
    @Published var dragging = false
}

/// Close button, the strip that moves the tray with a grabber in the middle, and, once moved, a button that puts it
/// back under the menu-bar icon.
private struct TrayHeader: View {
    @ObservedObject var position: PanelPosition
    let onClose: () -> Void
    let onResetPosition: () -> Void
    @StateObject private var state = HeaderState()

    var body: some View {
        HStack(spacing: 0) {
            // On the left, like a window's close button; turns red under the pointer.
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 7, weight: .heavy))
                    .foregroundStyle(state.closeHovered ? Color.white : Color.secondary)
                    .frame(width: 14, height: 14)
                    .background(Circle().fill(state.closeHovered ? Color.red : Color.primary.opacity(0.12)))
                    .overlay(Circle().strokeBorder(Color.black.opacity(state.closeHovered ? 0.15 : 0), lineWidth: 0.5))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .onHover { state.closeHovered = $0 }
            .help("Close (Esc)")
            .padding(.horizontal, 10)
            MoveHandle { state.dragging = $0 }
                .onHover { state.handleHovered = $0 }
            Button(action: onResetPosition) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(state.resetHovered ? Color.primary : Color.secondary)
                    .frame(width: 14, height: 14)
                    .background(Circle().fill(Color.primary.opacity(state.resetHovered ? 0.2 : 0.12)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .onHover { state.resetHovered = $0 }
            .help("Reset Position")
            .padding(.horizontal, 10)
            .opacity(position.topLeft == nil ? 0 : 1)
            .disabled(position.topLeft == nil)
        }
        .overlay(grabber.allowsHitTesting(false))
        .frame(height: 24)
        // Clear of the tray's rounded top edge.
        .padding(.vertical, 6)
        .animation(.easeOut(duration: 0.15), value: state.closeHovered)
        .animation(.easeOut(duration: 0.15), value: state.resetHovered)
        .animation(.easeOut(duration: 0.15), value: position.topLeft == nil)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: state.handleHovered)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: state.dragging)
    }

    /// Widens under the pointer and takes the accent color while the tray is dragged.
    private var grabber: some View {
        let active = state.handleHovered || state.dragging
        return Capsule()
            .fill(state.dragging
                  ? AnyShapeStyle(Color.accentColor)
                  : AnyShapeStyle(LinearGradient(colors: [Color.secondary.opacity(active ? 0.75 : 0.45), Color.secondary.opacity(active ? 0.55 : 0.3)],
                                                 startPoint: .top, endPoint: .bottom)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.15), radius: 0.5, y: 0.5)
            .frame(width: active ? 52 : 38, height: 5)
    }
}

/// Strip along the top of the tray that moves it when dragged. Tracks the drag itself rather than with performDrag,
/// so it knows when the drag ends.
private struct MoveHandle: NSViewRepresentable {
    /// Called with true when a drag starts and false when it ends.
    let onDragging: (Bool) -> Void

    func makeNSView(context: Context) -> HandleView {
        let view = HandleView()
        view.toolTip = "Drag to move the tray"
        view.onDragging = onDragging
        return view
    }

    func updateNSView(_ view: HandleView, context: Context) {
        view.onDragging = onDragging
    }

    final class HandleView: NSView {
        var onDragging: ((Bool) -> Void)?

        override func mouseDown(with event: NSEvent) {
            guard let panel = window as? TrayPanel else { return }
            onDragging?(true)
            defer { onDragging?(false) }
            let start = NSEvent.mouseLocation, origin = panel.frame.origin
            var moved = false
            while let next = panel.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]), next.type == .leftMouseDragged {
                let now = NSEvent.mouseLocation
                panel.setFrameOrigin(NSPoint(x: origin.x + now.x - start.x, y: origin.y + now.y - start.y))
                moved = true
            }
            if moved { panel.endMove() }
        }

        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    }
}

private struct AppCell: View {
    let url: URL
    /// Shows a dot under the icon, as in the Dock.
    let running: Bool
    /// Being dragged to a new position: shown as an empty slot.
    let dragged: Bool
    let open: () -> Void
    let remove: () -> Void

    @StateObject private var hover = HoverState()

    private var name: String { FileManager.default.displayName(atPath: url.path) }

    var body: some View {
        let lifted = hover.hovering && !dragged
        VStack(spacing: 2) {
            // The icon rises toward the pointer, with its shadow spreading.
            Image(nsImage: TrayItem.icon(for: url))
                .resizable()
                .frame(width: 52, height: 52)
                .shadow(color: .black.opacity(lifted ? 0.35 : 0.2), radius: lifted ? 6 : 2.5, y: lifted ? 4 : 1.5)
                .scaleEffect(lifted ? 1.08 : 1)
                .offset(y: lifted ? -2 : 0)
            Circle()
                .fill(Color.primary.opacity(0.7))
                .frame(width: 4, height: 4)
                .opacity(running ? 1 : 0)
            Text(name)
                .font(.system(size: 11))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(height: 28, alignment: .top)
        }
        .opacity(dragged ? 0.25 : 1)
        .frame(width: 84, height: 96)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(lifted ? 0.08 : 0))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(dragged ? Color.secondary.opacity(0.5) : Color.white.opacity(lifted ? 0.12 : 0),
                                  style: StrokeStyle(lineWidth: dragged ? 1.5 : 0.5, dash: dragged ? [5, 3] : [])))
        )
        .animation(.spring(response: 0.25, dampingFraction: 0.65), value: lifted)
        .contentShape(Rectangle())
        .onHover { hover.hovering = $0 }
        .onTapGesture(perform: open)
        .help(name)
        .contextMenu {
            Button(TrayItem.isScript(url) ? "Run" : "Open", action: open)
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Divider()
            Button("Remove from Tray", action: remove)
        }
    }
}

/// Adds the .app bundles and scripts among dropped file URLs, before `target` or at the end.
private func addApps(from providers: [NSItemProvider], before target: URL?, store: AppStore) -> Bool {
    let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
    for provider in fileProviders {
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            DispatchQueue.main.async { withAnimation { store.add(url, before: target) } }
        }
    }
    return !fileProviders.isEmpty
}

/// Per-cell drop target: live-reorders a drag from within the tray, or inserts apps and scripts dropped from outside.
private struct GridDropDelegate: DropDelegate {
    let target: URL
    let store: AppStore
    let state: TrayState

    func validateDrop(info: DropInfo) -> Bool {
        state.dragging != nil || info.hasItemsConforming(to: [.fileURL])
    }

    func dropEntered(info: DropInfo) {
        guard let dragging = state.dragging, dragging != target else { return }
        withAnimation(.easeInOut(duration: 0.15)) {
            store.move(dragging, to: target)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: state.dragging != nil ? .move : .copy)
    }

    func performDrop(info: DropInfo) -> Bool {
        if state.dragging != nil {
            state.dragging = nil
            return true
        }
        return addApps(from: info.itemProviders(for: [.fileURL]), before: target, store: store)
    }
}
