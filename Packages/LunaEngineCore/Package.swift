// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "LunaEngineCore",
    platforms: [
        .iOS(.v26),
        .tvOS(.v26),
        .macOS(.v15),
    ],
    products: [
        .library(
            name: "LunaEngineCore",
            targets: ["LunaEngineCore"]
        ),
    ],
    targets: [
        .target(
            name: "LunaEngineCore"
        ),
        .testTarget(
            name: "LunaEngineCoreTests",
            dependencies: ["LunaEngineCore"]
        ),
    ]
)
