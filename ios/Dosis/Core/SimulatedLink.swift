import Foundation

/// Stands in for the controller in the iOS Simulator, which has no Bluetooth, and in tests.
/// It follows the same rules as firmware/dosis_controller/pump_controller.h.
final class SimulatedLink: PumpLink {
    var onState: ((LinkState) -> Void)?
    var onStatus: ((Data) -> Void)?
    var onButtons: ((Data) -> Void)?

    private(set) var sent: [Data] = []
    private(set) var buttons = PumpTimes()
    private var status = PumpStatus()
    private var lastAppID: UInt16 = 0
    private var pumpStartedAt = Date()
    private var timer: Timer?

    func start() { connect() }

    func connect() { onState?(.connected) }

    func disconnect() {
        if status.runID != PumpProtocol.buttonRunID { end(.linkLost) }
        onState?(.searching)
    }

    func restart() {
        timer?.invalidate()
        status = PumpStatus()
    }

    func pressButton(_ pump: Pump) {
        if status.state == .running {
            if status.pump == pump { end(.stopped) }
        } else if buttons[pump] > 0 && status.powered {
            begin(PumpProtocol.buttonRunID, PumpTimes([pump: buttons[pump]]))
        }
    }

    func setPowered(_ powered: Bool) {
        status.powered = powered
        if !powered { end(.noPower) }
        publish()
    }

    func send(_ message: Data) {
        sent.append(message)
        let bytes = [UInt8](message)
        if bytes == [0] {
            end(.stopped)
        } else if bytes.count == 9, bytes[0] == 1, let times = PumpTimes(Data(bytes[3...])) {
            let id = UInt16(bytes[1]) | UInt16(bytes[2]) << 8
            guard status.state != .running, id != PumpProtocol.buttonRunID, id != lastAppID else { return }
            lastAppID = id
            begin(id, times)
        } else if bytes.count == 7, bytes[0] == 2, let times = PumpTimes(Data(bytes[1...])), isValid(times) {
            buttons = times
            onButtons?(times.data)
        }
    }

    func read() {
        publish()
        onButtons?(buttons.data)
    }

    private func isValid(_ times: PumpTimes) -> Bool {
        Pump.allCases.allSatisfy { times[$0] == 0 || PumpProtocol.runMilliseconds.contains(times[$0]) }
    }

    private func begin(_ id: UInt16, _ times: PumpTimes) {
        status = PumpStatus(runID: id, powered: status.powered, times: times)
        if !isValid(times) || times.total == 0 {
            status.state = .rejected
        } else if !status.powered {
            status.state = .noPower
        } else {
            status.state = .running
            status.pump = nextPump(after: nil)
            pumpStartedAt = Date()
            let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
        publish()
    }

    private func nextPump(after pump: Pump?) -> Pump? {
        Pump.allCases.first { $0.rawValue > (pump?.rawValue ?? -1) && status.times[$0] > 0 }
    }

    private func measure() -> Bool {
        guard let pump = status.pump else { return false }
        let ms = Int(Date().timeIntervalSince(pumpStartedAt) * 1000)
        status.elapsed[pump] = min(ms, status.times[pump])
        return ms >= status.times[pump]
    }

    private func tick() {
        if measure() {
            if let next = nextPump(after: status.pump) {
                status.pump = next
                pumpStartedAt = Date()
            } else {
                timer?.invalidate()
                status.state = .completed
            }
        }
        publish()
    }

    private func end(_ result: PumpStatus.State) {
        guard status.state == .running else { return }
        timer?.invalidate()
        status.state = measure() && nextPump(after: status.pump) == nil ? .completed : result
        publish()
    }

    private func publish() { onStatus?(status.data) }
}
