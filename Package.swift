// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ExpanderPlus",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/jpsim/Yams.git", from: "5.1.0")
    ],
    targets: [
        .target(
            name: "ExpanderCore",
            dependencies: ["Yams"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(
            name: "ExpanderPlus",
            dependencies: ["ExpanderCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "ExpanderCoreTests",
            dependencies: ["ExpanderCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
