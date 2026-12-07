// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OpenSocket",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "OpenSocketCore",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "open-socket",
            dependencies: ["OpenSocketCore"],
            path: "Sources/OpenSocketCLI",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "OpenSocketApp",
            dependencies: ["OpenSocketCore"],
            path: "Sources/OpenSocketApp",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "OpenSocketCoreTests",
            dependencies: ["OpenSocketCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
