// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "xiaomi-ios-blev2",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "XiaomiIosBleV2", targets: ["XiaomiIosBleV2"])
    ],
    targets: [
        .target(
            name: "XiaomiIosBleV2",
            path: ".",
            sources: [
                "BleV2Types.swift",
                "CoreBluetoothCentralClient.swift",
                "CoreBluetoothPeripheralDelegate.swift",
                "BleV2Transport.swift",
                "BleV2TransportTx.swift",
                "MiFitnessSqlitePicker.swift",
                "RpkOfflineInstaller.swift"
            ],
            resources: [
                .process("Resources/capsule.rpk"),
                .process("Resources/band-pro.rpk")
            ]
        )
    ]
)
