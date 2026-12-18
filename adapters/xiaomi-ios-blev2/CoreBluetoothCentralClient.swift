import CoreBluetooth
import Foundation

public final class LiveCoreBluetoothCentralClient: NSObject, CBCentralManagerDelegate, BleCentralClientProtocol {
    public let restorationIdentifier: String
    public var isConnectionAsync: Bool { true }

    let lock = NSLock()
    var centralManager: CBCentralManager?
    var knownPeripherals: [UUID: CBPeripheral] = [:]
    var connectingPeripheralId: UUID?
    var activePeripheral: CBPeripheral?
    var txChar005E: CBCharacteristic?
    var rxChar005F: CBCharacteristic?
    var readyNotifiedPeripheralId: UUID?
    var bufferedReadyPeripheralId: UUID?
    var pendingWithoutResponseWrites = 0
    var pendingScanOnPowerOn = false
    var bufferedRestoredConnectedIds: [UUID] = []

    var _onDidDiscoverPeripheral: ((UUID, String?, Int) -> Void)?
    var _onDidBecomeReady: ((UUID) -> Void)?
    var _onDidReceiveNotify005F: ((Data) -> Void)?
    var _onDidCompleteWrite005E: ((Int, Error?) -> Void)?
    var _onReadyToWrite005E: (() -> Void)?
    var _onDidRestorePeripherals: (([UUID]) -> Void)?
    var _onDidDisconnect: ((UUID, Error?) -> Void)?

    public var onDidDiscoverPeripheral: ((UUID, String?, Int) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return _onDidDiscoverPeripheral }
        set { lock.lock(); defer { lock.unlock() }; _onDidDiscoverPeripheral = newValue }
    }
    public var onDidBecomeReady: ((UUID) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return _onDidBecomeReady }
        set {
            lock.lock()
            _onDidBecomeReady = newValue
            let pendingReady = (newValue != nil) ? bufferedReadyPeripheralId : nil
            if pendingReady != nil { bufferedReadyPeripheralId = nil }
            lock.unlock()
            if let pendingReady { newValue?(pendingReady) }
        }
    }
    public var onDidReceiveNotify005F: ((Data) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return _onDidReceiveNotify005F }
        set { lock.lock(); defer { lock.unlock() }; _onDidReceiveNotify005F = newValue }
    }
    public var onDidCompleteWrite005E: ((Int, Error?) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return _onDidCompleteWrite005E }
        set { lock.lock(); defer { lock.unlock() }; _onDidCompleteWrite005E = newValue }
    }
    public var onReadyToWrite005E: (() -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return _onReadyToWrite005E }
        set { lock.lock(); defer { lock.unlock() }; _onReadyToWrite005E = newValue }
    }
    public var onDidRestorePeripherals: (([UUID]) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return _onDidRestorePeripherals }
        set {
            lock.lock()
            _onDidRestorePeripherals = newValue
            let pending = (newValue != nil && !bufferedRestoredConnectedIds.isEmpty) ? bufferedRestoredConnectedIds : []
            if !pending.isEmpty { bufferedRestoredConnectedIds.removeAll() }
            lock.unlock()
            if !pending.isEmpty { newValue?(pending) }
        }
    }
    public var onDidDisconnect: ((UUID, Error?) -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return _onDidDisconnect }
        set { lock.lock(); defer { lock.unlock() }; _onDidDisconnect = newValue }
    }

    public var isBluetoothPoweredOn: Bool { centralManager?.state == .poweredOn }
    public var connectedPeripheralId: UUID? { lock.lock(); defer { lock.unlock() }; return activePeripheral?.identifier }

    public var canWriteWithoutResponse: Bool {
        lock.lock()
        let peripheral = activePeripheral
        let char = txChar005E
        lock.unlock()
        guard let peripheral, let char, peripheral.state == .connected else { return false }
        return char.properties.contains(.writeWithoutResponse) ? peripheral.canSendWriteWithoutResponse : true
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
        let bgModes = (Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]) ?? []
        var options: [String: Any] = [CBCentralManagerOptionShowPowerAlertKey: true]
        if bgModes.contains("bluetooth-central") {
            options[CBCentralManagerOptionRestoreIdentifierKey] = restorationIdentifier
        }
        self.centralManager = CBCentralManager(delegate: self, queue: queue, options: options)
    }

    internal init(restorationIdentifierForTesting: String) {
        self.restorationIdentifier = restorationIdentifierForTesting
        super.init()
    }

    public func startScanningForFE95() {
        guard let centralManager else { return }
        lock.lock()
        if centralManager.state == .poweredOn {
            pendingScanOnPowerOn = false
            lock.unlock()
            centralManager.scanForPeripherals(withServices: [BleV2Constants.serviceUUID], options: nil)
            return
        }
        pendingScanOnPowerOn = true
        let becamePoweredOn = (centralManager.state == .poweredOn)
        if becamePoweredOn { pendingScanOnPowerOn = false }
        lock.unlock()
        if becamePoweredOn {
            centralManager.scanForPeripherals(withServices: [BleV2Constants.serviceUUID], options: nil)
        }
    }

    public func connect(peripheralId: UUID) throws {
        guard let centralManager else { throw BleV2AdapterError.notConnected }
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
        var previousToCancel: CBPeripheral?
        lock.lock()
        if let prev = activePeripheral, prev.identifier != peripheralId {
            previousToCancel = prev
            clearActivePeripheralLocked()
        } else if let prevId = connectingPeripheralId, prevId != peripheralId {
            previousToCancel = knownPeripherals[prevId]
            clearActivePeripheralLocked()
        }
        connectingPeripheralId = peripheralId
        readyNotifiedPeripheralId = nil
        bufferedReadyPeripheralId = nil
        lock.unlock()
        if let previousToCancel { centralManager.cancelPeripheralConnection(previousToCancel) }
        target.delegate = self
        centralManager.connect(target, options: nil)
    }

    public func writeChunkTo005E(_ chunk: Data) throws {
        lock.lock()
        let peripheral = activePeripheral
        let char = txChar005E
        lock.unlock()
        guard let peripheral, let char, peripheral.state == .connected else { throw BleV2AdapterError.notConnected }
        let writeType: CBCharacteristicWriteType = char.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        if writeType == .withoutResponse {
            guard peripheral.canSendWriteWithoutResponse else { throw BleV2AdapterError.queueFull }
            lock.lock()
            guard activePeripheral?.identifier == peripheral.identifier else {
                lock.unlock(); throw BleV2AdapterError.notConnected
            }
            pendingWithoutResponseWrites += 1
            lock.unlock()
            peripheral.writeValue(chunk, for: char, type: .withoutResponse)
            if peripheral.canSendWriteWithoutResponse {
                lock.lock()
                let isSame = (activePeripheral?.identifier == peripheral.identifier)
                let done = isSame ? pendingWithoutResponseWrites : 0
                if isSame { pendingWithoutResponseWrites = 0 }
                let cb = _onDidCompleteWrite005E
                lock.unlock()
                if done > 0 { cb?(done, nil) }
            }
            return
        }
        peripheral.writeValue(chunk, for: char, type: .withResponse)
    }

    public func cancelPeripheralConnection(peripheralId: UUID) {
        lock.lock()
        let target: CBPeripheral? = knownPeripherals[peripheralId]
            ?? (activePeripheral?.identifier == peripheralId ? activePeripheral : nil)
        if activePeripheral?.identifier == peripheralId || connectingPeripheralId == peripheralId {
            clearActivePeripheralLocked()
        }
        lock.unlock()
        guard let target else { return }
        centralManager?.cancelPeripheralConnection(target)
    }

    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        lock.lock()
        if central.state == .poweredOn {
            let shouldScan = pendingScanOnPowerOn
            pendingScanOnPowerOn = false
            lock.unlock()
            if shouldScan {
                central.scanForPeripherals(withServices: [BleV2Constants.serviceUUID], options: nil)
            }
            return
        }
        let droppedId = activePeripheral?.identifier ?? connectingPeripheralId
        clearActivePeripheralLocked()
        let cb = _onDidDisconnect
        lock.unlock()
        if let droppedId { cb?(droppedId, nil) }
    }

    public func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let restored = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral]) ?? []
        let connected = restored.filter { $0.state == .connected }
        var notifyTargets: [(CBPeripheral, CBCharacteristic)] = []
        lock.lock()
        for peripheral in restored {
            knownPeripherals[peripheral.identifier] = peripheral
            peripheral.delegate = self
        }
        let primary = connected.first
        if let primary {
            clearActivePeripheralLocked()
            activePeripheral = primary
            notifyTargets = bindExistingCharacteristicsLocked(on: primary)
        }
        let connectedIds = connected.map(\.identifier)
        let cb = recordRestoredConnectedIdsLocked(connectedIds)
        lock.unlock()
        for (peripheral, char) in notifyTargets { peripheral.setNotifyValue(true, for: char) }
        if let primary { primary.discoverServices([BleV2Constants.serviceUUID]) }
        if !connectedIds.isEmpty { cb?(connectedIds) }
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        lock.lock()
        knownPeripherals[peripheral.identifier] = peripheral
        let cb = _onDidDiscoverPeripheral
        lock.unlock()
        cb?(peripheral.identifier, peripheral.name, RSSI.intValue)
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        lock.lock()
        knownPeripherals[peripheral.identifier] = peripheral
        let isExpected = (connectingPeripheralId == peripheral.identifier || activePeripheral?.identifier == peripheral.identifier)
        guard isExpected else {
            lock.unlock()
            central.cancelPeripheralConnection(peripheral)
            return
        }
        clearActivePeripheralLocked()
        activePeripheral = peripheral
        lock.unlock()
        peripheral.delegate = self
        peripheral.discoverServices([BleV2Constants.serviceUUID])
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        handleTerminalDisconnect(peripheralId: peripheral.identifier, error: error)
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        handleTerminalDisconnect(peripheralId: peripheral.identifier, error: error)
    }
}
