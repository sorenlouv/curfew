// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SiteHours",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "Blocking"),
        .executableTarget(name: "SiteHours", dependencies: ["Blocking"]),
        .executableTarget(name: "SiteHoursHelper", dependencies: ["Blocking"]),
        .testTarget(name: "BlockingTests", dependencies: ["Blocking"]),
        .testTarget(name: "SiteHoursTests", dependencies: ["SiteHours", "Blocking"])
    ]
)
