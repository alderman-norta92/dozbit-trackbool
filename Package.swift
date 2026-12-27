// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Dozbit",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Dozbit", targets: ["DozbitApp"])],
    targets: [
        .executableTarget(name: "DozbitApp"),
        .testTarget(name: "DozbitTests", dependencies: ["DozbitApp"]),
    ]
)
