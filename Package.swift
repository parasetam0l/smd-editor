// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "md-editor",
    platforms: [
        .macOS(.v14)
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-markdown.git", from: "0.9.0")
    ],
    targets: [
        .executableTarget(
            name: "md-editor",
            dependencies: [
                .product(name: "Markdown", package: "swift-markdown")
            ],
            path: "Sources/md-editor"
        ),
        .testTarget(
            name: "MDEditorTests",
            dependencies: ["md-editor"],
            path: "Tests/MDEditorTests"
        )
    ]
)
