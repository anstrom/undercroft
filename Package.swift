// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Undercroft",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "UndercroftCore", targets: ["UndercroftCore"]),
        .executable(name: "undercroft", targets: ["undercroft"]),
        .executable(name: "UndercroftApp", targets: ["UndercroftApp"]),
    ],
    targets: [
        .target(
            name: "UndercroftCore",
            resources: [.copy("Rules")]
        ),
        .executableTarget(
            name: "undercroft",
            dependencies: ["UndercroftCore"],
            path: "Sources/undercroft"
        ),
        .executableTarget(
            name: "UndercroftApp",
            dependencies: ["UndercroftCore"]
        ),
        .testTarget(
            name: "UndercroftCoreTests",
            dependencies: ["UndercroftCore"]
        ),
    ]
)
