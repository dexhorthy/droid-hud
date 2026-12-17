// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "DroidHUD",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DroidHUDCore", targets: ["DroidHUDCore"]),
        .executable(name: "droidhud", targets: ["DroidHUDCLI"]),
        .executable(name: "DroidHUD", targets: ["DroidHUD"]),
        .executable(name: "DroidHUDWidgets", targets: ["DroidHUDWidgets"]),
    ],
    targets: [
        .target(name: "DroidHUDCore"),
        .target(name: "DroidHUDTUI", dependencies: ["DroidHUDCore"]),
        .executableTarget(name: "DroidHUDCLI", dependencies: ["DroidHUDCore", "DroidHUDTUI"]),
        .executableTarget(
            name: "DroidHUD",
            dependencies: ["DroidHUDCore"],
            exclude: ["Resources"]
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
