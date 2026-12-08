// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "emdi",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-cmark.git", branch: "gfm"),
    ],
    targets: [
        // Shared by the app and the Quick Look extension.
        .target(
            name: "EmdiCore",
            dependencies: [
                .product(name: "cmark-gfm", package: "swift-cmark"),
                .product(name: "cmark-gfm-extensions", package: "swift-cmark"),
            ]
        ),
        .testTarget(name: "EmdiCoreTests", dependencies: ["EmdiCore"]),
        .executableTarget(name: "emdi", dependencies: ["EmdiCore"]),
        // Quick Look preview extension: entry point is NSExtensionMain, not main().
        .executableTarget(
            name: "emdiQL",
            dependencies: ["EmdiCore"],
            linkerSettings: [.unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain", "-Xlinker", "-application_extension"])]
        ),
    ]
)
