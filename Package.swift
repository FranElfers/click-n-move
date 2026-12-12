// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ClickNMove",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "ClickNMove", path: "Sources/ClickNMove")
    ]
)
