// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "WayfinderCore",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "WayfinderCore", type: .static, targets: ["WayfinderCore"])
    ],
    targets: [
        .target(
            name: "WayfinderCore",
            path: "Sources/WayfinderCore"
        ),
        .testTarget(
            name: "WayfinderCoreTests",
            dependencies: ["WayfinderCore"],
            path: "Tests/WayfinderCoreTests"
        )
    ]
)
