// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FuelLogCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [.library(name: "FuelLogCore", targets: ["FuelLogCore"])],
    targets: [
        .target(name: "FuelLogCore"),
        .testTarget(name: "FuelLogCoreTests", dependencies: ["FuelLogCore"]),
    ],
    swiftLanguageModes: [.v5]
)
