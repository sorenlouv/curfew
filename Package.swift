// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Curfew",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "Blocking"),
        .executableTarget(name: "Curfew", dependencies: ["Blocking"]),
        .executableTarget(name: "CurfewHelper", dependencies: ["Blocking"]),
        .testTarget(name: "BlockingTests", dependencies: ["Blocking"]),
        .testTarget(name: "CurfewTests", dependencies: ["Curfew", "Blocking"])
    ]
)
