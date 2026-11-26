// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Barlist",
    platforms: [.macOS(.v26)],
    dependencies: [
        // The global shortcut (BRIEF, Architecture decisions).
        .package(url: "https://github.com/sindresorhus/KeyboardShortcuts", from: "3.1.0"),
    ],
    targets: [
        // Rules and data logic with no SwiftUI, so tests run without the app.
        .target(name: "BarlistKit"),
        .executableTarget(
            name: "Barlist",
            dependencies: ["BarlistKit", .product(name: "KeyboardShortcuts", package: "KeyboardShortcuts")],
            // App code runs on the main thread unless you say otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "BarlistKitTests", dependencies: ["BarlistKit"]),
    ]
)
