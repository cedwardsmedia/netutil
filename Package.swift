// swift-tools-version:5.9
import PackageDescription

// The app is built from NetworkUtility.xcodeproj. This package compiles only
// the platform-neutral code, so its tests run anywhere Swift does.
let package = Package(
    name: "NetworkUtilityCore",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "Core", path: "NetworkUtility/Core"),
        .testTarget(name: "CoreTests", dependencies: ["Core"], path: "Tests/CoreTests"),
    ]
)
