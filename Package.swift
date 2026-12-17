// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Glint",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/facebook/zstd.git", exact: "1.5.7")
    ],
    targets: [
        .target(name: "GlintCore", dependencies: [.product(name: "libzstd", package: "zstd")]),
        .target(name: "GlintUpdates"),
        .executableTarget(name: "Glint", dependencies: ["GlintCore", "GlintUpdates"]),
        .testTarget(name: "GlintUpdatesTests", dependencies: ["GlintUpdates"]),
        .testTarget(name: "GlintCoreTests", dependencies: ["GlintCore"])
    ]
)
