// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NTFSMagic",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(
            name: "NTFSMagicCore",
            targets: ["NTFSMagicCore"]
        ),
        .executable(
            name: "NTFSMagic",
            targets: ["NTFSMagic"]
        )
    ],
    targets: [
        .target(
            name: "NTFSMagicCore",
            path: "Sources/NTFSMagicCore"
        ),
        .executableTarget(
            name: "NTFSMagic",
            dependencies: ["NTFSMagicCore"],
            path: "Sources/NTFSMagic"
        ),
        .testTarget(
            name: "NTFSMagicCoreTests",
            dependencies: ["NTFSMagicCore"],
            path: "Tests/NTFSMagicCoreTests"
        )
    ]
)
