// swift-tools-version: 5.9
// Package.swift for WebRTC dependency

import PackageDescription

let package = Package(
    name: "GPTVoice",
    platforms: [
        .iOS(.v17)
    ],
    products: [
        .library(
            name: "GPTVoice",
            targets: ["GPTVoice"]
        ),
    ],
    dependencies: [
        // WebRTC via SPM
        .package(url: "https://github.com/nicwise/AiortcTest-WebRTC-swift-package", from: "121.0.0"),
    ],
    targets: [
        .target(
            name: "GPTVoice",
            dependencies: [
                .product(name: "WebRTC", package: "AiortcTest-WebRTC-swift-package"),
            ]
        ),
    ]
)
