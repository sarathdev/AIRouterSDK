// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "AIRouterSDK",
    platforms: [
        .iOS(.v13),
        .macOS(.v10_15)
    ],
    products: [
        .library(
            name: "AIRouterSDK",
            targets: ["AIRouterSDK"]
        )
    ],
    targets: [
        .target(name: "AIRouterSDK"),
        .testTarget(
            name: "AIRouterSDKTests",
            dependencies: ["AIRouterSDK"]
        )
    ]
)
