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
        .library(
            name: "ZD8DomainTestSupport",
            type: .dynamic,
            targets: ["ZD8DomainTestSupport"]
        ),
    ],
    targets: [
        .target(
            name: "ZD8Domain",
            resources: [
                .process("Resources")
            ],
            swiftSettings: sharedSwiftSettings
        ),
        .target(
            name: "ZD8DomainTestSupport",
            dependencies: ["ZD8Domain"],
            path: "TestSupport/ZD8DomainTestSupport",
            swiftSettings: sharedSwiftSettings
        ),
        .testTarget(
            name: "ZD8DomainTests",
            dependencies: ["ZD8Domain", "ZD8DomainTestSupport"],
            swiftSettings: sharedSwiftSettings
        ),
    ],
    swiftLanguageModes: [.v5]
)
