// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AirBridge",
    platforms: [.macOS(.v13), .iOS(.v15)],
    products: [
        .executable(name: "airbridge", targets: ["airbridge"]),
        .library(name: "AirBridgeLog", targets: ["AirBridgeLog"]),
    ],
    targets: [
        .executableTarget(name: "airbridge", dependencies: ["AirBridgeCore"]),
        .target(name: "AirBridgeCore"),
        .target(name: "AirBridgeLog"),
        .testTarget(name: "AirBridgeCoreTests", dependencies: ["AirBridgeCore", "AirBridgeLog"]),
    ]
)
