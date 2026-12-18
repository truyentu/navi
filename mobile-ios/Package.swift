// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NaviApp",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "NaviApp", targets: ["NaviApp"])
    ],
    dependencies: [
        .package(path: "../adapters/xiaomi-ios-blev2"),
        .package(path: "../adapters/huawei-wearengine-ios")
    ],
    targets: [
        .target(
            name: "NaviCoreStub",
            path: "Stubs/NaviCoreStub"
        ),
        .target(
            name: "NaviApp",
            dependencies: [
                "NaviCoreStub",
                .product(name: "XiaomiIosBleV2", package: "xiaomi-ios-blev2"),
                .product(name: "HuaweiWearEngineIos", package: "huawei-wearengine-ios")
            ],
            path: "NaviApp",
            resources: [
                .process("Resources/error_catalog.json")
            ]
        ),
        .testTarget(
            name: "NaviAppTests",
            dependencies: [
                "NaviApp",
                "NaviCoreStub",
                .product(name: "XiaomiIosBleV2", package: "xiaomi-ios-blev2"),
                .product(name: "HuaweiWearEngineIos", package: "huawei-wearengine-ios")
            ],
            path: "Tests"
        )
    ]
)
