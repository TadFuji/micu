// SPDX-License-Identifier: MIT
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "micu",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "MicuCore",
            targets: ["MicuCore"]
        ),
        .executable(
            name: "micu",
            targets: ["MicuApp"]
        )
    ],
    targets: [
        .target(
            name: "MicuCore"
        ),
        .executableTarget(
            name: "MicuApp",
            dependencies: ["MicuCore"]
        ),
        .testTarget(
            name: "MicuCoreTests",
            dependencies: ["MicuCore"]
        )
    ]
)
