// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "BrickCore",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "BrickCore", targets: ["BrickCore"]),
        .library(name: "StageFiles", targets: ["StageFiles"]),
        .library(name: "GameSession", targets: ["GameSession"]),
        .library(name: "StageBot", targets: ["StageBot"]),
        .library(name: "StageGenerator", targets: ["StageGenerator"]),
        .executable(name: "golden-replays", targets: ["GoldenReplaysTool"]),
        .executable(name: "bench", targets: ["Bench"]),
        .executable(name: "stage-generator", targets: ["StageGeneratorTool"]),
    ],
    targets: [
        // The simulation. Pure Swift: no Foundation, no UI frameworks.
        .target(name: "BrickCore"),
        // Reading and writing stage files. Kept apart because it needs Foundation.
        .target(name: "StageFiles", dependencies: ["BrickCore"]),
        // A play as the screen drives it: real-time ticks, aiming, launching. No UI code.
        .target(name: "GameSession", dependencies: ["BrickCore"]),
        // The bot player that playtests stages. Pure Swift, like BrickCore.
        .target(name: "StageBot", dependencies: ["BrickCore"]),
        // The Mac stage-generation tool's logic: recipes, building lines, rule
        // checks, ranking, reports. Not part of the app, so Foundation is fine.
        .target(name: "StageGenerator", dependencies: ["BrickCore", "StageBot", "StageFiles"]),
        // `swift run golden-replays [check|record]`: checks or records the golden replays.
        .executableTarget(name: "GoldenReplaysTool", dependencies: ["StageFiles", "BrickCore"]),
        // `swift run -c release bench`: times volleys and the aim preview.
        .executableTarget(name: "Bench", dependencies: ["StageFiles", "BrickCore"]),
        // `swift run -c release stage-generator generate`: builds, playtests and ranks candidate stages.
        .executableTarget(name: "StageGeneratorTool", dependencies: ["StageGenerator", "StageBot", "StageFiles", "BrickCore"]),
        .testTarget(name: "BrickCoreTests", dependencies: ["BrickCore"]),
        .testTarget(name: "StageFilesTests", dependencies: ["StageFiles", "BrickCore"]),
        .testTarget(name: "GameSessionTests", dependencies: ["GameSession", "BrickCore"]),
        .testTarget(name: "StageBotTests", dependencies: ["StageBot", "BrickCore"]),
        .testTarget(name: "StageGeneratorTests", dependencies: ["StageGenerator", "StageBot", "StageFiles", "BrickCore"]),
    ]
)
