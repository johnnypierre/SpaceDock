// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DockApp",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "DockApp", path: "Sources/DockApp")
    ]
)
