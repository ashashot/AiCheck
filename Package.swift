// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AiCheck",
    platforms: [.macOS(.v26)],
    targets: [
        // Presets, prompts and engines. No UI, so everything here is unit-testable.
        .target(
            name: "AiCheckCore",
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency")]
        ),
        // The menu bar app: shortcut, selection, popup and settings.
        .executableTarget(
            name: "AiCheck",
            dependencies: ["AiCheckCore"],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
                .enableUpcomingFeature("ApproachableConcurrency"),
            ]
        ),
        .testTarget(
            name: "AiCheckCoreTests",
            dependencies: ["AiCheckCore"],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency")]
        ),
    ]
)
