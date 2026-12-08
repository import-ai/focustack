// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Focustack",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Focustack",
            path: "Sources/Focustack"
        )
    ]
)
