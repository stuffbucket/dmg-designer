// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "DMGDesigner",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DMGStudioCore", targets: ["DMGStudioCore"]),
        .executable(name: "DMGDesigner", targets: ["DMGDesigner"]),
        .executable(name: "dmgstudio", targets: ["dmgstudio"])
    ],
    targets: [
        .target(
            name: "DMGStudioCore",
            path: "Sources/DMGStudioCore"
        ),
        .executableTarget(
            name: "DMGDesigner",
            dependencies: ["DMGStudioCore"],
            path: "Sources/DMGDesigner"
        ),
        .executableTarget(
            name: "dmgstudio",
            dependencies: ["DMGStudioCore"],
            path: "Sources/dmgstudio"
        ),
        .testTarget(
            name: "DMGDesignerTests",
            dependencies: ["DMGDesigner"],
            path: "Tests/DMGDesignerTests"
        ),
        .testTarget(
            name: "DMGStudioCoreTests",
            dependencies: ["DMGStudioCore"],
            path: "Tests/DMGStudioCoreTests"
        )
    ]
)
