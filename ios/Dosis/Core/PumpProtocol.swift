import Foundation

/// Messages exchanged with the controller. The layout is described in docs/pump-control.md.
enum PumpProtocol {
    static let serviceUUID = "7D9A0001-5C3B-4E0E-9A55-D05150000001"
    static let commandUUID = "7D9A0002-5C3B-4E0E-9A55-D05150000001"
    static let statusUUID = "7D9A0003-5C3B-4E0E-9A55-D05150000001"

    /// The controller refuses runs outside this range.
    static let runMilliseconds: ClosedRange<Int> = 50...60_000

    static let stop = Data([0])

    static func run(_ run: PumpRun) -> Data {
        let ms = UInt32(run.milliseconds)
        return Data([
            1, UInt8(run.pump.rawValue),
            UInt8(truncatingIfNeeded: run.id), UInt8(truncatingIfNeeded: run.id >> 8),
            UInt8(truncatingIfNeeded: ms), UInt8(truncatingIfNeeded: ms >> 8),
            UInt8(truncatingIfNeeded: ms >> 16), UInt8(truncatingIfNeeded: ms >> 24),
        ])
    }
}

struct PumpStatus: Equatable {
    enum State: UInt8 {
        case idle, running, completed, stopped, linkLost, rejected
    }

    var state: State
    var runID: UInt16
    var elapsedMilliseconds: Int

    init(state: State, runID: UInt16, elapsedMilliseconds: Int) {
        self.state = state
        self.runID = runID
        self.elapsedMilliseconds = elapsedMilliseconds
    }

    init?(_ data: Data) {
        let bytes = [UInt8](data)
        guard bytes.count == 8, let state = State(rawValue: bytes[0]) else { return nil }
        self.state = state
        runID = UInt16(bytes[2]) | UInt16(bytes[3]) << 8
        elapsedMilliseconds = Int(bytes[4]) | Int(bytes[5]) << 8 | Int(bytes[6]) << 16 | Int(bytes[7]) << 24
    }
}
