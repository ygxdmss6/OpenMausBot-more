// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "OpenMausBotCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "OpenMausBotCore",
            targets: ["OpenMausBotCore"]
        ),
    ],
    targets: [
        .target(
            name: "OpenMausBotCore",
            path: "Sources/OpenMausBotCore"
        ),
        .executableTarget(
            name: "OpenMausBotCoreSelfTest",
            dependencies: ["OpenMausBotCore"],
            path: "Sources/OpenMausBotCoreSelfTest"
        ),
        .testTarget(
            name: "OpenMausBotCoreTests",
            dependencies: ["OpenMausBotCore"],
            path: "Tests/OpenMausBotCoreTests"
        ),
    ]
)
