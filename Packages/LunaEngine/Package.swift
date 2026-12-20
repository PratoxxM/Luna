// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "LunaEngine",
    platforms: [
        .iOS(.v26),
        .tvOS(.v26),
    ],
    products: [
        .library(
            name: "LunaEngine",
            targets: ["LunaEngine"]
        ),
    ],
    dependencies: [
        .package(path: "../LunaEngineCore"),
        .package(
            url: "https://github.com/superuser404notfound/AetherEngine.git",
            exact: "7.84.0",
            traits: [
                "TrueHDObjectAudio",
                "DTSXObjectAudio",
                "DualLayerDolbyVision",
                "DolbyVisionFelCurves",
                "DolbyVisionStillReshaping",
            ]
        ),
    ],
    targets: [
        .target(
            name: "LunaEngine",
            dependencies: [
                .product(name: "LunaEngineCore", package: "LunaEngineCore"),
                .product(name: "AetherEngine", package: "AetherEngine"),
            ]
        ),
    ]
)
