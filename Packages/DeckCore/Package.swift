// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "DeckCore",
    platforms: [.macOS("14.2"), .iOS(.v17)],
    products: [
        .library(name: "DeckCore", targets: ["DeckCore"]),
    ],
    targets: [
        .target(name: "DeckCore"),
        .testTarget(name: "DeckCoreTests", dependencies: ["DeckCore"]),
    ]
)
