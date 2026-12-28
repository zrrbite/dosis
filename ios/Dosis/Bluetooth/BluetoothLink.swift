import CoreBluetooth

/// Finds the controller, connects to it, and reconnects when it comes back in range.
final class BluetoothLink: NSObject, PumpLink {
    var onState: ((LinkState) -> Void)?
    var onStatus: ((Data) -> Void)?
    var onButtons: ((Data) -> Void)?

    private let serviceUUID = CBUUID(string: PumpProtocol.serviceUUID)
    private let commandUUID = CBUUID(string: PumpProtocol.commandUUID)
    private let statusUUID = CBUUID(string: PumpProtocol.statusUUID)
    private let buttonsUUID = CBUUID(string: PumpProtocol.buttonsUUID)

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var command: CBCharacteristic?
    /// The status and the button times, which the controller sends when they change.
    private var updates: [CBCharacteristic] = []

    func start() {
        // Creating the manager is what makes iOS ask for Bluetooth permission.
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func send(_ message: Data) {
        guard let peripheral, let command else { return }
        peripheral.writeValue(message, for: command, type: .withResponse)
    }

    func read() {
        for characteristic in updates { peripheral?.readValue(for: characteristic) }
    }

    private func search() {
        peripheral = nil
        command = nil
        updates = []
        onState?(.searching)
        central?.scanForPeripherals(withServices: [serviceUUID])
    }
}

extension BluetoothLink: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: search()
        case .unauthorized: onState?(.notAllowed)
        default: onState?(.bluetoothOff)
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi: NSNumber) {
        central.stopScan()
        self.peripheral = peripheral
        peripheral.delegate = self
        central.connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([serviceUUID])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        search()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        search()
    }
}

extension BluetoothLink: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == serviceUUID }) else {
            central?.cancelPeripheralConnection(peripheral)
            return
        }
        peripheral.discoverCharacteristics([commandUUID, statusUUID, buttonsUUID], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        command = service.characteristics?.first { $0.uuid == commandUUID }
        updates = service.characteristics?.filter { [statusUUID, buttonsUUID].contains($0.uuid) } ?? []
        guard command != nil, updates.count == 2 else {
            central?.cancelPeripheralConnection(peripheral)
            return
        }
        for characteristic in updates { peripheral.setNotifyValue(true, for: characteristic) }
    }

    /// Ready only once updates are switched on, so no run starts unseen.
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        if characteristic.isNotifying {
            if updates.allSatisfy(\.isNotifying) { onState?(.connected) }
        } else {
            central?.cancelPeripheralConnection(peripheral)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let value = characteristic.value else { return }
        if characteristic.uuid == statusUUID { onStatus?(value) } else { onButtons?(value) }
    }
}
