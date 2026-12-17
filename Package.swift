// swift-tools-version: 6.0
// Copyright (c) 2026 Rui Zhu. Licensed under the MIT License.
import PackageDescription

let package = Package(
    name: "PulsarBar",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(name: "PulsarBar", targets: ["PulsarBar"]),
    ],
    targets: [
        .executableTarget(
            name: "PulsarBar",
            path: "Sources/PulsarBar",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CryptoKit"),
                .linkedFramework("IOKit"),
            ]
        ),
    ]
)
