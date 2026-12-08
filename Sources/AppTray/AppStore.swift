import Foundation

/// Persists the list of added app bundle and script paths in UserDefaults.
final class AppStore: ObservableObject {
    private static let key = "appPaths"

    @Published private var paths: [String] {
        didSet { UserDefaults.standard.set(paths, forKey: Self.key) }
    }

    init() {
        paths = UserDefaults.standard.stringArray(forKey: Self.key) ?? []
    }

    /// Added apps and scripts that still exist on disk, in the order the user arranged them.
    var apps: [URL] {
        paths
            .filter { FileManager.default.fileExists(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
    }

    /// Adds `url` before `target`, or at the end when `target` is nil or not in the tray.
    func add(_ url: URL, before target: URL? = nil) {
        let path = url.standardizedFileURL.path
        guard TrayItem.isAccepted(url), !paths.contains(path) else { return }
        if let target, let index = paths.firstIndex(of: target.standardizedFileURL.path) {
            paths.insert(path, at: index)
        } else {
            paths.append(path)
        }
    }

    /// Moves `url` into the position currently held by `target`.
    func move(_ url: URL, to target: URL) {
        guard let from = paths.firstIndex(of: url.standardizedFileURL.path),
              let to = paths.firstIndex(of: target.standardizedFileURL.path),
              from != to else { return }
        paths.insert(paths.remove(at: from), at: to)
    }

    func remove(_ url: URL) {
        let path = url.standardizedFileURL.path
        paths.removeAll { $0 == path }
    }
}
