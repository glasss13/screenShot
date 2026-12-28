// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "screenShot", platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "screenShot"),
        .testTarget(name: "screenShotTests", dependencies: ["screenShot"]),
    ])
