// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Tuck",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Tuck", targets: ["Tuck"]),
        .library(name: "TuckCore", targets: ["TuckCore"]),
    ],
    targets: [
        // Pure logic: which section an item is in, where to drop it to move it. No AppKit.
        .target(name: "TuckCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        // The app: control items in the menu bar, item discovery, moving items, settings window.
        .executableTarget(name: "Tuck", dependencies: ["TuckCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "TuckCoreTests", dependencies: ["TuckCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
