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
        .executableTarget(name: "Glint", dependencies: ["GlintCore"]),
        .testTarget(name: "GlintCoreTests", dependencies: ["GlintCore"])
    ]
)
