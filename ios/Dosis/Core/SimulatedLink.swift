import Foundation

/// Stands in for the controller in the iOS Simulator, which has no Bluetooth, and in tests.
/// It follows the same rules as firmware/dosis_controller/pump_controller.h.
final class SimulatedLink: PumpLink {
    var onState: ((LinkState) -> Void)?
    var onStatus: ((Data) -> Void)?

    private(set) var sent: [Data] = []
    private var state = PumpStatus.State.idle
    private var pump: UInt8 = 0xFF
    private var runID: UInt16 = 0
    private var duration = 0
    private var elapsed = 0
    private var startedAt = Date()
    private var timer: Timer?

    func start() { connect() }

    func connect() { onState?(.connected) }

    func disconnect() {
        end(.linkLost)
        onState?(.searching)
    }

    func restart() {
        timer?.invalidate()
        (state, pump, runID, elapsed) = (.idle, 0xFF, 0, 0)
    }

    func send(_ message: Data) {
        sent.append(message)
        let bytes = [UInt8](message)
        if bytes == [0] { end(.stopped); return }
        guard bytes.count == 8, bytes[0] == 1, state != .running else { return }
        let id = UInt16(bytes[2]) | UInt16(bytes[3]) << 8
        if state != .idle && id == runID { return }
        (pump, runID, elapsed) = (bytes[1], id, 0)
        duration = Int(bytes[4]) | Int(bytes[5]) << 8 | Int(bytes[6]) << 16 | Int(bytes[7]) << 24
        guard pump < 3, PumpProtocol.runMilliseconds.contains(duration) else {
            state = .rejected
            publish()
            return
        }
        state = .running
        startedAt = Date()
        publish()
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func readStatus() { publish() }

    private func tick() {
        elapsed = Int(Date().timeIntervalSince(startedAt) * 1000)
        if elapsed >= duration { end(.completed) } else { publish() }
    }

    private func end(_ result: PumpStatus.State) {
        guard state == .running else { return }
        timer?.invalidate()
        elapsed = min(Int(Date().timeIntervalSince(startedAt) * 1000), duration)
        state = result
        publish()
    }

    private func publish() {
        onStatus?(Data([
            state.rawValue, pump, UInt8(truncatingIfNeeded: runID), UInt8(truncatingIfNeeded: runID >> 8),
            UInt8(truncatingIfNeeded: elapsed), UInt8(truncatingIfNeeded: elapsed >> 8),
            UInt8(truncatingIfNeeded: elapsed >> 16), UInt8(truncatingIfNeeded: elapsed >> 24),
        ]))
    }
}
