// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "AiCheck",
    platforms: [.macOS(.v26)],
    // For AiCheck.xcodeproj, which builds the app from the same sources.
    products: [
        .library(name: "AiCheckCore", targets: ["AiCheckCore"]),
        .library(name: "AiCheckOffline", targets: ["AiCheckOffline"]),
        // Named differently from the Xcode scheme "AiCheck". Used by scripts/build-app.sh.
        .executable(name: "AiCheckBinary", targets: ["AiCheck"]),
    ],
    targets: [
        // Presets, prompts and engines. No UI, so everything here is unit-testable.
        .target(
            name: "AiCheckCore",
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency")]
        ),
        // Built-in correction: small models that run inside the app. Fetched by scripts/fetch-engines.sh.
        .binaryTarget(name: "onnxruntime", path: "Vendor/onnxruntime.xcframework"),
        .target(
            name: "AiCheckOffline",
            dependencies: ["onnxruntime"],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency")]
        ),
        // The menu bar app: shortcut, selection, popup and settings.
        .executableTarget(
            name: "AiCheck",
            dependencies: ["AiCheckCore", "AiCheckOffline"],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
                .enableUpcomingFeature("ApproachableConcurrency"),
            ],
            // In the app bundle the engine sits in Contents/Frameworks.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(
            name: "AiCheckCoreTests",
            dependencies: ["AiCheckCore"],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency")]
        ),
        .testTarget(
            name: "AiCheckOfflineTests",
            dependencies: ["AiCheckOffline"],
            resources: [.copy("fixtures.json")],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency")]
        ),
    ]
)
