// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Grabber",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "GrabberCore"),
        .executableTarget(name: "Grabber", dependencies: ["GrabberCore"]),
        .testTarget(name: "GrabberCoreTests", dependencies: ["GrabberCore"]),
    ]
)
