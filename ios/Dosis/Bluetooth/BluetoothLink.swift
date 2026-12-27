import CoreBluetooth

/// Finds the controller, connects to it, and reconnects when it comes back in range.
final class BluetoothLink: NSObject, PumpLink {
    var onState: ((LinkState) -> Void)?
    var onStatus: ((Data) -> Void)?

    private let serviceUUID = CBUUID(string: PumpProtocol.serviceUUID)
    private let commandUUID = CBUUID(string: PumpProtocol.commandUUID)
    private let statusUUID = CBUUID(string: PumpProtocol.statusUUID)

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var command: CBCharacteristic?
    private var status: CBCharacteristic?

    func start() {
        // Creating the manager is what makes iOS ask for Bluetooth permission.
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func send(_ message: Data) {
        guard let peripheral, let command else { return }
        peripheral.writeValue(message, for: command, type: .withResponse)
    }

    func readStatus() {
        guard let peripheral, let status else { return }
        peripheral.readValue(for: status)
    }

    private func search() {
        peripheral = nil
        command = nil
        status = nil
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
        peripheral.discoverCharacteristics([commandUUID, statusUUID], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        command = service.characteristics?.first { $0.uuid == commandUUID }
        status = service.characteristics?.first { $0.uuid == statusUUID }
        guard command != nil, let status else {
            central?.cancelPeripheralConnection(peripheral)
            return
        }
        peripheral.setNotifyValue(true, for: status)
    }

    /// Ready only once updates are switched on, so no run starts unseen.
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        if characteristic.isNotifying {
            onState?(.connected)
        } else {
            central?.cancelPeripheralConnection(peripheral)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if error == nil, let value = characteristic.value { onStatus?(value) }
    }
}
