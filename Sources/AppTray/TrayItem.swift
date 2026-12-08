import AppKit
import UniformTypeIdentifiers

/// What the tray accepts: .app bundles and scripts.
enum TrayItem {
    static func isAccepted(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "app" || isScript(url)
    }

    /// Shell/Python/Ruby/Perl scripts, AppleScripts and other executable files.
    static func isScript(_ url: URL) -> Bool {
        let keys: Set<URLResourceKey> = [.contentTypeKey, .isRegularFileKey, .isExecutableKey]
        guard url.pathExtension.lowercased() != "app",
              let values = try? url.resourceValues(forKeys: keys) else { return false }
        if let type = values.contentType,
           [UTType.script, .osaScript, .osaScriptBundle].contains(where: type.conforms(to:)) {
            return true
        }
        return values.isRegularFile == true && values.isExecutable == true
    }

    static func isAppleScript(_ url: URL) -> Bool {
        guard let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType else { return false }
        return [UTType.appleScript, .osaScript, .osaScriptBundle].contains(where: type.conforms(to:))
    }

    /// The app's icon, or a terminal-style icon for scripts.
    static func icon(for url: URL) -> NSImage {
        isScript(url) ? ScriptIcon.make(for: url) : NSWorkspace.shared.icon(forFile: url.path)
    }

    /// Launches an app, or runs a script.
    static func open(_ url: URL) {
        if isScript(url) {
            ScriptRunner.run(url)
            return
        }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error {
                DispatchQueue.main.async { NSAlert(error: error).runModal() }
            }
        }
    }
}

/// Runs scripts in Terminal, so they use Terminal's privacy permissions (Accessibility, Automation, ...)
/// rather than asking for AppTray's own.
enum ScriptRunner {
    static func run(_ url: URL) {
        guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else { return }
        do {
            let wrapper = try makeWrapper(for: url)
            NSWorkspace.shared.open([wrapper], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                if let error {
                    DispatchQueue.main.async { NSAlert(error: error).runModal() }
                }
            }
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    /// Terminal runs only executable files, so it opens a temporary .command that deletes itself,
    /// changes to the script's folder and runs the script with the right interpreter.
    private static func makeWrapper(for url: URL) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppTray", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let wrapper = folder.appendingPathComponent(url.deletingPathExtension().lastPathComponent + ".command")
        let script = """
            #!/bin/zsh
            rm -rf \(quote(folder.path))
            cd \(quote(url.deletingLastPathComponent().path)) && exec \(command(for: url).map(quote).joined(separator: " "))

            """
        try script.write(to: wrapper, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: wrapper.path)
        return wrapper
    }

    private static func quote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }

    /// The script itself when executable; otherwise osascript for AppleScripts,
    /// its interpreter from the shebang line, or /bin/sh.
    private static func command(for url: URL) -> [String] {
        if TrayItem.isAppleScript(url) {
            return ["/usr/bin/osascript", url.path]
        }
        if FileManager.default.isExecutableFile(atPath: url.path) {
            return [url.path]
        }
        if let handle = try? FileHandle(forReadingFrom: url),
           let head = try? handle.read(upToCount: 256),
           let firstLine = String(decoding: head, as: UTF8.self).split(separator: "\n").first,
           firstLine.hasPrefix("#!") {
            let interpreter = firstLine.dropFirst(2).split(separator: " ").map(String.init)
            if !interpreter.isEmpty { return interpreter + [url.path] }
        }
        return ["/bin/sh", url.path]
    }
}
