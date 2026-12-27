import Foundation
import Observation

enum LinkState: Equatable {
    case bluetoothOff, notAllowed, searching, connected
}

/// The connection to the controller. All calls and callbacks happen on the main queue.
protocol PumpLink: AnyObject {
    var onState: ((LinkState) -> Void)? { get set }
    var onStatus: ((Data) -> Void)? { get set }
    func start()
    func send(_ message: Data)
    func readStatus()
}

/// What the app knows about the pumps. Used on the main queue only.
@Observable
final class Dispenser {
    enum Outcome: Equatable {
        case completed, stopped, linkLost, rejected
        /// The controller never confirmed the run, or restarted during it.
        case unknown
    }

    enum Activity: Equatable {
        case idle
        case running(PumpRun, elapsedMilliseconds: Int, confirmed: Bool)
        case finished(PumpRun, elapsedMilliseconds: Int, Outcome)
    }

    private(set) var linkState = LinkState.searching
    private(set) var activity = Activity.idle
    private(set) var calibrations: [Pump: Calibration] = [:]
    private(set) var doses: [Pump: Double] = [:]

    @ObservationIgnored private let link: PumpLink
    @ObservationIgnored private let store: UserDefaults
    @ObservationIgnored private let confirmTimeout: TimeInterval
    @ObservationIgnored private var nextID = UInt16.random(in: 1...UInt16.max)
    /// True from losing the connection until the controller's status has been read again.
    @ObservationIgnored private var relinking = false

    init(link: PumpLink, store: UserDefaults = .standard, confirmTimeout: TimeInterval = 2) {
        self.link = link
        self.store = store
        self.confirmTimeout = confirmTimeout
        for pump in Pump.allCases {
            let rate = store.double(forKey: Self.rateKey(pump))
            if rate > 0 { calibrations[pump] = Calibration(mlPerSecond: rate) }
            let dose = store.double(forKey: Self.doseKey(pump))
            doses[pump] = dose > 0 ? Dose.clamped(dose) : 5
        }
        link.onState = { [weak self] in self?.linkChanged($0) }
        link.onStatus = { [weak self] in self?.received($0) }
        link.start()
    }

    // MARK: Settings

    func dose(for pump: Pump) -> Double { doses[pump] ?? 5 }

    func setDose(_ ml: Double, for pump: Pump) {
        let ml = Dose.clamped(ml)
        doses[pump] = ml
        store.set(ml, forKey: Self.doseKey(pump))
    }

    func setCalibration(_ calibration: Calibration, for pump: Pump) {
        calibrations[pump] = calibration
        store.set(calibration.mlPerSecond, forKey: Self.rateKey(pump))
    }

    // MARK: Running a pump

    var isRunning: Bool {
        if case .running = activity { return true }
        return false
    }

    var canStart: Bool { linkState == .connected && !isRunning }

    /// Nil when the pump is not calibrated or the dose would take too long.
    func doseMilliseconds(_ ml: Double, for pump: Pump) -> Int? {
        calibrations[pump]?.milliseconds(forMl: ml)
    }

    func dispense(_ ml: Double, from pump: Pump) {
        guard let ms = doseMilliseconds(ml, for: pump) else { return }
        start(pump, milliseconds: ms, purpose: .dose(ml: ml))
    }

    func fillTube(_ pump: Pump) {
        start(pump, milliseconds: 30_000, purpose: .fillTube)
    }

    func calibrationRun(_ pump: Pump) {
        start(pump, milliseconds: Int(Calibration.runSeconds * 1000), purpose: .calibration)
    }

    func stop() {
        link.send(PumpProtocol.stop)
    }

    /// Clears a finished run, or gives up on one whose controller has not come back.
    func dismiss() {
        if case .running = activity, linkState == .connected { return }
        activity = .idle
    }

    /// Call when the app returns to the front, because it misses updates while suspended.
    func refresh() {
        if linkState == .connected { link.readStatus() }
    }

    private func start(_ pump: Pump, milliseconds: Int, purpose: PumpRun.Purpose) {
        guard canStart else { return }
        let run = PumpRun(id: nextID, pump: pump, milliseconds: milliseconds, purpose: purpose)
        nextID = nextID == .max ? 1 : nextID + 1
        relinking = false
        activity = .running(run, elapsedMilliseconds: 0, confirmed: false)
        link.send(PumpProtocol.run(run))
        DispatchQueue.main.asyncAfter(deadline: .now() + confirmTimeout) { [weak self] in
            self?.giveUpIfUnconfirmed(run)
        }
    }

    private func giveUpIfUnconfirmed(_ run: PumpRun) {
        guard linkState == .connected,
              case .running(run, _, confirmed: false) = activity else { return }
        link.send(PumpProtocol.stop)
        activity = .finished(run, elapsedMilliseconds: 0, .unknown)
    }

    private func linkChanged(_ state: LinkState) {
        if linkState == .connected && state != .connected { relinking = true }
        linkState = state
        if state == .connected { link.readStatus() }
    }

    private func received(_ data: Data) {
        guard let status = PumpStatus(data), case .running(let run, let elapsed, let confirmed) = activity else { return }
        guard status.runID == run.id, status.state != .idle else {
            // An older run's status can still arrive just after starting. Once this run was
            // confirmed, or after reconnecting, it means the controller has forgotten it.
            if confirmed || relinking {
                activity = .finished(run, elapsedMilliseconds: elapsed, .unknown)
            }
            return
        }
        relinking = false
        let ms = status.elapsedMilliseconds
        switch status.state {
        case .idle, .running: activity = .running(run, elapsedMilliseconds: ms, confirmed: true)
        case .completed: activity = .finished(run, elapsedMilliseconds: ms, .completed)
        case .stopped: activity = .finished(run, elapsedMilliseconds: ms, .stopped)
        case .linkLost: activity = .finished(run, elapsedMilliseconds: ms, .linkLost)
        case .rejected: activity = .finished(run, elapsedMilliseconds: 0, .rejected)
        }
    }

    private static func rateKey(_ pump: Pump) -> String { "mlPerSecond.\(pump.rawValue)" }
    private static func doseKey(_ pump: Pump) -> String { "doseMl.\(pump.rawValue)" }
}
