// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Barlist",
    platforms: [.macOS(.v26)],
    dependencies: [
        // The global shortcut and its recorder (BRIEF, Architecture decisions).
        // Vendored 3.1.0 with one patch so its strings load from Contents/Resources:
        // Vendor/KeyboardShortcuts/PATCHES.md.
        .package(path: "Vendor/KeyboardShortcuts"),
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
