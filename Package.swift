// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DynamicNotch",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "DynamicNotch", targets: ["DynamicNotch"])
    ],
    targets: [
        .target(
            name: "DynamicNotchCore",
            path: "Sources/DynamicNotchCore"
        ),
        .executableTarget(
            name: "DynamicNotch",
            dependencies: ["DynamicNotchCore"],
            path: "Sources/DynamicNotch",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ScriptingBridge"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("CoreGraphics"),
            ]
        ),
        .testTarget(
            name: "DynamicNotchCoreTests",
            dependencies: ["DynamicNotchCore"],
            path: "Tests/DynamicNotchCoreTests"
        ),
    ]
)
