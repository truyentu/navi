import CoreBluetooth
import Foundation

public enum BleV2Constants {
    public static let serviceUUID = CBUUID(string: "FE95")
    public static let txWriteCharacteristicUUID = CBUUID(string: "005E")
    public static let rxNotifyCharacteristicUUID = CBUUID(string: "005F")
    public static let restorationIdentifier = "vn.navi.xiaomi.blev2.central"
    public static let defaultChunkBytes = 244
    public static let defaultLeastPrivilegeCapability: UInt32 = 0x0000_0003
    public static let linkLossTimeoutMs: UInt64 = 10_000
    public static let maxPendingChunks = 64
}

public protocol BleCentralClientProtocol: AnyObject {
    var isBluetoothPoweredOn: Bool { get }
    var restorationIdentifier: String { get }
    var connectedPeripheralId: UUID? { get }
    var maxWriteValueLength: Int { get }
    var onDidReceiveNotify005F: ((Data) -> Void)? { get set }
    var onDidRestorePeripherals: (([UUID]) -> Void)? { get set }
    var onDidDisconnect: ((UUID, Error?) -> Void)? { get set }

    func startScanningForFE95()
    func connect(peripheralId: UUID) throws
    func writeChunkTo005E(_ chunk: Data) throws
    func cancelPeripheralConnection(peripheralId: UUID)
}

public final class LiveCoreBluetoothCentralClient: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate, BleCentralClientProtocol {
    public let restorationIdentifier: String
    public var onDidReceiveNotify005F: ((Data) -> Void)?
    public var onDidRestorePeripherals: (([UUID]) -> Void)?
    public var onDidDisconnect: ((UUID, Error?) -> Void)?

    private var centralManager: CBCentralManager!
    private var knownPeripherals: [UUID: CBPeripheral] = [:]
    private var activePeripheral: CBPeripheral?
    private var txChar005E: CBCharacteristic?

    public var isBluetoothPoweredOn: Bool { centralManager.state == .poweredOn }
    public var connectedPeripheralId: UUID? { activePeripheral?.identifier }
    public var maxWriteValueLength: Int {
        guard let p = activePeripheral else { return BleV2Constants.defaultChunkBytes }
        return max(20, min(BleV2Constants.defaultChunkBytes, p.maximumWriteValueLength(for: .withoutResponse)))
    }

    public init(
        restorationIdentifier: String = BleV2Constants.restorationIdentifier,
        queue: DispatchQueue? = DispatchQueue(label: "vn.navi.xiaomi.blev2.cb")
    ) {
        self.restorationIdentifier = restorationIdentifier
        super.init()
        let options: [String: Any] = [
            CBCentralManagerOptionRestoreIdentifierKey: restorationIdentifier,
            CBCentralManagerOptionShowPowerAlertKey: true
        ]
        self.centralManager = CBCentralManager(delegate: self, queue: queue, options: options)
    }

    public func startScanningForFE95() {
        guard isBluetoothPoweredOn else { return }
        centralManager.scanForPeripherals(withServices: [BleV2Constants.serviceUUID], options: nil)
    }

    public func connect(peripheralId: UUID) throws {
        guard let peripheral = knownPeripherals[peripheralId] else {
            throw BleV2AdapterError.notConnected
        }
        peripheral.delegate = self
        centralManager.connect(peripheral, options: nil)
    }

    public func writeChunkTo005E(_ chunk: Data) throws {
        guard let peripheral = activePeripheral, let char = txChar005E else {
            throw BleV2AdapterError.notConnected
        }
        peripheral.writeValue(chunk, for: char, type: .withoutResponse)
    }

    public func cancelPeripheralConnection(peripheralId: UUID) {
        guard let peripheral = knownPeripherals[peripheralId] ?? activePeripheral else { return }
        centralManager.cancelPeripheralConnection(peripheral)
        if activePeripheral?.identifier == peripheralId {
            activePeripheral = nil
            txChar005E = nil
        }
    }

    public func centralManagerDidUpdateState(_ central: CBCentralManager) {}

    public func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let restored = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral]) ?? []
        for peripheral in restored {
            knownPeripherals[peripheral.identifier] = peripheral
            peripheral.delegate = self
            if peripheral.state == .connected {
                activePeripheral = peripheral
                peripheral.discoverServices([BleV2Constants.serviceUUID])
            }
        }
        onDidRestorePeripherals?(restored.map(\.identifier))
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        knownPeripherals[peripheral.identifier] = peripheral
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        activePeripheral = peripheral
        peripheral.delegate = self
        peripheral.discoverServices([BleV2Constants.serviceUUID])
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        onDidDisconnect?(peripheral.identifier, error)
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        if activePeripheral?.identifier == peripheral.identifier {
            activePeripheral = nil
            txChar005E = nil
        }
        onDidDisconnect?(peripheral.identifier, error)
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let services = peripheral.services else { return }
        for svc in services where svc.uuid == BleV2Constants.serviceUUID {
            peripheral.discoverCharacteristics(
                [BleV2Constants.txWriteCharacteristicUUID, BleV2Constants.rxNotifyCharacteristicUUID],
                for: svc
            )
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil, let chars = service.characteristics else { return }
        for char in chars {
            if char.uuid == BleV2Constants.txWriteCharacteristicUUID { txChar005E = char }
            if char.uuid == BleV2Constants.rxNotifyCharacteristicUUID { peripheral.setNotifyValue(true, for: char) }
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, characteristic.uuid == BleV2Constants.rxNotifyCharacteristicUUID, let data = characteristic.value else { return }
        onDidReceiveNotify005F?(data)
    }
}
