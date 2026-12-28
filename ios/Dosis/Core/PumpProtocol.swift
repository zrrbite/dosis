import Foundation

/// Messages exchanged with the controller. The layout is described in docs/pump-control.md.
enum PumpProtocol {
    static let serviceUUID = "7D9A0001-5C3B-4E0E-9A55-D05150000001"
    static let commandUUID = "7D9A0002-5C3B-4E0E-9A55-D05150000001"
    static let statusUUID = "7D9A0003-5C3B-4E0E-9A55-D05150000001"
    static let buttonsUUID = "7D9A0004-5C3B-4E0E-9A55-D05150000001"

    /// The controller refuses times outside this range.
    static let runMilliseconds: ClosedRange<Int> = 50...60_000
    /// Run ID of a run started with a button on the board.
    static let buttonRunID: UInt16 = 0

    static let stop = Data([0])

    static func run(id: UInt16, _ times: PumpTimes) -> Data {
        Data([1, UInt8(truncatingIfNeeded: id), UInt8(truncatingIfNeeded: id >> 8)]) + times.data
    }

    static func setButtons(_ times: PumpTimes) -> Data {
        Data([2]) + times.data
    }
}

/// Milliseconds for each pump. 0 leaves the pump out.
struct PumpTimes: Equatable {
    private var values = [Int](repeating: 0, count: Pump.allCases.count)

    init(_ times: [Pump: Int] = [:]) {
        for (pump, ms) in times { self[pump] = ms }
    }

    init?(_ data: Data) {
        let bytes = [UInt8](data)
        guard bytes.count == 2 * Pump.allCases.count else { return nil }
        values = Pump.allCases.indices.map { Int(bytes[2 * $0]) | Int(bytes[2 * $0 + 1]) << 8 }
    }

    subscript(pump: Pump) -> Int {
        get { values[pump.rawValue] }
        set { values[pump.rawValue] = newValue }
    }

    var total: Int { values.reduce(0, +) }

    var data: Data {
        Data(values.flatMap { [UInt8(truncatingIfNeeded: $0), UInt8(truncatingIfNeeded: $0 >> 8)] })
    }
}

struct PumpStatus: Equatable {
    enum State: UInt8 {
        case idle, running, completed, stopped, linkLost, rejected, noPower
    }

    var state = State.idle
    /// The pump that is running, or ran last.
    var pump: Pump?
    var runID: UInt16 = 0
    /// False while the stop button has cut the power to the pumps.
    var powered = true
    var elapsed = PumpTimes()
    var times = PumpTimes()
}

extension PumpStatus {
    init?(_ data: Data) {
        let bytes = [UInt8](data)
        guard bytes.count == 17, let state = State(rawValue: bytes[0]),
              let elapsed = PumpTimes(Data(bytes[5..<11])), let times = PumpTimes(Data(bytes[11..<17])) else { return nil }
        self.init(state: state, pump: Pump(rawValue: Int(bytes[1])), runID: UInt16(bytes[2]) | UInt16(bytes[3]) << 8,
                  powered: bytes[4] != 0, elapsed: elapsed, times: times)
    }

    var data: Data {
        Data([state.rawValue, UInt8(pump?.rawValue ?? 0xFF), UInt8(truncatingIfNeeded: runID),
              UInt8(truncatingIfNeeded: runID >> 8), powered ? 1 : 0]) + elapsed.data + times.data
    }
}
