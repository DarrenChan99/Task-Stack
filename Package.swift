// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Cosmo",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.0.0"),
        .package(url: "https://github.com/sindresorhus/KeyboardShortcuts", exact: "1.15.0"),
    ],
    targets: [
        .target(name: "CosmoCore", dependencies: [.product(name: "GRDB", package: "GRDB.swift")]),
        .executableTarget(name: "Cosmo", dependencies: ["CosmoCore", "KeyboardShortcuts"], exclude: ["Resources"],
                          swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(name: "CosmoCoreTests", dependencies: ["CosmoCore"]),
    ]
)
