// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HogWatch",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "KernCore", targets: ["KernCore"]),
        .library(name: "KernViewLogic", targets: ["KernViewLogic"]),
        .executable(name: "HogWatch", targets: ["KernApp"])
    ],
    targets: [
        .target(
            name: "CKernDarwin",
            path: "Sources/CKernDarwin",
            publicHeadersPath: "include"
        ),
        .target(
            name: "KernCore",
            dependencies: ["CKernDarwin"],
            path: "Sources/KernCore",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("AppKit"),
                .linkedLibrary("sqlite3")
            ]
        ),
        .target(
            name: "KernViewLogic",
            dependencies: ["KernCore"],
            path: "Sources/KernViewLogic",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .executableTarget(
            name: "KernApp",
            dependencies: ["KernCore", "KernViewLogic"],
            path: "Sources/KernApp",
            resources: [
                .copy("Resources")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("AppKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .testTarget(
            name: "KernCoreTests",
            dependencies: ["KernCore"],
            path: "Tests/KernCoreTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(
            name: "KernViewLogicTests",
            dependencies: ["KernViewLogic"],
            path: "Tests/KernViewLogicTests",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
