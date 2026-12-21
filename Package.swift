// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NoirControl",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "NoirCore",
            targets: ["NoirCore"]
        ),
        .executable(
            name: "NoirControlApp",
            targets: ["NoirControlApp"]
        )
    ],
    targets: [
        .target(
            name: "NoirCore",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation")
            ]
        ),
        .executableTarget(
            name: "NoirControlApp",
            dependencies: ["NoirCore"],
            resources: [
                .copy("Resources/noir-m1-nex.glb"),
                .copy("Resources/noir-logo.png")
            ],
            linkerSettings: [
                .linkedFramework("SceneKit"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "NoirCoreTests",
            dependencies: ["NoirCore"]
        )
    ]
)
