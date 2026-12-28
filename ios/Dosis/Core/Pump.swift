import Foundation

/// The raw value is the controller's pump number.
enum Pump: Int, CaseIterable, Identifiable, Codable {
    case magnesium, calcium, bicarbonate

    var id: Int { rawValue }

    var name: String {
        switch self {
        case .magnesium: "Magnesium"
        case .calcium: "Calcium"
        case .bicarbonate: "Bicarbonate"
        }
    }

    var salt: String {
        switch self {
        case .magnesium: "MgSO₄·7H₂O"
        case .calcium: "CaCl₂"
        case .bicarbonate: "NaHCO₃"
        }
    }
}

struct PumpRun: Equatable {
    enum Purpose: Equatable {
        /// `ml` holds what each pump gives in this run. A dose too big for one run is split:
        /// `given` went in before this run, and `later` is still to come.
        case dose(ml: [Pump: Double], given: [Pump: Double] = [:], later: [Pump: Double] = [:])
        /// Started with a button on the board.
        case button
        case fillTube
        case calibration
    }

    var id: UInt16
    var times: PumpTimes
    var purpose: Purpose
}

/// How fast one pump delivers, measured by weighing what came out.
struct Calibration: Codable, Equatable {
    /// Grams per ml of a ×100 concentrate. Plain water is 1.00.
    static let density = 1.01
    static let runSeconds = 5.0

    var mlPerSecond: Double

    init(mlPerSecond: Double) {
        self.mlPerSecond = mlPerSecond
    }

    /// Several short runs weighed together, so starting and stopping count the same as in a real dose.
    init?(totalGrams: Double, runs: Int) {
        guard totalGrams > 0, totalGrams.isFinite, runs > 0 else { return nil }
        mlPerSecond = totalGrams / Self.density / (Double(runs) * Self.runSeconds)
    }

    /// Nil when the controller would refuse the run.
    func milliseconds(forMl ml: Double) -> Int? {
        guard ml > 0, mlPerSecond > 0 else { return nil }
        let ms = (ml / mlPerSecond * 1000).rounded()
        guard ms >= Double(PumpProtocol.runMilliseconds.lowerBound),
              ms <= Double(PumpProtocol.runMilliseconds.upperBound) else { return nil }
        return Int(ms)
    }

    /// What one run can give, within both the dose limits and the controller's time limits.
    var doseRange: ClosedRange<Double> {
        let low = max(Dose.range.lowerBound, ml(afterMilliseconds: PumpProtocol.runMilliseconds.lowerBound))
        let high = min(Dose.range.upperBound, ml(afterMilliseconds: PumpProtocol.runMilliseconds.upperBound))
        return low...max(low, high)
    }

    /// How many runs a dose takes. The margin keeps a dose exactly at the limit in one run.
    func runs(forMl ml: Double) -> Int {
        max(1, Int((ml / doseRange.upperBound - 1e-6).rounded(.up)))
    }

    func ml(afterMilliseconds ms: Int) -> Double {
        mlPerSecond * Double(ms) / 1000
    }
}

enum Dose {
    static let range = 0.5...20.0
    static let step = 0.1
    /// A bigger dose is split into runs. The limit keeps a typing mistake from emptying a bottle.
    static let mostRuns = 10
    /// Smaller doses are more affected by the pump starting and stopping.
    static let lessAccurateBelow = 2.0

    /// Rounded to 0.1 ml and kept in range.
    static func clamped(_ ml: Double) -> Double {
        guard ml.isFinite else { return range.lowerBound }
        return min(max((ml * 10).rounded() / 10, range.lowerBound), range.upperBound)
    }
}
