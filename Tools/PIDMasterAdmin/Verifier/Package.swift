// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "PIDMasterVerifier",
    platforms: [
        .macOS("26.4"),
    ],
    products: [
        .executable(
            name: "PIDMasterVerifier",
            targets: ["PIDMasterVerifier"]
        ),
    ],
    dependencies: [
        .package(path: "../../../Packages"),
    ],
    targets: [
        .executableTarget(
            name: "PIDMasterVerifier",
            dependencies: [
                .product(name: "ZD8Domain", package: "Packages"),
            ]
        ),
    ],
    swiftLanguageModes: [.v5]
)
