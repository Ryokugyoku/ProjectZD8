// swift-tools-version: 6.2

import PackageDescription

private let sharedSwiftSettings: [SwiftSetting] = [
    .enableUpcomingFeature("DisableOutwardActorInference"),
    .enableUpcomingFeature("GlobalActorIsolatedTypesUsability"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("InferSendableFromCaptures"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
]

let package = Package(
    name: "ProjectZD8Packages",
    platforms: [
        .iOS("26.4"),
        .macOS("26.4"),
    ],
    products: [
        .library(
            name: "ZD8Domain",
            targets: ["ZD8Domain"]
        ),
    ],
    targets: [
        .target(
            name: "ZD8Domain",
            swiftSettings: sharedSwiftSettings
        ),
        .testTarget(
            name: "ZD8DomainTests",
            dependencies: ["ZD8Domain"],
            swiftSettings: sharedSwiftSettings
        ),
    ],
    swiftLanguageModes: [.v5]
)
