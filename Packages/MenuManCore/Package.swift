// swift-tools-version: 6.4
import PackageDescription

/// Same language features as the app target in project.yml.
let swiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

let package = Package(
    name: "MenuManCore",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "MenuManCore", targets: ["MenuManCore"]),
    ],
    targets: [
        .target(name: "MenuManCore", swiftSettings: swiftSettings),
        .testTarget(name: "MenuManCoreTests", dependencies: ["MenuManCore"], swiftSettings: swiftSettings),
    ],
)
