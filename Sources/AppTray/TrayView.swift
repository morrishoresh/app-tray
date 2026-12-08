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

/// Grid of added apps and scripts shown in the tray panel.
struct TrayView: View {
    @ObservedObject var store: AppStore
    let onOpen: (URL) -> Void
    /// Screen frame of the tray's window, to tell whether a drag was released outside it.
    let trayFrame: () -> NSRect?

    @StateObject private var state = TrayState()

    private static let columns = 4
    private static let cellSize = CGSize(width: 84, height: 96)

    var body: some View {
        let apps = store.apps
        VStack(spacing: 0) {
            if apps.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text("Drag apps or scripts here or onto the menu bar icon")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 140)
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.fixed(Self.cellSize.width), spacing: 4), count: Self.columns),
                        spacing: 4
                    ) {
                        ForEach(apps, id: \.self) { url in
                            AppCell(url: url, open: { onOpen(url) }, remove: { store.remove(url) })
                                .opacity(state.dragging == url ? 0.3 : 1)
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
                    .toggleStyle(.checkbox)
                    .onChange(of: state.launchAtLogin, perform: setLaunchAtLogin)
                Spacer()
                if !apps.isEmpty {
                    Text("Drag out to remove")
                        .foregroundStyle(.tertiary)
                }
                Button("Quit") { NSApp.terminate(nil) }
            }
            .font(.caption)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(width: CGFloat(Self.columns) * (Self.cellSize.width + 4) + 20)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.accentColor, lineWidth: 2)
                .opacity(state.dropTargeted ? 1 : 0)
                .padding(4)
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

private struct AppCell: View {
    let url: URL
    let open: () -> Void
    let remove: () -> Void

    @StateObject private var hover = HoverState()

    private var name: String { FileManager.default.displayName(atPath: url.path) }

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: TrayItem.icon(for: url))
                .resizable()
                .frame(width: 52, height: 52)
            Text(name)
                .font(.system(size: 11))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(height: 28, alignment: .top)
        }
        .frame(width: 84, height: 96)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.primary.opacity(hover.hovering ? 0.1 : 0))
        )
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
