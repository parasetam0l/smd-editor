// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "md-editor",
    platforms: [
        .macOS(.v26)
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-markdown.git", from: "0.9.0"),
        // In-app updates. Pinned to the version whose command-line tools the
        // Appcast workflow uses to sign each release, so runtime verification
        // and signing agree.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.0")
    ],
    targets: [
        .executableTarget(
            name: "md-editor",
            dependencies: [
                .product(name: "Markdown", package: "swift-markdown"),
                .product(name: "Sparkle", package: "Sparkle")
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
