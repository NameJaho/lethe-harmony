// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LethePushMac",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "LethePushMac", targets: ["LethePushMac"])],
    targets: [
        .executableTarget(name: "LethePushMac"),
        .testTarget(name: "LethePushMacTests", dependencies: ["LethePushMac"])
    ]
)
