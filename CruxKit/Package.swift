// swift-tools-version: 5.9
// CruxKit: the drill behind Crux in plain Swift (the table, the pods' Bluetooth messages, the tracker, judging, sessions).
// It builds and tests on macOS, iOS and Linux.
import PackageDescription

let package = Package(
    name: "CruxKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "CruxKit", targets: ["CruxKit"])
    ],
    targets: [
        .target(name: "CruxKit"),
        .testTarget(name: "CruxKitTests", dependencies: ["CruxKit"])
    ]
)
