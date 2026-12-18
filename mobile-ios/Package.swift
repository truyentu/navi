// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NaviApp",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "NaviApp", targets: ["NaviApp"])
    ],
    targets: [
        .target(
            name: "NaviCoreStub",
            path: "Stubs/NaviCoreStub"
        ),
        .target(
            name: "NaviApp",
            dependencies: ["NaviCoreStub"],
            path: "NaviApp",
            resources: [
                .process("Resources/error_catalog.json")
            ]
        ),
        .testTarget(
            name: "NaviAppTests",
            dependencies: ["NaviApp", "NaviCoreStub"],
            path: "Tests"
        )
    ]
)
