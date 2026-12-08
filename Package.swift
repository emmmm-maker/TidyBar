// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "TidyBar",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "TidyBar", targets: ["TidyBar"])
    ],
    targets: [
        .target(
            name: "TidyBarCore",
            path: "Sources/TidyBarCore",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedFramework("IOKit"),
                .linkedFramework("Network"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .executableTarget(
            name: "TidyBar",
            dependencies: ["TidyBarCore"],
            path: "Sources/TidyBar",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .executableTarget(
            name: "TidyBarTestRunner",
            dependencies: ["TidyBarCore"],
            path: "Tests/TidyBarTestRunner"
        ),
        .testTarget(
            name: "TidyBarCoreTests",
            dependencies: ["TidyBarCore"],
            path: "Tests/TidyBarCoreTests"
        )
    ]
)
