// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Segue",
    platforms: [.macOS(.v26)],
    targets: [
        // Rules and data logic with no SwiftUI, so tests run without the app.
        .target(name: "SegueKit"),
        .executableTarget(
            name: "Segue",
            dependencies: ["SegueKit"],
            // App code runs on the main thread unless you say otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "SegueKitTests", dependencies: ["SegueKit"]),
    ]
)
