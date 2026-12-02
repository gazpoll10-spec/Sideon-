// swift-tools-version: 5.9
// The core library is pure Swift so `swift test` runs on Linux.
// The iOS app lives beside this package and links it as a local product.

import PackageDescription

let package = Package(
    name: "GolfLaunchCore",
    products: [
        .library(name: "GolfLaunchCore", targets: ["GolfLaunchCore"])
    ],
    targets: [
        .target(
            name: "GolfLaunchCore",
            path: "Sources/GolfLaunchCore"
        ),
        .testTarget(
            name: "GolfLaunchCoreTests",
            dependencies: ["GolfLaunchCore"],
            path: "Tests/GolfLaunchCoreTests"
        )
    ]
)
