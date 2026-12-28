import Foundation
import Observation

enum LinkState: Equatable {
    case bluetoothOff, notAllowed, searching, connected
}

/// The connection to the controller. All calls and callbacks happen on the main queue.
protocol PumpLink: AnyObject {
    var onState: ((LinkState) -> Void)? { get set }
    var onStatus: ((Data) -> Void)? { get set }
    /// The run times stored on the controller for its buttons.
    var onButtons: ((Data) -> Void)? { get set }
    func start()
    func send(_ message: Data)
    /// Asks for the status and the button times.
    func read()
}

/// What the app knows about the drinks and the pumps. Used on the main queue only.
@Observable
final class Dispenser {
    enum Outcome: Equatable {
        case completed, stopped, linkLost, noPower
        /// A run of a split dose ended while the app was away, so the next one was not started.
        case paused
        /// The controller refused the run or was busy, so nothing was added.
        case notStarted
        /// The controller never confirmed the run, or restarted during it.
        case unknown
    }

    enum Activity: Equatable {
        case idle
        case running(PumpRun, elapsed: PumpTimes, confirmed: Bool)
        case finished(PumpRun, elapsed: PumpTimes, Outcome)
    }

    private(set) var linkState = LinkState.searching
    private(set) var activity = Activity.idle
    /// False while the stop button has cut the power to the pumps.
    private(set) var pumpsHavePower = true
    private(set) var calibrations: [Pump: Calibration] = [:]
    /// Every bottle the user has made, whether it is in a pump or not.
    private(set) var bottles: [Bottle]
    private var loaded: [Pump: Bottle.ID]
    private(set) var drinks: [Drink]
    private(set) var selectedID: UUID
    /// What the controller's buttons give now. Nil until it has been read.
    private(set) var storedButtons: PumpTimes?
    /// True from changing a bottle until the controller has the matching button times. Until then
    /// a button could give the new bottle the old one's dose.
    private(set) var buttonsMayBeWrong: Bool {
        didSet { store.set(buttonsMayBeWrong, forKey: Self.staleButtonsKey) }
    }

    @ObservationIgnored private let link: PumpLink
    @ObservationIgnored private let store: UserDefaults
    @ObservationIgnored private let confirmTimeout: TimeInterval
    @ObservationIgnored private let buttonDelay: TimeInterval
    @ObservationIgnored private var nextID = UInt16.random(in: 1...UInt16.max)
    /// True from losing the connection until the controller's status has been read again.
    @ObservationIgnored private var relinking = false
    @ObservationIgnored private var buttonChange = 0
    @ObservationIgnored private var stopRequested = false
    /// When the current run should have ended, with some slack.
    @ObservationIgnored private var runDeadline = Date.distantPast

    init(link: PumpLink, store: UserDefaults = .standard, confirmTimeout: TimeInterval = 2, buttonDelay: TimeInterval = 0.5) {
        self.link = link
        self.store = store
        self.confirmTimeout = confirmTimeout
        self.buttonDelay = buttonDelay
        let shelf = store.data(forKey: Self.shelfKey).flatMap { try? JSONDecoder().decode(Shelf.self, from: $0) } ?? Shelf()
        bottles = shelf.bottles
        loaded = shelf.loaded
        buttonsMayBeWrong = store.bool(forKey: Self.staleButtonsKey)
        let saved = store.data(forKey: Self.drinksKey).flatMap { try? JSONDecoder().decode([Drink].self, from: $0) }
        let drinks = saved.flatMap { $0.isEmpty ? nil : $0 } ?? Drink.examples
        self.drinks = drinks
        let selected = store.string(forKey: Self.selectedKey).flatMap(UUID.init(uuidString:))
        selectedID = drinks.first { $0.id == selected }?.id ?? drinks[0].id
        for pump in Pump.allCases {
            let rate = store.double(forKey: Self.rateKey(pump))
            if rate > 0 { calibrations[pump] = Calibration(mlPerSecond: rate) }
        }
        link.onState = { [weak self] in self?.linkChanged($0) }
        link.onStatus = { [weak self] in self?.received($0) }
        link.onButtons = { [weak self] in self?.receivedButtons($0) }
        link.start()
    }

    // MARK: Bottles

    private struct Shelf: Codable {
        var bottles = Bottle.originals
        var loaded = Dictionary(uniqueKeysWithValues: zip(Pump.allCases, Bottle.originals.map(\.id)))
    }

    func bottle(_ id: Bottle.ID) -> Bottle? { bottles.first { $0.id == id } }
    func bottle(in pump: Pump) -> Bottle? { loaded[pump].flatMap(bottle) }
    func pump(holding id: Bottle.ID) -> Pump? { Pump.allCases.first { loaded[$0] == id } }

    /// What to call a pump: the bottle in it, or its number when it is empty.
    func name(of pump: Pump) -> String { bottle(in: pump)?.name ?? pump.name }

    /// Adds the bottle, or changes the one with the same ID.
    func save(_ bottle: Bottle) {
        if let index = bottles.firstIndex(where: { $0.id == bottle.id }) {
            bottles[index] = bottle
        } else {
            bottles.append(bottle)
        }
        shelfChanged()
    }

    /// Call once the bottle is really in place. Nil empties the pump. The calibration stays,
    /// because it belongs to the pump and its tube.
    func load(_ id: Bottle.ID?, into pump: Pump) {
        guard !isRunning, loaded[pump] != id else { return }
        if let id { guard bottle(id) != nil, self.pump(holding: id) == nil else { return } }
        loaded[pump] = id
        // They can already match, for example when the drink used neither bottle.
        buttonsMayBeWrong = !buttonsAreUpToDate
        shelfChanged()
        sendButtons()
    }

    /// A bottle in a pump or in a drink is kept, so no drink loses a mineral unnoticed.
    func canDelete(_ id: Bottle.ID) -> Bool {
        pump(holding: id) == nil && !drinks.contains { $0.uses(id) }
    }

    func deleteBottle(_ id: Bottle.ID) {
        guard canDelete(id) else { return }
        bottles.removeAll { $0.id == id }
        shelfChanged()
    }

    private func shelfChanged() {
        store.set(try? JSONEncoder().encode(Shelf(bottles: bottles, loaded: loaded)), forKey: Self.shelfKey)
    }

    // MARK: Drinks

    /// Bottles the drink needs that are not in any pump.
    var missingBottles: [Bottle] {
        drink.bottles.filter { pump(holding: $0) == nil }.compactMap(bottle)
    }

    var drink: Drink {
        get { drinks.first { $0.id == selectedID } ?? drinks[0] }
        set {
            guard let index = drinks.firstIndex(where: { $0.id == newValue.id }) else { return }
            drinks[index] = newValue
            drinksChanged()
        }
    }

    func select(_ id: UUID) {
        guard drinks.contains(where: { $0.id == id }) else { return }
        selectedID = id
        drinksChanged()
    }

    /// Starts from the doses of the drink on screen.
    func addDrink(named name: String) {
        var new = drink
        new.id = UUID()
        new.name = name
        drinks.append(new)
        select(new.id)
    }

    func deleteDrink() {
        guard drinks.count > 1 else { return }
        drinks.removeAll { $0.id == selectedID }
        select(drinks[0].id)
    }

    func setCalibration(_ calibration: Calibration, for pump: Pump) {
        calibrations[pump] = calibration
        store.set(calibration.mlPerSecond, forKey: Self.rateKey(pump))
        buttonsChanged()
    }

    private func drinksChanged() {
        store.set(try? JSONEncoder().encode(drinks), forKey: Self.drinksKey)
        store.set(selectedID.uuidString, forKey: Self.selectedKey)
        buttonsChanged()
    }

    // MARK: Buttons on the board

    /// What the buttons should give: the selected drink's doses for the water last entered.
    /// A dose that can't be given in one run is left out, so its button does nothing.
    var wantedButtons: PumpTimes {
        PumpTimes(Dictionary(uniqueKeysWithValues: Pump.allCases.compactMap { pump in
            guard let bottle = loaded[pump], drink.uses(bottle), doseProblem(for: bottle) == nil, runs(for: bottle) == 1 else { return nil }
            return milliseconds(drink.scaledMl(of: bottle), for: pump).map { (pump, $0) }
        }))
    }

    var buttonsAreUpToDate: Bool { storedButtons == wantedButtons }

    /// Waits for a pause, so stepping a dose up sends one message rather than one per tap.
    private func buttonsChanged() {
        buttonChange += 1
        let change = buttonChange
        DispatchQueue.main.asyncAfter(deadline: .now() + buttonDelay) { [weak self] in
            guard let self, change == self.buttonChange else { return }
            self.sendButtons()
        }
    }

    /// Before the first calibration there is nothing useful to send, and after reinstalling the
    /// app it would wipe the doses already on the controller. After changing a bottle, those are wrong.
    private func sendButtons() {
        guard linkState == .connected, storedButtons != nil, !calibrations.isEmpty || buttonsMayBeWrong, !buttonsAreUpToDate else { return }
        link.send(PumpProtocol.setButtons(wantedButtons))
    }

    private func receivedButtons(_ data: Data) {
        guard let times = PumpTimes(data) else { return }
        let isFirst = storedButtons == nil
        storedButtons = times
        if buttonsAreUpToDate { buttonsMayBeWrong = false }
        if isFirst { sendButtons() }
    }

    // MARK: Running the pumps

    var isRunning: Bool {
        if case .running = activity { return true }
        return false
    }

    var canStart: Bool { linkState == .connected && pumpsHavePower && !isRunning }

    /// Nil when the pump is not calibrated or the dose would take too long.
    func milliseconds(_ ml: Double, for pump: Pump) -> Int? {
        calibrations[pump]?.milliseconds(forMl: ml)
    }

    enum DoseProblem: Equatable {
        /// The bottle is not in any pump.
        case notLoaded
        case notCalibrated
        /// The dose is less than one run can give, or more than `Dose.mostRuns` runs can. Holds the water amount that would just work.
        case tooSmall(leastWaterMl: Double), tooLarge(mostWaterMl: Double)
    }

    /// Why a bottle's dose of the drink can't be given. The dose is never quietly changed to fit,
    /// because the water would then come out at the wrong strength.
    func doseProblem(for bottle: Bottle.ID) -> DoseProblem? {
        guard let pump = pump(holding: bottle) else { return .notLoaded }
        guard let range = calibrations[pump]?.doseRange else { return .notCalibrated }
        let ml = drink.scaledMl(of: bottle)
        let waterPerMl = drink.recipeWaterMl / drink.ml(of: bottle)
        // The margin keeps a dose that is exactly at a limit from failing on rounding.
        if ml < range.lowerBound - 1e-6 {
            return .tooSmall(leastWaterMl: (range.lowerBound * waterPerMl / 10 - 1e-6).rounded(.up) * 10)
        }
        let most = range.upperBound * Double(Dose.mostRuns)
        if ml > most + 1e-6 {
            return .tooLarge(mostWaterMl: (most * waterPerMl / 10 + 1e-6).rounded(.down) * 10)
        }
        return nil
    }

    /// How many runs a bottle's dose of the drink takes.
    func runs(for bottle: Bottle.ID) -> Int {
        pump(holding: bottle).flatMap { calibrations[$0] }?.runs(forMl: drink.scaledMl(of: bottle)) ?? 1
    }

    /// True when every bottle of the drink can give its dose.
    var drinkIsReady: Bool {
        !drink.bottles.isEmpty && drink.bottles.allSatisfy { doseProblem(for: $0) == nil }
    }

    func dispenseDrink() {
        if drinkIsReady { dispense(bottles: drink.bottles) }
    }

    func dispenseOnly(_ bottle: Bottle.ID) {
        if doseProblem(for: bottle) == nil { dispense(bottles: [bottle]) }
    }

    private func dispense(bottles: [Bottle.ID]) {
        dispense(Dictionary(uniqueKeysWithValues: bottles.compactMap { bottle in
            pump(holding: bottle).map { ($0, drink.scaledMl(of: bottle)) }
        }))
    }

    /// Runs the pumps one after another, in pump order. Does nothing unless all of them can run.
    /// A dose too big for one run is split into equal parts, and the next part follows by itself.
    func dispense(_ doses: [Pump: Double], given: [Pump: Double] = [:]) {
        var now: [Pump: Double] = [:], later: [Pump: Double] = [:]
        for (pump, ml) in doses {
            let runs = calibrations[pump]?.runs(forMl: ml) ?? 1
            now[pump] = ml / Double(runs)
            if runs > 1 { later[pump] = ml - ml / Double(runs) }
        }
        let times = now.compactMap { pump, ml in milliseconds(ml, for: pump).map { (pump, $0) } }
        guard !times.isEmpty, times.count == doses.count else { return }
        start(PumpTimes(Dictionary(uniqueKeysWithValues: times)), .dose(ml: now, given: given, later: later))
    }

    func fillTube(_ pump: Pump) {
        start(PumpTimes([pump: 30_000]), .fillTube)
    }

    func calibrationRun(_ pump: Pump) {
        start(PumpTimes([pump: Int(Calibration.runSeconds * 1000)]), .calibration)
    }

    func stop() {
        stopRequested = true
        link.send(PumpProtocol.stop)
    }

    /// Clears a finished run, or gives up on one whose controller has not come back.
    func dismiss() {
        if isRunning && linkState == .connected { return }
        activity = .idle
    }

    /// Call when the app returns to the front, because it misses updates while suspended.
    func refresh() {
        if linkState == .connected { link.read() }
    }

    private func start(_ times: PumpTimes, _ purpose: PumpRun.Purpose) {
        guard canStart else { return }
        let run = PumpRun(id: nextID, times: times, purpose: purpose)
        nextID = nextID == .max ? 1 : nextID + 1
        relinking = false
        stopRequested = false
        runDeadline = Date().addingTimeInterval(Double(times.total) / 1000 + 5)
        activity = .running(run, elapsed: PumpTimes(), confirmed: false)
        link.send(PumpProtocol.run(id: run.id, times))
        DispatchQueue.main.asyncAfter(deadline: .now() + confirmTimeout) { [weak self] in
            self?.giveUpIfUnconfirmed(run)
        }
    }

    private func giveUpIfUnconfirmed(_ run: PumpRun) {
        guard linkState == .connected,
              case .running(run, _, confirmed: false) = activity else { return }
        link.send(PumpProtocol.stop)
        activity = .finished(run, elapsed: PumpTimes(), .unknown)
    }

    private func linkChanged(_ state: LinkState) {
        if linkState == .connected && state != .connected {
            relinking = true
            storedButtons = nil
            pumpsHavePower = true
        }
        linkState = state
        if state == .connected { link.read() }
    }

    private func received(_ data: Data) {
        guard let status = PumpStatus(data) else { return }
        pumpsHavePower = status.powered

        switch activity {
        case .running(let run, _, _) where run.id == status.runID && status.state != .idle,
             .finished(let run, _, _) where run.id == status.runID && status.state == .running:
            follow(run, status)
        case .running(let run, let elapsed, let confirmed):
            // An older run's status can still arrive just after starting. Once this run was
            // confirmed, or after reconnecting, it means the controller has forgotten it.
            if !confirmed && !relinking && status.state == .running {
                activity = .finished(run, elapsed: elapsed, .notStarted)
            } else if run.purpose == .button {
                activity = .idle
            } else if confirmed || relinking {
                activity = .finished(run, elapsed: elapsed, .unknown)
            }
        case .finished:
            break
        case .idle:
            if status.state == .running && status.runID == PumpProtocol.buttonRunID {
                follow(PumpRun(id: status.runID, times: status.times, purpose: .button), status)
            }
        }
        relinking = false
    }

    private func follow(_ run: PumpRun, _ status: PumpStatus) {
        let outcome: Outcome
        switch status.state {
        case .idle, .running:
            activity = .running(run, elapsed: status.elapsed, confirmed: true)
            return
        case .completed: outcome = .completed
        case .stopped: outcome = .stopped
        case .linkLost: outcome = .linkLost
        case .noPower: outcome = .noPower
        case .rejected: outcome = .notStarted
        }
        // Whoever pressed the button is standing at the board, so there is nothing to confirm here.
        activity = run.purpose == .button ? .idle : .finished(run, elapsed: status.elapsed, outcome)
        if outcome == .completed, case .dose(let ml, let given, let later) = run.purpose, !later.isEmpty {
            startNextPart(later, given: given.merging(ml, uniquingKeysWith: +), after: run, status.elapsed)
        }
    }

    /// Carries on with a split dose, unless Stop was pressed just as the last part ended, or the app
    /// was away since then and nobody may be watching the pumps.
    private func startNextPart(_ later: [Pump: Double], given: [Pump: Double], after run: PumpRun, _ elapsed: PumpTimes) {
        if stopRequested {
            activity = .finished(run, elapsed: elapsed, .stopped)
        } else if !pumpsHavePower {
            activity = .finished(run, elapsed: elapsed, .noPower)
        } else if Date() > runDeadline {
            activity = .finished(run, elapsed: elapsed, .paused)
        } else {
            dispense(later, given: given)
        }
    }

    private static let shelfKey = "bottles"
    private static let staleButtonsKey = "buttonsMayBeWrong"
    private static let drinksKey = "drinks"
    private static let selectedKey = "selectedDrink"
    private static func rateKey(_ pump: Pump) -> String { "mlPerSecond.\(pump.rawValue)" }
}
