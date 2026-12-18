// swift-tools-version: 6.0
import PackageDescription

// Telegram's iOS chat UI rebuilt in plain UIKit, shared by every concept in this workspace.
// Visual values are transcribed from Telegram-iOS (see comments with source paths).
let package = Package(
    name: "TelegramShell",
    platforms: [.iOS("26.0")],
    products: [
        .library(name: "TelegramShell", targets: ["TelegramShell"]),
    ],
    targets: [
        .target(
            name: "TelegramShell",
            dependencies: ["Lottie"],
            resources: [.process("Resources")]
        ),
        // lottie-ios as Telegram-iOS ships it (submodules/lottie-ios), for reaction animations. See its README.
        .target(
            name: "Lottie",
            exclude: ["LICENSE", "README.md"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
