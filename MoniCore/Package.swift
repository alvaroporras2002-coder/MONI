// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MoniCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "MoniCore", targets: ["MoniCore"])],
    targets: [
        .target(name: "MoniCore"),
        .testTarget(name: "MoniCoreTests", dependencies: ["MoniCore"])
    ]
)
