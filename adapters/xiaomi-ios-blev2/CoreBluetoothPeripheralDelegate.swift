import CoreBluetooth
import Foundation

extension LiveCoreBluetoothCentralClient: CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        lock.lock()
        let isActive = (activePeripheral?.identifier == peripheral.identifier)
        lock.unlock()
        guard isActive else { return }
        if error != nil {
            centralManager?.cancelPeripheralConnection(peripheral)
            return
        }
        let fe95Services = (peripheral.services ?? []).filter { $0.uuid == BleV2Constants.serviceUUID }
        guard !fe95Services.isEmpty else {
            centralManager?.cancelPeripheralConnection(peripheral)
            return
        }
        for svc in fe95Services {
            peripheral.discoverCharacteristics(
                [BleV2Constants.txWriteCharacteristicUUID, BleV2Constants.rxNotifyCharacteristicUUID],
                for: svc
            )
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard service.uuid == BleV2Constants.serviceUUID else { return }
        lock.lock()
        guard activePeripheral?.identifier == peripheral.identifier else { lock.unlock(); return }
        if error != nil {
            lock.unlock()
            centralManager?.cancelPeripheralConnection(peripheral)
            return
        }
        var rxToEnable: CBCharacteristic?
        var readyCb: ((UUID) -> Void)?
        for char in service.characteristics ?? [] {
            if char.uuid == BleV2Constants.txWriteCharacteristicUUID { txChar005E = char }
            if char.uuid == BleV2Constants.rxNotifyCharacteristicUUID {
                rxChar005F = char
                if !char.isNotifying { rxToEnable = char }
            }
        }
        guard txChar005E != nil, let rxChar = rxChar005F else {
            lock.unlock()
            centralManager?.cancelPeripheralConnection(peripheral)
            return
        }
        if rxChar.isNotifying {
            readyCb = markPeripheralReadyLocked(peripheral.identifier)
        }
        lock.unlock()
        if let rxToEnable { peripheral.setNotifyValue(true, for: rxToEnable) }
        readyCb?(peripheral.identifier)
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == BleV2Constants.rxNotifyCharacteristicUUID else { return }
        lock.lock()
        guard activePeripheral?.identifier == peripheral.identifier else { lock.unlock(); return }
        if error != nil || !characteristic.isNotifying {
            lock.unlock()
            centralManager?.cancelPeripheralConnection(peripheral)
            return
        }
        var readyCb: ((UUID) -> Void)?
        if txChar005E != nil {
            readyCb = markPeripheralReadyLocked(peripheral.identifier)
        }
        lock.unlock()
        readyCb?(peripheral.identifier)
    }

    public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == BleV2Constants.txWriteCharacteristicUUID else { return }
        lock.lock()
        guard activePeripheral?.identifier == peripheral.identifier else { lock.unlock(); return }
        let completeCb = _onDidCompleteWrite005E
        let readyCb = _onReadyToWrite005E
        lock.unlock()
        completeCb?(1, error)
        if error == nil { readyCb?() }
    }

    public func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        lock.lock()
        guard activePeripheral?.identifier == peripheral.identifier else { lock.unlock(); return }
        let done = pendingWithoutResponseWrites
        pendingWithoutResponseWrites = 0
        let completeCb = _onDidCompleteWrite005E
        let readyCb = _onReadyToWrite005E
        lock.unlock()
        if done > 0 { completeCb?(done, nil) }
        readyCb?()
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, characteristic.uuid == BleV2Constants.rxNotifyCharacteristicUUID, let data = characteristic.value else { return }
        lock.lock()
        guard activePeripheral?.identifier == peripheral.identifier else { lock.unlock(); return }
        let cb = _onDidReceiveNotify005F
        lock.unlock()
        cb?(data)
    }

    internal struct CentralStateAction {
        let discoverPeripheral: CBPeripheral?
        let discoverPeripheralId: UUID?
        let notifyTargets: [(CBPeripheral, CBCharacteristic)]
        let shouldScan: Bool
        let droppedId: UUID?
        let disconnectCb: ((UUID, Error?) -> Void)?
    }

    internal struct WillRestorePlan {
        let connectedIds: [UUID]
        let discoverPeripheral: CBPeripheral?
        let discoverPeripheralId: UUID?
        let notifyTargets: [(CBPeripheral, CBCharacteristic)]
        let restoreCb: (([UUID]) -> Void)?
    }

    internal var hasPendingRestoreDiscovery: Bool { lock.lock(); defer { lock.unlock() }; return pendingRestoreDiscoveryId != nil }
    internal var pendingRestoreDiscoveryTargetId: UUID? { lock.lock(); defer { lock.unlock() }; return pendingRestoreDiscoveryId }

    internal func handleCentralStateUpdate(_ state: CBManagerState) -> CentralStateAction {
        lock.lock()
        switch state {
        case .unknown:
            lock.unlock()
            return CentralStateAction(discoverPeripheral: nil, discoverPeripheralId: nil, notifyTargets: [], shouldScan: false, droppedId: nil, disconnectCb: nil)
        case .poweredOn:
            let shouldScan = pendingScanOnPowerOn
            pendingScanOnPowerOn = false
            let restoreTarget = pendingRestoreDiscovery
            let restoreId = pendingRestoreDiscoveryId
            let notifyTargets = pendingRestoreNotifyTargets
            pendingRestoreDiscovery = nil
            pendingRestoreDiscoveryId = nil
            pendingRestoreNotifyTargets.removeAll()
            lock.unlock()
            return CentralStateAction(
                discoverPeripheral: restoreTarget, discoverPeripheralId: restoreId,
                notifyTargets: notifyTargets, shouldScan: shouldScan, droppedId: nil, disconnectCb: nil
            )
        case .poweredOff, .unauthorized, .unsupported, .resetting:
            let droppedId = activePeripheral?.identifier ?? restoredPeripheralId ?? connectingPeripheralId
            clearActivePeripheralLocked()
            let cb = _onDidDisconnect
            lock.unlock()
            return CentralStateAction(discoverPeripheral: nil, discoverPeripheralId: nil, notifyTargets: [], shouldScan: false, droppedId: droppedId, disconnectCb: cb)
        @unknown default:
            lock.unlock()
            return CentralStateAction(discoverPeripheral: nil, discoverPeripheralId: nil, notifyTargets: [], shouldScan: false, droppedId: nil, disconnectCb: nil)
        }
    }

    internal func handleWillRestoreState(connectedIds: [UUID], primary: CBPeripheral?, centralState: CBManagerState) -> WillRestorePlan {
        let isPoweredOn = (centralState == .poweredOn)
        var immediateNotify: [(CBPeripheral, CBCharacteristic)] = []
        var immediateDiscover: CBPeripheral?
        var immediateDiscoverId: UUID?
        lock.lock()
        if let primaryId = connectedIds.first {
            clearActivePeripheralLocked()
            activePeripheral = primary
            restoredPeripheralId = primaryId
            let targets = primary.map { bindExistingCharacteristicsLocked(on: $0) } ?? []
            if isPoweredOn {
                immediateNotify = targets
                immediateDiscover = primary
                immediateDiscoverId = primaryId
            } else {
                pendingRestoreDiscovery = primary
                pendingRestoreDiscoveryId = primaryId
                pendingRestoreNotifyTargets = targets
            }
        }
        let cb = recordRestoredConnectedIdsLocked(connectedIds)
        lock.unlock()
        return WillRestorePlan(
            connectedIds: connectedIds, discoverPeripheral: immediateDiscover,
            discoverPeripheralId: immediateDiscoverId, notifyTargets: immediateNotify, restoreCb: cb
        )
    }

    internal func applyRestoredConnectionStates(_ entries: [(id: UUID, isConnected: Bool)], centralState: CBManagerState = .unknown) -> [UUID] {
        let connectedIds = entries.filter(\.isConnected).map(\.id)
        let plan = handleWillRestoreState(connectedIds: connectedIds, primary: nil, centralState: centralState)
        if !plan.connectedIds.isEmpty { plan.restoreCb?(plan.connectedIds) }
        return connectedIds
    }

    internal func simulateCentralStateUpdateForTesting(_ state: CBManagerState) -> (discoverPeripheralId: UUID?, shouldScan: Bool, droppedId: UUID?) {
        let action = handleCentralStateUpdate(state)
        if let droppedId = action.droppedId { action.disconnectCb?(droppedId, nil) }
        return (action.discoverPeripheralId, action.shouldScan, action.droppedId)
    }

    internal func bufferReadyPeripheralForTesting(_ pid: UUID) {
        lock.lock()
        let cb = markPeripheralReadyLocked(pid)
        lock.unlock()
        cb?(pid)
    }

    func markPeripheralReadyLocked(_ pid: UUID) -> ((UUID) -> Void)? {
        guard readyNotifiedPeripheralId != pid else { return nil }
        readyNotifiedPeripheralId = pid
        if let cb = _onDidBecomeReady {
            bufferedReadyPeripheralId = nil
            return cb
        }
        bufferedReadyPeripheralId = pid
        return nil
    }

    func handleTerminalDisconnect(peripheralId: UUID, error: Error?) {
        lock.lock()
        if activePeripheral?.identifier == peripheralId || restoredPeripheralId == peripheralId || connectingPeripheralId == peripheralId {
            clearActivePeripheralLocked()
        }
        let cb = _onDidDisconnect
        lock.unlock()
        cb?(peripheralId, error)
    }

    func clearActivePeripheralLocked() {
        connectingPeripheralId = nil
        activePeripheral = nil
        restoredPeripheralId = nil
        pendingRestoreDiscovery = nil
        pendingRestoreDiscoveryId = nil
        pendingRestoreNotifyTargets.removeAll()
        txChar005E = nil
        rxChar005F = nil
        readyNotifiedPeripheralId = nil
        bufferedReadyPeripheralId = nil
        pendingWithoutResponseWrites = 0
    }

    func recordRestoredConnectedIdsLocked(_ connectedIds: [UUID]) -> (([UUID]) -> Void)? {
        guard !connectedIds.isEmpty else { return nil }
        if let cb = _onDidRestorePeripherals {
            bufferedRestoredConnectedIds.removeAll()
            return cb
        }
        bufferedRestoredConnectedIds = connectedIds
        return nil
    }

    func bindExistingCharacteristicsLocked(on peripheral: CBPeripheral) -> [(CBPeripheral, CBCharacteristic)] {
        guard let services = peripheral.services else { return [] }
        var notifyTargets: [(CBPeripheral, CBCharacteristic)] = []
        for svc in services where svc.uuid == BleV2Constants.serviceUUID {
            for char in svc.characteristics ?? [] {
                if char.uuid == BleV2Constants.txWriteCharacteristicUUID { txChar005E = char }
                if char.uuid == BleV2Constants.rxNotifyCharacteristicUUID {
                    rxChar005F = char
                    if !char.isNotifying { notifyTargets.append((peripheral, char)) }
                }
            }
        }
        return notifyTargets
    }
}
