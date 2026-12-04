// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "md-editor",
    platforms: [
        .macOS(.v14)
    ],
    targets: [
        .executableTarget(
            name: "md-editor",
            path: "Sources/md-editor"
        )
    ]
)
