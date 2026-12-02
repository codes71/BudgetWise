// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PocketPeekCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "PocketPeekCore", targets: ["PocketPeekCore"])],
    targets: [
        .target(name: "PocketPeekCore"),
        .testTarget(name: "PocketPeekCoreTests", dependencies: ["PocketPeekCore"])
    ],
    swiftLanguageVersions: [.v5]
)
