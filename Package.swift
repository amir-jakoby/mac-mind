// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MacMind",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "MacMind", targets: ["MacMind"]),
    ],
    dependencies: [],
    targets: [
        .executableTarget(
            name: "MacMind",
            dependencies: [],
            path: "Sources/MacMind",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
            ]
        ),
        .testTarget(
            name: "MacMindTests",
            dependencies: ["MacMind"],
            path: "Tests/MacMindTests"
        ),
    ]
)
