// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ClipIt",
    platforms: [.macOS(.v13)],
    targets: [
        // Clipboard reading, HTML to Markdown, writing files. No UI.
        .target(name: "ClipCore"),
        // The menu bar app.
        .executableTarget(name: "ClipIt", dependencies: ["ClipCore"]),
        // Test runner: ./test.sh (works with Command Line Tools only, no Xcode needed).
        .executableTarget(name: "ClipItTests", dependencies: ["ClipCore"]),
    ]
)
