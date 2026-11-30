// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AppTray",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "AppTray", path: "Sources/AppTray")
    ]
)
