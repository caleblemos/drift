// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DriftKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "DriftKit", targets: ["DriftKit"]),
        .executable(name: "driftd", targets: ["driftd"])
    ],
    targets: [
        // Apple's systems bring their own SQLite3 module.
        .systemLibrary(name: "CSQLite"),
        .target(name: "DriftKit", dependencies: [.target(name: "CSQLite", condition: .when(platforms: [.linux]))],
                linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "driftd", dependencies: ["DriftKit"]),
        .testTarget(name: "DriftKitTests", dependencies: ["DriftKit"])
    ]
)
