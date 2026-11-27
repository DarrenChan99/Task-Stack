// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Cosmo",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.0.0"),
        .package(url: "https://github.com/sindresorhus/KeyboardShortcuts", exact: "1.15.0"),
        // FoundationModelsIntegration trait needs the macOS 27 SDK; Cosmo talks to FM directly.
        .package(url: "https://github.com/ml-explore/mlx-swift-lm", .upToNextMinor(from: "3.33.0"), traits: []),
        .package(url: "https://github.com/huggingface/swift-huggingface", from: "0.9.0"),
        .package(url: "https://github.com/huggingface/swift-transformers", from: "1.3.0"),
    ],
    targets: [
        .target(name: "CosmoCore", dependencies: [
            .product(name: "GRDB", package: "GRDB.swift"),
            .product(name: "MLXLLM", package: "mlx-swift-lm"),
            .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
            .product(name: "MLXHuggingFace", package: "mlx-swift-lm"),
            .product(name: "HuggingFace", package: "swift-huggingface"),
            .product(name: "Tokenizers", package: "swift-transformers"),
        ]),
        .executableTarget(name: "Cosmo", dependencies: ["CosmoCore", "KeyboardShortcuts"], exclude: ["Resources"],
                          swiftSettings: [.defaultIsolation(MainActor.self)]),
        // Spike + CLI for the local model: `swift run qwen-spike "<capture>"` (needs mlx.metallib next to the binary).
        .executableTarget(name: "qwen-spike", dependencies: ["CosmoCore"], path: "tools/qwen-spike"),
        .testTarget(name: "CosmoCoreTests", dependencies: ["CosmoCore"]),
    ]
)
