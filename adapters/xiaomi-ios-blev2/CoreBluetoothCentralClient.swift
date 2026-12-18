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

    private let lock = NSLock()
    private var centralManager: CBCentralManager!
    private var knownPeripherals: [UUID: CBPeripheral] = [:]
    private var activePeripheral: CBPeripheral?
    private var txChar005E: CBCharacteristic?
    private var pendingScanOnPowerOn = false
    private var _onDidReceiveNotify005F: ((Data) -> Void)?
    private var _onDidRestorePeripherals: (([UUID]) -> Void)?
    private var _onDidDisconnect: ((UUID, Error?) -> Void)?

    public var onDidReceiveNotify005F: ((Data) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return _onDidReceiveNotify005F }
        set { lock.lock(); defer { lock.unlock() }; _onDidReceiveNotify005F = newValue }
    }

    public var onDidRestorePeripherals: (([UUID]) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return _onDidRestorePeripherals }
        set { lock.lock(); defer { lock.unlock() }; _onDidRestorePeripherals = newValue }
    }

    public var onDidDisconnect: ((UUID, Error?) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return _onDidDisconnect }
        set { lock.lock(); defer { lock.unlock() }; _onDidDisconnect = newValue }
    }

    public var isBluetoothPoweredOn: Bool { centralManager.state == .poweredOn }

    public var connectedPeripheralId: UUID? {
        lock.lock(); defer { lock.unlock() }
        return activePeripheral?.identifier
    }

    public var maxWriteValueLength: Int {
        lock.lock()
        let peripheral = activePeripheral
        let char = txChar005E
        lock.unlock()
        guard let peripheral else { return BleV2Constants.defaultChunkBytes }
        let writeType: CBCharacteristicWriteType = (char?.properties.contains(.writeWithoutResponse) ?? true) ? .withoutResponse : .withResponse
        return max(20, min(BleV2Constants.defaultChunkBytes, peripheral.maximumWriteValueLength(for: writeType)))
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
        guard isBluetoothPoweredOn else {
            lock.lock(); pendingScanOnPowerOn = true; lock.unlock()
            return
        }
        centralManager.scanForPeripherals(withServices: [BleV2Constants.serviceUUID], options: nil)
    }

    public func connect(peripheralId: UUID) throws {
        lock.lock()
        var peripheral = knownPeripherals[peripheralId]
        lock.unlock()

        if peripheral == nil {
            peripheral = centralManager.retrievePeripherals(withIdentifiers: [peripheralId]).first
                ?? centralManager.retrieveConnectedPeripherals(withServices: [BleV2Constants.serviceUUID])
                    .first(where: { $0.identifier == peripheralId })
            if let found = peripheral {
                lock.lock(); knownPeripherals[peripheralId] = found; lock.unlock()
            }
        }
        guard let target = peripheral else { throw BleV2AdapterError.notConnected }
        target.delegate = self
        centralManager.connect(target, options: nil)
    }

    public func writeChunkTo005E(_ chunk: Data) throws {
        lock.lock()
        let peripheral = activePeripheral
        let char = txChar005E
        lock.unlock()
        guard let peripheral, let char else { throw BleV2AdapterError.notConnected }
        let writeType: CBCharacteristicWriteType = char.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        if writeType == .withoutResponse && !peripheral.canSendWriteWithoutResponse {
            throw BleV2AdapterError.queueFull
        }
        peripheral.writeValue(chunk, for: char, type: writeType)
    }

    public func cancelPeripheralConnection(peripheralId: UUID) {
        lock.lock()
        let target: CBPeripheral? = knownPeripherals[peripheralId]
            ?? (activePeripheral?.identifier == peripheralId ? activePeripheral : nil)
        if activePeripheral?.identifier == peripheralId {
            activePeripheral = nil
            txChar005E = nil
        }
        lock.unlock()
        guard let target else { return }
        centralManager.cancelPeripheralConnection(target)
    }

    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            lock.lock()
            let shouldScan = pendingScanOnPowerOn
            pendingScanOnPowerOn = false
            lock.unlock()
            if shouldScan {
                central.scanForPeripherals(withServices: [BleV2Constants.serviceUUID], options: nil)
            }
            return
        }
        lock.lock()
        let droppedId = activePeripheral?.identifier
        activePeripheral = nil
        txChar005E = nil
        let cb = _onDidDisconnect
        lock.unlock()
        if let droppedId { cb?(droppedId, nil) }
    }

    public func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let restored = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral]) ?? []
        var notifyTargets: [(CBPeripheral, CBCharacteristic)] = []
        lock.lock()
        for peripheral in restored {
            knownPeripherals[peripheral.identifier] = peripheral
            peripheral.delegate = self
            if peripheral.state == .connected {
                activePeripheral = peripheral
                notifyTargets.append(contentsOf: bindExistingCharacteristicsLocked(on: peripheral))
            }
        }
        let cb = _onDidRestorePeripherals
        lock.unlock()
        for (peripheral, char) in notifyTargets {
            peripheral.setNotifyValue(true, for: char)
        }
        for peripheral in restored where peripheral.state == .connected {
            peripheral.discoverServices([BleV2Constants.serviceUUID])
        }
        cb?(restored.map(\.identifier))
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        lock.lock(); knownPeripherals[peripheral.identifier] = peripheral; lock.unlock()
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        lock.lock()
        knownPeripherals[peripheral.identifier] = peripheral
        activePeripheral = peripheral
        lock.unlock()
        peripheral.delegate = self
        peripheral.discoverServices([BleV2Constants.serviceUUID])
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        lock.lock()
        if activePeripheral?.identifier == peripheral.identifier {
            activePeripheral = nil
            txChar005E = nil
        }
        let cb = _onDidDisconnect
        lock.unlock()
        cb?(peripheral.identifier, error)
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        lock.lock()
        if activePeripheral?.identifier == peripheral.identifier {
            activePeripheral = nil
            txChar005E = nil
        }
        let cb = _onDidDisconnect
        lock.unlock()
        cb?(peripheral.identifier, error)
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
            if char.uuid == BleV2Constants.txWriteCharacteristicUUID {
                lock.lock(); txChar005E = char; lock.unlock()
            }
            if char.uuid == BleV2Constants.rxNotifyCharacteristicUUID {
                peripheral.setNotifyValue(true, for: char)
            }
        }
    }

    public func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {}

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, characteristic.uuid == BleV2Constants.rxNotifyCharacteristicUUID, let data = characteristic.value else { return }
        lock.lock(); let cb = _onDidReceiveNotify005F; lock.unlock()
        cb?(data)
    }

    private func bindExistingCharacteristicsLocked(on peripheral: CBPeripheral) -> [(CBPeripheral, CBCharacteristic)] {
        guard let services = peripheral.services else { return [] }
        var notifyTargets: [(CBPeripheral, CBCharacteristic)] = []
        for svc in services where svc.uuid == BleV2Constants.serviceUUID {
            for char in svc.characteristics ?? [] {
                if char.uuid == BleV2Constants.txWriteCharacteristicUUID { txChar005E = char }
                if char.uuid == BleV2Constants.rxNotifyCharacteristicUUID { notifyTargets.append((peripheral, char)) }
            }
        }
        return notifyTargets
    }
}
