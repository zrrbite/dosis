import XCTest
@testable import DosisCore

final class DosisCoreTests: XCTestCase {
    private var link: SimulatedLink!
    private var store: UserDefaults!
    private var dispenser: Dispenser!
    private let suite = "dosis-tests"
    private let mg = Bottle.magnesium.id
    private let ca = Bottle.calcium.id
    private let hco3 = Bottle.bicarbonate.id

    override func setUp() {
        store = UserDefaults(suiteName: suite)
        store.removePersistentDomain(forName: suite)
        open()
    }

    private func open(confirmTimeout: TimeInterval = 10) {
        link = SimulatedLink()
        dispenser = Dispenser(link: link, store: store, confirmTimeout: confirmTimeout, buttonDelay: 0.05)
    }

    /// Waits for a result rather than a fixed time, because build servers can be slow.
    private func wait(line: UInt = #line, until condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(20)
        while !condition() {
            guard Date() < deadline else { return XCTFail("Timed out", line: line) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }

    /// Only for checking that nothing happens.
    private func pause() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    }

    private func waitForButtons() {
        wait { dispenser.buttonsAreUpToDate }
    }

    private func waitForRun(_ pump: Pump = .one) {
        wait { (elapsed?[pump] ?? 0) > 0 }
    }

    private func calibrateAll(_ mlPerSecond: Double = 20) {
        for pump in Pump.allCases { dispenser.setCalibration(Calibration(mlPerSecond: mlPerSecond), for: pump) }
    }

    /// Runs the closure with the phone deaf to the controller, as when the link is down.
    private func offline(_ change: () -> Void) {
        let deliver = link.onStatus
        link.onStatus = nil
        link.disconnect()
        change()
        link.onStatus = deliver
        link.connect()
    }

    private var outcome: Dispenser.Outcome? {
        if case .finished(_, _, let outcome) = dispenser.activity { return outcome }
        return nil
    }

    private var elapsed: PumpTimes? {
        switch dispenser.activity {
        case .running(_, let elapsed, _), .finished(_, let elapsed, _): return elapsed
        case .idle: return nil
        }
    }

    // MARK: Messages

    func testMessagesMatchFirmwareLayout() {
        let times = PumpTimes([.one: 1000, .three: 60_000])
        XCTAssertEqual([UInt8](PumpProtocol.run(id: 0x1234, times)), [1, 0x34, 0x12, 0xE8, 3, 0, 0, 0x60, 0xEA])
        XCTAssertEqual([UInt8](PumpProtocol.setButtons(times)), [2, 0xE8, 3, 0, 0, 0x60, 0xEA])
    }

    func testReadsFirmwareStatus() {
        // The same bytes as in firmware/test/pump_controller_test.cpp.
        let data = Data([1, 2, 0x34, 0x12, 1, 0xE8, 3, 0, 0, 2, 1, 0xE8, 3, 0, 0, 0x88, 0x13])
        let status = PumpStatus(state: .running, pump: .three, runID: 0x1234, powered: true,
                                elapsed: PumpTimes([.one: 1000, .three: 0x0102]),
                                times: PumpTimes([.one: 1000, .three: 5000]))
        XCTAssertEqual(PumpStatus(data), status)
        XCTAssertEqual(status.data, data)
        XCTAssertNil(PumpStatus(Data([1, 2, 3])))
        XCTAssertNil(PumpStatus(Data([9] + [UInt8](repeating: 0, count: 16))))
    }

    // MARK: Dose arithmetic

    func testCalibrationTurnsMlIntoTime() throws {
        // Five 5-second runs weighing 25.25 g are 25 ml in 25 s.
        let calibration = try XCTUnwrap(Calibration(totalGrams: 25.25, runs: 5))
        XCTAssertEqual(calibration.mlPerSecond, 1, accuracy: 1e-9)
        XCTAssertEqual(calibration.milliseconds(forMl: 5.2), 5200)
        XCTAssertNil(Calibration(totalGrams: 0, runs: 5))
        XCTAssertNil(Calibration(totalGrams: 5, runs: 0))
        XCTAssertNil(Calibration(mlPerSecond: 0.1).milliseconds(forMl: 20))
    }

    func testDoseIsRoundedAndKeptInRange() {
        XCTAssertEqual(Dose.clamped(5.04), 5.0)
        XCTAssertEqual(Dose.clamped(0), 0.5)
        XCTAssertEqual(Dose.clamped(500), 20)
        XCTAssertEqual(Dose.clamped(.nan), 0.5)
    }

    // MARK: Drinks

    func testStartsWithCoffeeAndBeer() {
        XCTAssertEqual(dispenser.drinks.map(\.name), ["Coffee", "Beer"])
        XCTAssertEqual(dispenser.drink.bottles, [mg, hco3])
        XCTAssertEqual(dispenser.drinks[1].bottles, [mg, ca, hco3])
    }

    func testDrinksAreRemembered() {
        dispenser.drink.setMl(7.3, of: mg)
        dispenser.addDrink(named: "Tea")
        dispenser.drink.setUses(mg, false)
        dispenser.setCalibration(Calibration(mlPerSecond: 0.8), for: .two)
        let before = dispenser.drinks
        open()
        XCTAssertEqual(dispenser.drinks, before)
        XCTAssertEqual(dispenser.drink.name, "Tea")
        XCTAssertEqual(dispenser.drink.bottles, [hco3])
        XCTAssertEqual(dispenser.drinks[0].ml(of: mg), 7.3)
        XCTAssertEqual(dispenser.calibrations, [.two: Calibration(mlPerSecond: 0.8)])
    }

    func testLastDrinkCannotBeDeleted() {
        dispenser.deleteDrink()
        XCTAssertEqual(dispenser.drink.name, "Beer")
        dispenser.deleteDrink()
        XCTAssertEqual(dispenser.drinks.count, 1)
    }

    // MARK: Bottles

    private func newBottle(_ name: String = "Salt", _ salt: Salt? = .sodiumChloride) -> Bottle.ID {
        let bottle = Bottle(name: name, salt: salt, gramsPerLitre: 100)
        dispenser.save(bottle)
        return bottle.id
    }

    func testPumpsStartWithTheOriginalBottles() {
        XCTAssertEqual(Pump.allCases.map { dispenser.bottle(in: $0)?.id }, [mg, ca, hco3])
        XCTAssertEqual(dispenser.name(of: .two), "Calcium")
    }

    func testChangingABottleNeverDosesTheNewOneInsteadOfTheOld() {
        calibrateAll(1)
        waitForButtons()
        let salt = newBottle()
        dispenser.load(salt, into: .three)
        XCTAssertEqual(dispenser.doseProblem(for: hco3), .notLoaded)
        XCTAssertEqual(dispenser.missingBottles.map(\.id), [hco3])
        XCTAssertFalse(dispenser.drink.uses(salt))
        XCTAssertFalse(dispenser.drinkIsReady)
        dispenser.dispenseDrink()
        dispenser.dispenseOnly(hco3)
        XCTAssertEqual(dispenser.activity, .idle)
        // The button is switched off at once, without the usual delay.
        XCTAssertEqual(link.buttons, PumpTimes([.one: 5000]))
        XCTAssertFalse(dispenser.buttonsMayBeWrong)

        dispenser.drink.setUses(hco3, false)
        dispenser.drink.setMl(3, of: salt)
        dispenser.drink.setUses(salt, true)
        XCTAssertTrue(dispenser.drinkIsReady)
        XCTAssertEqual(dispenser.wantedButtons, PumpTimes([.one: 5000, .three: 3000]))
    }

    func testDrinkFollowsItsBottleToAnotherPump() {
        for (pump, rate) in zip(Pump.allCases, [1.0, 2, 4]) {
            dispenser.setCalibration(Calibration(mlPerSecond: rate), for: pump)
        }
        dispenser.load(nil, into: .one)
        dispenser.load(nil, into: .two)
        dispenser.load(mg, into: .two)
        XCTAssertEqual(dispenser.pump(holding: mg), .two)
        // The calibration belongs to the pump, so the run time changes with it.
        dispenser.dispenseOnly(mg)
        guard case .running(let run, _, _) = dispenser.activity else { return XCTFail("\(dispenser.activity)") }
        XCTAssertEqual(run.times, PumpTimes([.two: 2500]))
        dispenser.load(ca, into: .one)
        XCTAssertNil(dispenser.bottle(in: .one), "Bottles can't be changed during a run")
    }

    func testBottleCanOnlyBeInOnePump() {
        dispenser.load(mg, into: .two)
        XCTAssertEqual(dispenser.pump(holding: mg), .one)
        XCTAssertEqual(dispenser.pump(holding: ca), .two)
    }

    func testButtonsAreCorrectedOnReconnectingAfterABottleChange() {
        calibrateAll(1)
        waitForButtons()
        let salt = newBottle()
        link.disconnect()
        dispenser.load(salt, into: .one)
        XCTAssertTrue(dispenser.buttonsMayBeWrong)
        link.connect()
        XCTAssertEqual(link.buttons, PumpTimes([.three: 5000]))
        XCTAssertFalse(dispenser.buttonsMayBeWrong)
    }

    func testNoButtonWarningWhenTheDrinkUsedNeitherBottle() {
        calibrateAll(1)
        waitForButtons()
        dispenser.load(newBottle(), into: .two)
        XCTAssertFalse(dispenser.buttonsMayBeWrong)
    }

    func testBottleChangeClearsOldButtonsEvenBeforeCalibrating() {
        link.send(PumpProtocol.setButtons(PumpTimes([.one: 4000])))
        dispenser.load(newBottle(), into: .one)
        XCTAssertEqual(link.buttons, PumpTimes())
    }

    func testBottlesAreRemembered() {
        let own = newBottle("My mix", nil)
        link.disconnect()
        dispenser.load(own, into: .two)
        dispenser.load(nil, into: .three)
        let bottles = dispenser.bottles
        open()
        XCTAssertEqual(dispenser.bottles, bottles)
        XCTAssertEqual(dispenser.bottle(in: .two), Bottle(id: own, name: "My mix", salt: nil, gramsPerLitre: 100))
        XCTAssertNil(dispenser.bottle(in: .three))
        XCTAssertEqual(dispenser.bottle(in: .one)?.id, mg)
    }

    func testBottleInUseCannotBeDeleted() {
        let salt = newBottle()
        dispenser.drink.setUses(salt, true)
        XCTAssertFalse(dispenser.canDelete(salt))
        dispenser.drink.setUses(salt, false)
        dispenser.load(nil, into: .one)
        dispenser.load(salt, into: .one)
        dispenser.deleteBottle(salt)
        XCTAssertNotNil(dispenser.bottle(salt))
        dispenser.load(nil, into: .one)
        dispenser.deleteBottle(salt)
        XCTAssertNil(dispenser.bottle(salt))
    }

    // MARK: Water amount

    func testDosesScaleWithTheWater() {
        calibrateAll(1)
        dispenser.drink.setWaterMl(500)
        XCTAssertEqual(dispenser.drink.ml(of: mg), 5)
        XCTAssertEqual(dispenser.drink.scaledMl(of: mg), 2.5)
        XCTAssertEqual(dispenser.drink.totalMl, 5)
        dispenser.dispenseDrink()
        guard case .running(let run, _, _) = dispenser.activity else { return XCTFail("\(dispenser.activity)") }
        XCTAssertEqual(run.times, PumpTimes([.one: 2500, .three: 2500]))
        XCTAssertEqual(run.purpose, .dose(ml: [.one: 2.5, .three: 2.5]))
    }

    func testRecipeCanBeForAnotherAmountOfWater() {
        dispenser.drink.setRecipeWaterMl(20_000)
        dispenser.drink.setWaterMl(10_000)
        XCTAssertEqual(dispenser.drink.scaledMl(of: mg), 2.5)
    }

    func testButtonsFollowTheWaterAndWorkWithoutThePhone() {
        calibrateAll(1)
        dispenser.drink.setWaterMl(500)
        waitForButtons()
        XCTAssertEqual(link.buttons, PumpTimes([.one: 2500, .three: 2500]))
        link.disconnect()
        XCTAssertEqual(link.buttons[.one], 2500)
    }

    func testDoseOutsideTheLimitsIsRefusedNotChanged() {
        calibrateAll(1)
        dispenser.drink.setMl(10, of: hco3)
        dispenser.drink.setMl(1, of: mg)
        dispenser.drink.setWaterMl(20_000)
        XCTAssertTrue(dispenser.drinkIsReady)
        dispenser.drink.setWaterMl(20_100)
        XCTAssertEqual(dispenser.doseProblem(for: hco3), .tooLarge(mostWaterMl: 20_000))
        XCTAssertNil(dispenser.doseProblem(for: mg))
        dispenser.dispenseDrink()
        dispenser.dispenseOnly(hco3)
        XCTAssertEqual(dispenser.activity, .idle)
        dispenser.drink.setWaterMl(10_500)
        XCTAssertEqual(dispenser.wantedButtons, PumpTimes([.one: 10_500]))

        dispenser.drink.setMl(1, of: hco3)
        dispenser.drink.setWaterMl(400)
        XCTAssertEqual(dispenser.doseProblem(for: hco3), .tooSmall(leastWaterMl: 500))
        dispenser.drink.setWaterMl(500)
        XCTAssertNil(dispenser.doseProblem(for: hco3))
    }

    func testSlowPumpLimitsTheWaterByRunTime() {
        calibrateAll(0.2)
        dispenser.drink.setWaterMl(30_000)
        XCTAssertEqual(dispenser.doseProblem(for: mg), .tooLarge(mostWaterMl: 24_000))
        dispenser.drink.setWaterMl(2400)
        XCTAssertTrue(dispenser.drinkIsReady)
        XCTAssertEqual(dispenser.wantedButtons[.one], 60_000)
    }

    func testWaterIsRoundedAndKeptInRange() {
        XCTAssertEqual(Water.clamped(0), 100)
        XCTAssertEqual(Water.clamped(330.4), 330)
        XCTAssertEqual(Water.clamped(1e9), 100_000)
        XCTAssertEqual(Water.clamped(.nan), 100)
    }

    func testDrinksSavedBeforeWaterAmountsKeepTheirDoses() throws {
        let id = UUID()
        let portions = Pump.allCases.map { #"{"pump":\#($0.rawValue),"ml":7.3,"isOn":true}"# }.joined(separator: ",")
        store.set(Data(#"[{"id":"\#(id.uuidString)","name":"Old","portions":[\#(portions)]}]"#.utf8), forKey: "drinks")
        open()
        XCTAssertEqual(dispenser.drinks.map(\.id), [id])
        XCTAssertEqual(dispenser.drink.bottles, [mg, ca, hco3])
        XCTAssertEqual(dispenser.drink.scaledMl(of: ca), 7.3)
        dispenser.drink.setWaterMl(500)
        open()
        XCTAssertEqual(dispenser.drink.waterMl, 500)
    }

    // MARK: Dispensing

    func testDrinkRunsItsPumpsOneAfterAnother() {
        calibrateAll()
        dispenser.dispenseDrink()
        waitForRun(.one)
        XCTAssertEqual(elapsed?[.three], 0)
        waitForRun(.three)
        XCTAssertEqual(elapsed?[.one], 250)
        wait { !dispenser.isRunning }
        XCTAssertEqual(outcome, .completed)
        XCTAssertEqual(elapsed, PumpTimes([.one: 250, .three: 250]))
    }

    func testDrinkNeedsEveryChosenPumpCalibrated() {
        dispenser.setCalibration(Calibration(mlPerSecond: 1), for: .one)
        XCTAssertFalse(dispenser.drinkIsReady)
        dispenser.dispenseDrink()
        XCTAssertEqual(dispenser.activity, .idle)
        dispenser.drink.setUses(hco3, false)
        XCTAssertTrue(dispenser.drinkIsReady)
        dispenser.drink.setUses(mg, false)
        XCTAssertFalse(dispenser.drinkIsReady)
    }

    func testOnlyOneRunAtATime() {
        dispenser.calibrationRun(.one)
        dispenser.calibrationRun(.two)
        XCTAssertEqual(link.sent.count, 1)
    }

    func testStopReportsTimeRun() {
        dispenser.calibrationRun(.one)
        waitForRun()
        dispenser.stop()
        XCTAssertEqual(outcome, .stopped)
        XCTAssertGreaterThan(elapsed?[.one] ?? 0, 0)
        XCTAssertLessThan(elapsed?[.one] ?? 0, 5000)
    }

    func testLostConnectionReportsWhatRanAfterReconnecting() {
        dispenser.calibrationRun(.one)
        waitForRun()
        offline {
            XCTAssertTrue(dispenser.isRunning)
            XCTAssertFalse(dispenser.canStart)
        }
        XCTAssertEqual(outcome, .linkLost)
    }

    func testControllerRestartIsReportedAsUnknown() {
        dispenser.calibrationRun(.one)
        waitForRun()
        offline { link.restart() }
        XCTAssertEqual(outcome, .unknown)
    }

    func testUnconfirmedRunIsStopped() {
        open(confirmTimeout: 0.1)
        link.onStatus = nil
        dispenser.calibrationRun(.one)
        wait { !dispenser.isRunning }
        XCTAssertEqual(outcome, .unknown)
        XCTAssertEqual(link.sent.last, PumpProtocol.stop)
    }

    func testCannotStartWhileDisconnected() {
        link.disconnect()
        dispenser.calibrationRun(.one)
        XCTAssertEqual(dispenser.activity, .idle)
        XCTAssertTrue(link.sent.isEmpty)
    }

    func testStopButtonEndsTheRunAndBlocksNewOnes() {
        dispenser.calibrationRun(.one)
        waitForRun()
        link.setPowered(false)
        XCTAssertEqual(outcome, .noPower)
        dispenser.dismiss()
        XCTAssertFalse(dispenser.canStart)
        link.setPowered(true)
        XCTAssertTrue(dispenser.canStart)
        XCTAssertEqual(dispenser.activity, .idle)
    }

    // MARK: Buttons on the board

    func testButtonsFollowTheSelectedDrink() {
        calibrateAll(1)
        waitForButtons()
        XCTAssertEqual(link.buttons, PumpTimes([.one: 5000, .three: 5000]))
        XCTAssertTrue(dispenser.buttonsAreUpToDate)
        dispenser.select(dispenser.drinks[1].id)
        XCTAssertFalse(dispenser.buttonsAreUpToDate)
        for ml in [5.1, 5.2, 5.3] { dispenser.drink.setMl(ml, of: ca) }
        waitForButtons()
        XCTAssertEqual(link.buttons, PumpTimes([.one: 5000, .two: 5300, .three: 5000]))
        XCTAssertEqual(link.sent.count, 2)
    }

    func testChangesMadeOfflineReachTheButtonsOnReconnecting() {
        calibrateAll(1)
        waitForButtons()
        link.disconnect()
        dispenser.drink.setMl(8, of: mg)
        pause()
        XCTAssertEqual(link.buttons[.one], 5000)
        XCTAssertFalse(dispenser.buttonsAreUpToDate)
        link.connect()
        XCTAssertEqual(link.buttons[.one], 8000)
        XCTAssertTrue(dispenser.buttonsAreUpToDate)
    }

    func testReinstalledAppDoesNotWipeTheButtons() {
        let stored = PumpTimes([.two: 4000])
        link.send(PumpProtocol.setButtons(stored))
        link.disconnect()
        link.connect()
        dispenser.drink.setMl(8, of: mg)
        pause()
        XCTAssertEqual(link.buttons, stored)
    }

    func testButtonRunShowsInTheAppAndClearsItself() {
        calibrateAll()
        waitForButtons()
        link.pressButton(.three)
        guard case .running(let run, _, _) = dispenser.activity else { return XCTFail("\(dispenser.activity)") }
        XCTAssertEqual(run.purpose, .button)
        XCTAssertFalse(dispenser.canStart)
        wait { !dispenser.isRunning }
        XCTAssertEqual(dispenser.activity, .idle)
        link.pressButton(.two)
        XCTAssertEqual(dispenser.activity, .idle)
    }

    func testButtonRunContinuesWithoutThePhone() {
        calibrateAll(1)
        waitForButtons()
        link.pressButton(.one)
        offline { pause() }
        XCTAssertTrue(dispenser.isRunning)
        dispenser.stop()
        XCTAssertEqual(dispenser.activity, .idle)
    }

    func testRunThatLosesToAButtonPressIsNotStarted() {
        calibrateAll(1)
        waitForButtons()
        let deliver = link.onStatus
        link.onStatus = nil
        link.pressButton(.one)
        link.onStatus = deliver
        dispenser.dispenseDrink()
        wait { !dispenser.isRunning }
        XCTAssertEqual(outcome, .notStarted)
        pause()
        XCTAssertNotEqual(link.sent.last, PumpProtocol.stop)
    }

    // MARK: Doses too big for one run

    func testBigDoseIsSplitIntoRuns() throws {
        calibrateAll(200)
        dispenser.dispense([.one: 45, .two: 10])
        guard case .running(let first, _, _) = dispenser.activity else { return XCTFail("Not running") }
        XCTAssertEqual(first.purpose, .dose(ml: [.one: 15, .two: 10], later: [.one: 30]))
        wait { outcome == .completed }
        guard case .finished(let last, _, _) = dispenser.activity,
              case .dose(let ml, let given, let later) = last.purpose else { return XCTFail("Not a dose") }
        XCTAssertEqual(try XCTUnwrap(ml[.one]), 15, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(given[.one]), 30, accuracy: 1e-9)
        XCTAssertEqual(given[.two], 10)
        XCTAssertTrue(later.isEmpty)
        XCTAssertEqual(link.sent.filter { $0.first == 1 }.count, 3)
    }

    func testStopEndsTheWholeSplitDose() {
        calibrateAll(20)
        dispenser.dispense([.one: 60])
        waitForRun()
        dispenser.stop()
        wait { outcome == .stopped }
        pause()
        XCTAssertEqual(link.sent.filter { $0.first == 1 }.count, 1)
    }

    func testSplitDoseWaitsWhenAppWasAway() {
        dispenser.setCalibration(Calibration(mlPerSecond: 200), for: .one)
        dispenser.dispense([.one: 40])
        // The app is suspended, so it only hears of the end of the run long after.
        let deliver = link.onStatus
        link.onStatus = nil
        RunLoop.main.run(until: Date().addingTimeInterval(5.5))
        link.onStatus = deliver
        dispenser.refresh()
        XCTAssertEqual(outcome, .paused)
        XCTAssertEqual(link.sent.filter { $0.first == 1 }.count, 1)
    }

    func testButtonOfSplitDoseDoesNothing() {
        calibrateAll(1)
        dispenser.drink.setWaterMl(5000)
        XCTAssertNil(dispenser.doseProblem(for: mg))
        XCTAssertEqual(dispenser.runs(for: mg), 2)
        XCTAssertEqual(dispenser.wantedButtons[.one], 0)
    }

    // MARK: Doses from ppm

    func testUsesPlanWithoutRounding() throws {
        for (id, strength) in zip([mg, ca, hco3], [250.0, 250, 80]) {
            var bottle = try XCTUnwrap(dispenser.bottle(id))
            bottle.gramsPerLitre = strength
            dispenser.save(bottle)
        }
        let stock = dispenser.bottles.map { WaterPlan.Stock(id: $0.id, salt: $0.salt!, gramsPerLiter: $0.gramsPerLitre!) }
        let plan = WaterPlan(target: [.magnesium: 10, .calcium: 75, .chloride: 200], usesGypsum: true, ownGypsumGrams: 2)
        let expected = plan.result(waterMl: 20_000, bottles: stock).ml
        dispenser.select(dispenser.drinks[1].id)
        XCTAssertTrue(dispenser.drink.use(plan, bottles: stock, waterMl: 20_000))
        XCTAssertEqual(Set(dispenser.drink.bottles), [mg, ca])
        for bottle in dispenser.drink.bottles {
            XCTAssertEqual(dispenser.drink.scaledMl(of: bottle), try XCTUnwrap(expected[bottle]), accuracy: 1e-9)
            XCTAssertLessThanOrEqual(dispenser.drink.ml(of: bottle), 20)
        }
        XCTAssertEqual(try XCTUnwrap(dispenser.drink.scaledGypsumGrams), 2, accuracy: 1e-9)
        let saved = dispenser.drink
        open()
        XCTAssertEqual(dispenser.drink, saved)
        XCTAssertEqual(dispenser.drink.waterPlan, plan)
        XCTAssertFalse(dispenser.drink.use(WaterPlan(), bottles: stock, waterMl: 1000))
    }
}
