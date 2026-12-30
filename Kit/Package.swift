// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DriftKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "DriftKit", targets: ["DriftKit"]),
        .executable(name: "driftd", targets: ["driftd"]),
        .executable(name: "drift-screentime", targets: ["drift-screentime"])
    ],
    targets: [
        .target(name: "DriftKit", linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "driftd", dependencies: ["DriftKit"]),
        .executableTarget(name: "drift-screentime", dependencies: ["DriftKit"]),
        .testTarget(name: "DriftKitTests", dependencies: ["DriftKit"])
    ]
)
