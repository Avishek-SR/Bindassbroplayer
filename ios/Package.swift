// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BindaasBroPlayerCore",
    platforms: [
        .iOS(.v16),
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "BindaasBroPlayerCore",
            targets: ["BindaasBroPlayerCore"]
        )
    ],
    targets: [
        .target(
            name: "BindaasBroPlayerCore",
            path: "Sources/BindaasBroPlayerCore"
        ),
        .testTarget(
            name: "BindaasBroPlayerCoreTests",
            dependencies: ["BindaasBroPlayerCore"],
            path: "Tests/BindaasBroPlayerCoreTests"
        )
    ]
)
