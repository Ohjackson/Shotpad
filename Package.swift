// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Shotpad",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "Shotpad", path: "Sources/Shotpad"),
        .testTarget(name: "ShotpadTests", dependencies: ["Shotpad"], path: "Tests/ShotpadTests"),
    ]
)
