// swift-tools-version: 5.9

import PackageDescription

/// The app's protocol logic, with no UIKit or WebRTC dependency, so it can be unit tested
/// with `swift test` on a Mac.
let package = Package(
    name: "GPTVoiceCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "GPTVoiceCore", targets: ["GPTVoiceCore"]),
    ],
    targets: [
        .target(name: "GPTVoiceCore"),
        .testTarget(name: "GPTVoiceCoreTests", dependencies: ["GPTVoiceCore"]),
    ]
)
