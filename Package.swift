// swift-tools-version:5.10
import PackageDescription

// View modes and the design tokens are SwiftUI-only and carry no `#if os(macOS)` guards, so
// other platforms (the Linux CI job) leave them out of the app target's stub build.
#if os(macOS)
let macOnlyAppSources: [String] = []
#else
let macOnlyAppSources = ["UI/Modes", "UI/Theme/DS.swift"]
#endif

let package = Package(
    name: "DroidHUD",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DroidHUDCore", targets: ["DroidHUDCore"]),
        .executable(name: "droidhud", targets: ["DroidHUDCLI"]),
        // Not "DroidHUD": on a case-insensitive disk that name shares .build paths with the
        // "droidhud" CLI, and the two links overwrite each other's object list.
        .executable(name: "DroidHUDApp", targets: ["DroidHUD"]),
        .executable(name: "DroidHUDWidgets", targets: ["DroidHUDWidgets"]),
    ],
    targets: [
        .target(name: "DroidHUDCore"),
        .target(name: "DroidHUDTUI", dependencies: ["DroidHUDCore"]),
        .executableTarget(name: "DroidHUDCLI", dependencies: ["DroidHUDCore", "DroidHUDTUI"]),
        .executableTarget(
            name: "DroidHUD",
            dependencies: ["DroidHUDCore"],
            exclude: ["Resources"] + macOnlyAppSources
        ),
        // WidgetKit extension; scripts/bundle-app.sh wraps it in Contents/PlugIns/DroidHUDWidgets.appex.
        .executableTarget(
            name: "DroidHUDWidgets",
            dependencies: ["DroidHUDCore"],
            exclude: ["Resources"],
            linkerSettings: [.linkedFramework("WidgetKit", .when(platforms: [.macOS]))]
        ),
        .testTarget(
            name: "DroidHUDCoreTests",
            dependencies: ["DroidHUDCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "DroidHUDTUITests", dependencies: ["DroidHUDTUI", "DroidHUDCore"]),
    ],
    swiftLanguageVersions: [.v5]
)
