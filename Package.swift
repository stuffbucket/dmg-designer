// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "DMGDesigner",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "DMGDesigner", targets: ["DMGDesigner"])
    ],
    targets: [
        .executableTarget(
            name: "DMGDesigner",
            path: "Sources/DMGDesigner"
        ),
        .testTarget(
            name: "DMGDesignerTests",
            dependencies: ["DMGDesigner"],
            path: "Tests/DMGDesignerTests"
        )
    ]
)
