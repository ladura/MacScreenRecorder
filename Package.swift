// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MacScreenRecorder",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "MacScreenRecorder", targets: ["MacScreenRecorder"])
    ],
    targets: [
        .executableTarget(
            name: "MacScreenRecorder",
            path: "Sources/MacScreenRecorder"
        )
    ]
)
