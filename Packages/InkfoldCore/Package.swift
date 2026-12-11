// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "InkfoldCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "InkfoldCore", targets: ["InkfoldCore"])
    ],
    targets: [
        .target(name: "InkfoldCore"),
        .testTarget(name: "InkfoldCoreTests", dependencies: ["InkfoldCore"])
    ]
)
