// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BNPaste",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "BNPasteCore",
            targets: ["BNPasteCore"]
        ),
        .executable(
            name: "BNPaste",
            targets: ["BNPaste"]
        )
    ],
    targets: [
        .target(
            name: "BNPasteCore",
            path: "Sources/BNPasteCore"
        ),
        .executableTarget(
            name: "BNPaste",
            dependencies: ["BNPasteCore"],
            path: "Sources/BNPaste",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        ),
        .testTarget(
            name: "BNPasteCoreTests",
            dependencies: ["BNPasteCore"],
            path: "Tests/BNPasteCoreTests"
        )
    ]
)
