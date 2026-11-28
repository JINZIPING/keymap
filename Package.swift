// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "keymap",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "keymap", targets: ["keymap"]),
    ],
    targets: [
        // Pure, platform-agnostic remapping logic. No CoreGraphics / IOKit here,
        // so every behaviour can be unit-tested without touching the real keyboard.
        .target(name: "KeymapCore"),

        .executableTarget(
            name: "keymap",
            dependencies: ["KeymapCore"]
        ),

        .testTarget(
            name: "KeymapCoreTests",
            dependencies: ["KeymapCore"]
        ),
    ]
)
