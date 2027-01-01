// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NotchPulse",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "NotchPulse", targets: ["NotchPulse"])
    ],
    targets: [
        .executableTarget(
            name: "NotchPulse",
            path: "Sources/NotchPulse"
        ),
        .testTarget(
            name: "NotchPulseTests",
            dependencies: ["NotchPulse"]
        )
    ]
)
