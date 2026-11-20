// swift-tools-version: 6.2
import PackageDescription

// ponytail: CLT ships Testing.framework outside the default search path; drop these flags under full Xcode 26.
let clt = "/Library/Developer/CommandLineTools/Library/Developer"
let testFlags: [LinkerSetting] = [.unsafeFlags(["-F\(clt)/Frameworks", "-Xlinker", "-rpath", "-Xlinker", "\(clt)/Frameworks", "-Xlinker", "-rpath", "-Xlinker", "\(clt)/usr/lib"])]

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
        .testTarget(name: "CosmoCoreTests", dependencies: ["CosmoCore"],
                    swiftSettings: [.unsafeFlags(["-F\(clt)/Frameworks"])], linkerSettings: testFlags),
    ]
)
