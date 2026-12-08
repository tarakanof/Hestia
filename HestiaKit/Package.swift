// swift-tools-version: 6.0
import PackageDescription

// HestiaKit holds Hestia's logic with no UIKit dependency, so its tests run
// with `swift test` on the Mac as well as on iPadOS.
let package = Package(
    name: "HestiaKit",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "HestiaKit", targets: ["HestiaKit"]),
    ],
    targets: [
        .target(name: "HestiaKit"),
        .testTarget(name: "HestiaKitTests", dependencies: ["HestiaKit"]),
    ]
)
