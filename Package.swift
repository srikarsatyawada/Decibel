// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Decibel",
    platforms: [
        .macOS("14.2")
    ],
    products: [
        .executable(name: "Decibel", targets: ["Decibel"])
    ],
    targets: [
        .target(
            name: "DecibelCore",
            path: "Sources/DecibelCore",
            linkerSettings: [
                .linkedFramework("CoreAudio"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("AppKit")
            ]
        ),
        .executableTarget(
            name: "Decibel",
            dependencies: ["DecibelCore"],
            path: "Sources/Decibel"
        ),
        .testTarget(
            name: "DecibelTests",
            dependencies: ["DecibelCore"],
            path: "Tests/DecibelTests"
        )
    ]
)
