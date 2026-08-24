// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "LabelReturnKit",
    platforms: [
        .macOS(.v13),
        .iOS(.v16),
        .tvOS(.v16),
        .watchOS(.v9)
    ],
    products: [
        .library(name: "LabelReturnKit", targets: ["LabelReturnKit"]),
        .library(name: "LabelReturnExploration", targets: ["LabelReturnExploration"]),
        .executable(name: "LabelReturnDemo", targets: ["LabelReturnDemo"])
    ],
    dependencies: [
        .package(url: "https://github.com/rajatslakhina/exploration-channel-kit.git", from: "1.0.0")
    ],
    targets: [
        .target(
            name: "LabelReturnKit",
            swiftSettings: [.enableUpcomingFeature("StrictConcurrency")]
        ),
        .target(
            name: "LabelReturnExploration",
            dependencies: [
                "LabelReturnKit",
                .product(name: "ExplorationChannelKit", package: "exploration-channel-kit")
            ],
            swiftSettings: [.enableUpcomingFeature("StrictConcurrency")]
        ),
        .executableTarget(
            name: "LabelReturnDemo",
            dependencies: [
                "LabelReturnKit",
                "LabelReturnExploration",
                .product(name: "ExplorationChannelKit", package: "exploration-channel-kit")
            ],
            swiftSettings: [.enableUpcomingFeature("StrictConcurrency")]
        ),
        .testTarget(
            name: "LabelReturnKitTests",
            dependencies: [
                "LabelReturnKit",
                "LabelReturnExploration",
                .product(name: "ExplorationChannelKit", package: "exploration-channel-kit")
            ]
        )
    ]
)
