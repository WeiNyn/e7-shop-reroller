// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "E7ShopReroller",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "E7Core",
            targets: ["E7Core"]
        ),
        .executable(
            name: "E7ShopRerollerApp",
            targets: ["E7ShopRerollerApp"]
        ),
        .executable(
            name: "E7MCPServer",
            targets: ["E7MCPServer"]
        ),
        .executable(
            name: "e7ctl",
            targets: ["E7CLI"]
        ),
    ],
    targets: [
        .target(
            name: "E7Core",
            path: "Sources/E7Core"
        ),
        .executableTarget(
            name: "E7ShopRerollerApp",
            dependencies: ["E7Core"],
            path: "Sources/E7ShopRerollerApp"
        ),
        .executableTarget(
            name: "E7MCPServer",
            dependencies: ["E7Core"],
            path: "Sources/E7MCPServer"
        ),
        .executableTarget(
            name: "E7CLI",
            dependencies: ["E7Core"],
            path: "Sources/E7CLI"
        ),
        .testTarget(
            name: "E7CoreTests",
            dependencies: ["E7Core"],
            path: "Tests/E7CoreTests"
        ),
    ]
)
