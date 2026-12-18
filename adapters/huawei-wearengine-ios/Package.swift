// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "huawei-wearengine-ios",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "HuaweiWearEngineIos", targets: ["HuaweiWearEngineIos"])
    ],
    targets: [
        .target(
            name: "HuaweiWearEngineIos",
            path: ".",
            sources: [
                "WearEngineTypes.swift",
                "WearEngineBridge.swift",
                "BgHealthMonitor.swift"
            ]
        )
    ]
)
