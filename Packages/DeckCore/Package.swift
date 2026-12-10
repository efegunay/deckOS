// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "DeckCore",
    platforms: [.macOS("14.2"), .iOS(.v17)],
    products: [
        .library(name: "DeckCore", targets: ["DeckCore"]),
    ],
    dependencies: [
        // CryptoKit's API on Linux, so the pairing/auth crypto is tested in Linux CI
        // (security.md 12). Apple platforms use CryptoKit itself and never link this.
        .package(url: "https://github.com/apple/swift-crypto.git", "3.0.0"..<"4.0.0"),
    ],
    targets: [
        .target(name: "DeckCore", dependencies: [
            .product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.linux])),
        ]),
        .testTarget(name: "DeckCoreTests", dependencies: [
            "DeckCore",
            .product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.linux])),
        ]),
    ]
)
