// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "SmokeTest",
    platforms: [.macOS(.v12)],
    dependencies: [
        .package(name: "AIRouterSDK", path: "../..")
    ],
    targets: [
        .executableTarget(
            name: "SmokeTest",
            dependencies: [.product(name: "AIRouterSDK", package: "AIRouterSDK")]
        )
    ]
)
