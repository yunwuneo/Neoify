// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "NeoifyCore",
    platforms: [
        .iOS(.v26),
        .macOS(.v26)
    ],
    products: [
        .library(
            name: "NeoifyCore",
            targets: ["NeoifyCore"]
        )
    ],
    targets: [
        .target(
            name: "NeoifyCore",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "NeoifyCoreTests",
            dependencies: ["NeoifyCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
