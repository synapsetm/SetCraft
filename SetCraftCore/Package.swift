// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SetCraftCore",
    platforms: [
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .library(name: "SetCraftCore", targets: ["SetCraftCore"])
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.0.0")
    ],
    targets: [
        .binaryTarget(
            name: "TagLib",
            path: "Vendor/TagLib.xcframework"
        ),
        .binaryTarget(
            name: "Aubio",
            path: "Vendor/aubio.xcframework"
        ),
        .binaryTarget(
            name: "KeyFinder",
            path: "Vendor/KeyFinder.xcframework"
        ),
        .target(
            name: "SetCraftCoreObjC",
            dependencies: ["TagLib"],
            path: "Sources/SetCraftCoreObjC",
            publicHeadersPath: "include",
            cxxSettings: [
                .define("TAGLIB_STATIC")
            ],
            linkerSettings: [
                .linkedLibrary("c++"),
                .linkedFramework("Accelerate"),
                .linkedFramework("AudioToolbox")
            ]
        ),
        .target(
            name: "SetCraftCore",
            dependencies: [
                "SetCraftCoreObjC",
                .product(name: "GRDB", package: "GRDB.swift")
            ],
            path: "Sources/SetCraftCore"
        ),
        // aubio und libKeyFinder (GPLv3) als Vergleichswerte für den Mess-Harness.
        // Gehören NICHT ins Produkt `SetCraftCore`: Die Apps dürfen sie nicht
        // linken, sonst wird jedes ausgelieferte Binary wieder zum GPL-Werk
        // (README → Licenses).
        .target(
            name: "GPLBaselinesBridge",
            dependencies: ["Aubio", "KeyFinder"],
            path: "Sources/GPLBaselinesBridge",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedLibrary("c++"),
                .linkedFramework("Accelerate"),
                .linkedFramework("AudioToolbox")
            ]
        ),
        .target(
            name: "GPLBaselines",
            dependencies: ["SetCraftCore", "GPLBaselinesBridge"],
            path: "Sources/GPLBaselines"
        ),
        // Mess-Harness für Key- und Tempo-Erkennung (KEY-spec §7, BPM-spec §7).
        // Nur für die Kommandozeile; die Apps linken ihn nicht.
        .executableTarget(
            name: "KeyBench",
            dependencies: ["SetCraftCore", "GPLBaselines"],
            path: "Sources/KeyBench"
        ),
        .testTarget(
            name: "SetCraftCoreTests",
            dependencies: [
                "SetCraftCore", "GPLBaselines",
                // Für Migrationstests direkt auf der Datenbank.
                .product(name: "GRDB", package: "GRDB.swift")
            ],
            path: "Tests/SetCraftCoreTests"
        )
    ],
    cxxLanguageStandard: .cxx17
)
