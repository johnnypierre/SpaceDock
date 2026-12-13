// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "SpaceDock",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "SpaceDock", path: "Sources/SpaceDock"),
        .testTarget(name: "SpaceDockTests", dependencies: ["SpaceDock"], path: "Tests/SpaceDockTests"),
    ]
)
