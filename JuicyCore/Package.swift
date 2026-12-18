// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "JuicyCore",
    platforms: [.macOS(.v14)],
    products: [.library(name: "JuicyCore", targets: ["JuicyCore"])],
    targets: [
        .target(name: "JuicyCore"),
        .testTarget(name: "JuicyCoreTests", dependencies: ["JuicyCore"]),
    ]
)
