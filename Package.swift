// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "DroidHUD",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DroidHUDCore", targets: ["DroidHUDCore"]),
        .executable(name: "droidhud", targets: ["DroidHUDCLI"]),
        .executable(name: "DroidHUD", targets: ["DroidHUD"]),
    ],
    targets: [
        .target(name: "DroidHUDCore"),
        .executableTarget(name: "DroidHUDCLI", dependencies: ["DroidHUDCore"]),
        .executableTarget(
            name: "DroidHUD",
            dependencies: ["DroidHUDCore"],
            exclude: ["Resources"]
        ),
        .testTarget(
            name: "DroidHUDCoreTests",
            dependencies: ["DroidHUDCore"],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageVersions: [.v5]
)
