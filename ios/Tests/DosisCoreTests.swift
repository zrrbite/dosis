import XCTest
@testable import DosisCore

final class DosisCoreTests: XCTestCase {
    private var link: SimulatedLink!
    private var store: UserDefaults!
    private var dispenser: Dispenser!
    private let suite = "dosis-tests"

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

    private func waitForRun(_ pump: Pump = .magnesium) {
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
        let times = PumpTimes([.magnesium: 1000, .bicarbonate: 60_000])
        XCTAssertEqual([UInt8](PumpProtocol.run(id: 0x1234, times)), [1, 0x34, 0x12, 0xE8, 3, 0, 0, 0x60, 0xEA])
        XCTAssertEqual([UInt8](PumpProtocol.setButtons(times)), [2, 0xE8, 3, 0, 0, 0x60, 0xEA])
    }

    func testReadsFirmwareStatus() {
        // The same bytes as in firmware/test/pump_controller_test.cpp.
        let data = Data([1, 2, 0x34, 0x12, 1, 0xE8, 3, 0, 0, 2, 1, 0xE8, 3, 0, 0, 0x88, 0x13])
        let status = PumpStatus(state: .running, pump: .bicarbonate, runID: 0x1234, powered: true,
                                elapsed: PumpTimes([.magnesium: 1000, .bicarbonate: 0x0102]),
                                times: PumpTimes([.magnesium: 1000, .bicarbonate: 5000]))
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
        XCTAssertEqual(dispenser.drink.pumps, [.magnesium, .bicarbonate])
        XCTAssertEqual(dispenser.drinks[1].pumps, Pump.allCases)
    }

    func testDrinksAreRemembered() {
        dispenser.drink.setMl(7.3, of: .magnesium)
        dispenser.addDrink(named: "Tea")
        dispenser.drink.setUses(.magnesium, false)
        dispenser.setCalibration(Calibration(mlPerSecond: 0.8), for: .calcium)
        let before = dispenser.drinks
        open()
        XCTAssertEqual(dispenser.drinks, before)
        XCTAssertEqual(dispenser.drink.name, "Tea")
        XCTAssertEqual(dispenser.drink.pumps, [.bicarbonate])
        XCTAssertEqual(dispenser.drinks[0].ml(of: .magnesium), 7.3)
        XCTAssertEqual(dispenser.calibrations, [.calcium: Calibration(mlPerSecond: 0.8)])
    }

    func testLastDrinkCannotBeDeleted() {
        dispenser.deleteDrink()
        XCTAssertEqual(dispenser.drink.name, "Beer")
        dispenser.deleteDrink()
        XCTAssertEqual(dispenser.drinks.count, 1)
    }

    // MARK: Water amount

    func testDosesScaleWithTheWater() {
        calibrateAll(1)
        dispenser.drink.setWaterMl(500)
        XCTAssertEqual(dispenser.drink.ml(of: .magnesium), 5)
        XCTAssertEqual(dispenser.drink.scaledMl(of: .magnesium), 2.5)
        XCTAssertEqual(dispenser.drink.totalMl, 5)
        dispenser.dispenseDrink()
        guard case .running(let run, _, _) = dispenser.activity else { return XCTFail("\(dispenser.activity)") }
        XCTAssertEqual(run.times, PumpTimes([.magnesium: 2500, .bicarbonate: 2500]))
        XCTAssertEqual(run.purpose, .dose(ml: [.magnesium: 2.5, .bicarbonate: 2.5]))
    }

    func testRecipeCanBeForAnotherAmountOfWater() {
        dispenser.drink.setRecipeWaterMl(20_000)
        dispenser.drink.setWaterMl(10_000)
        XCTAssertEqual(dispenser.drink.scaledMl(of: .magnesium), 2.5)
    }

    func testButtonsFollowTheWaterAndWorkWithoutThePhone() {
        calibrateAll(1)
        dispenser.drink.setWaterMl(500)
        waitForButtons()
        XCTAssertEqual(link.buttons, PumpTimes([.magnesium: 2500, .bicarbonate: 2500]))
        link.disconnect()
        XCTAssertEqual(link.buttons[.magnesium], 2500)
    }

    func testDoseOutsideTheLimitsIsRefusedNotChanged() {
        calibrateAll(1)
        dispenser.drink.setMl(10, of: .bicarbonate)
        dispenser.drink.setMl(1, of: .magnesium)
        dispenser.drink.setWaterMl(20_000)
        XCTAssertTrue(dispenser.drinkIsReady)
        dispenser.drink.setWaterMl(20_100)
        XCTAssertEqual(dispenser.doseProblem(for: .bicarbonate), .tooLarge(mostWaterMl: 20_000))
        XCTAssertNil(dispenser.doseProblem(for: .magnesium))
        dispenser.dispenseDrink()
        dispenser.dispenseOnly(.bicarbonate)
        XCTAssertEqual(dispenser.activity, .idle)
        dispenser.drink.setWaterMl(10_500)
        XCTAssertEqual(dispenser.wantedButtons, PumpTimes([.magnesium: 10_500]))

        dispenser.drink.setMl(1, of: .bicarbonate)
        dispenser.drink.setWaterMl(400)
        XCTAssertEqual(dispenser.doseProblem(for: .bicarbonate), .tooSmall(leastWaterMl: 500))
        dispenser.drink.setWaterMl(500)
        XCTAssertNil(dispenser.doseProblem(for: .bicarbonate))
    }

    func testSlowPumpLimitsTheWaterByRunTime() {
        calibrateAll(0.2)
        dispenser.drink.setWaterMl(30_000)
        XCTAssertEqual(dispenser.doseProblem(for: .magnesium), .tooLarge(mostWaterMl: 24_000))
        dispenser.drink.setWaterMl(2400)
        XCTAssertTrue(dispenser.drinkIsReady)
        XCTAssertEqual(dispenser.wantedButtons[.magnesium], 60_000)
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
        XCTAssertEqual(dispenser.drink.scaledMl(of: .calcium), 7.3)
        dispenser.drink.setWaterMl(500)
        open()
        XCTAssertEqual(dispenser.drink.waterMl, 500)
    }

    // MARK: Dispensing

    func testDrinkRunsItsPumpsOneAfterAnother() {
        calibrateAll()
        dispenser.dispenseDrink()
        waitForRun(.magnesium)
        XCTAssertEqual(elapsed?[.bicarbonate], 0)
        waitForRun(.bicarbonate)
        XCTAssertEqual(elapsed?[.magnesium], 250)
        wait { !dispenser.isRunning }
        XCTAssertEqual(outcome, .completed)
        XCTAssertEqual(elapsed, PumpTimes([.magnesium: 250, .bicarbonate: 250]))
    }

    func testDrinkNeedsEveryChosenPumpCalibrated() {
        dispenser.setCalibration(Calibration(mlPerSecond: 1), for: .magnesium)
        XCTAssertFalse(dispenser.drinkIsReady)
        dispenser.dispenseDrink()
        XCTAssertEqual(dispenser.activity, .idle)
        dispenser.drink.setUses(.bicarbonate, false)
        XCTAssertTrue(dispenser.drinkIsReady)
        dispenser.drink.setUses(.magnesium, false)
        XCTAssertFalse(dispenser.drinkIsReady)
    }

    func testOnlyOneRunAtATime() {
        dispenser.calibrationRun(.magnesium)
        dispenser.calibrationRun(.calcium)
        XCTAssertEqual(link.sent.count, 1)
    }

    func testStopReportsTimeRun() {
        dispenser.calibrationRun(.magnesium)
        waitForRun()
        dispenser.stop()
        XCTAssertEqual(outcome, .stopped)
        XCTAssertGreaterThan(elapsed?[.magnesium] ?? 0, 0)
        XCTAssertLessThan(elapsed?[.magnesium] ?? 0, 5000)
    }

    func testLostConnectionReportsWhatRanAfterReconnecting() {
        dispenser.calibrationRun(.magnesium)
        waitForRun()
        offline {
            XCTAssertTrue(dispenser.isRunning)
            XCTAssertFalse(dispenser.canStart)
        }
        XCTAssertEqual(outcome, .linkLost)
    }

    func testControllerRestartIsReportedAsUnknown() {
        dispenser.calibrationRun(.magnesium)
        waitForRun()
        offline { link.restart() }
        XCTAssertEqual(outcome, .unknown)
    }

    func testUnconfirmedRunIsStopped() {
        open(confirmTimeout: 0.1)
        link.onStatus = nil
        dispenser.calibrationRun(.magnesium)
        wait { !dispenser.isRunning }
        XCTAssertEqual(outcome, .unknown)
        XCTAssertEqual(link.sent.last, PumpProtocol.stop)
    }

    func testCannotStartWhileDisconnected() {
        link.disconnect()
        dispenser.calibrationRun(.magnesium)
        XCTAssertEqual(dispenser.activity, .idle)
        XCTAssertTrue(link.sent.isEmpty)
    }

    func testStopButtonEndsTheRunAndBlocksNewOnes() {
        dispenser.calibrationRun(.magnesium)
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
        XCTAssertEqual(link.buttons, PumpTimes([.magnesium: 5000, .bicarbonate: 5000]))
        XCTAssertTrue(dispenser.buttonsAreUpToDate)
        dispenser.select(dispenser.drinks[1].id)
        XCTAssertFalse(dispenser.buttonsAreUpToDate)
        for ml in [5.1, 5.2, 5.3] { dispenser.drink.setMl(ml, of: .calcium) }
        waitForButtons()
        XCTAssertEqual(link.buttons, PumpTimes([.magnesium: 5000, .calcium: 5300, .bicarbonate: 5000]))
        XCTAssertEqual(link.sent.count, 2)
    }

    func testChangesMadeOfflineReachTheButtonsOnReconnecting() {
        calibrateAll(1)
        waitForButtons()
        link.disconnect()
        dispenser.drink.setMl(8, of: .magnesium)
        pause()
        XCTAssertEqual(link.buttons[.magnesium], 5000)
        XCTAssertFalse(dispenser.buttonsAreUpToDate)
        link.connect()
        XCTAssertEqual(link.buttons[.magnesium], 8000)
        XCTAssertTrue(dispenser.buttonsAreUpToDate)
    }

    func testReinstalledAppDoesNotWipeTheButtons() {
        let stored = PumpTimes([.calcium: 4000])
        link.send(PumpProtocol.setButtons(stored))
        link.disconnect()
        link.connect()
        dispenser.drink.setMl(8, of: .magnesium)
        pause()
        XCTAssertEqual(link.buttons, stored)
    }

    func testButtonRunShowsInTheAppAndClearsItself() {
        calibrateAll()
        waitForButtons()
        link.pressButton(.bicarbonate)
        guard case .running(let run, _, _) = dispenser.activity else { return XCTFail("\(dispenser.activity)") }
        XCTAssertEqual(run.purpose, .button)
        XCTAssertFalse(dispenser.canStart)
        wait { !dispenser.isRunning }
        XCTAssertEqual(dispenser.activity, .idle)
        link.pressButton(.calcium)
        XCTAssertEqual(dispenser.activity, .idle)
    }

    func testButtonRunContinuesWithoutThePhone() {
        calibrateAll(1)
        waitForButtons()
        link.pressButton(.magnesium)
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
        link.pressButton(.magnesium)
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
        dispenser.dispense([.magnesium: 45, .calcium: 10])
        guard case .running(let first, _, _) = dispenser.activity else { return XCTFail("Not running") }
        XCTAssertEqual(first.purpose, .dose(ml: [.magnesium: 15, .calcium: 10], later: [.magnesium: 30]))
        wait { outcome == .completed }
        guard case .finished(let last, _, _) = dispenser.activity,
              case .dose(let ml, let given, let later) = last.purpose else { return XCTFail("Not a dose") }
        XCTAssertEqual(try XCTUnwrap(ml[.magnesium]), 15, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(given[.magnesium]), 30, accuracy: 1e-9)
        XCTAssertEqual(given[.calcium], 10)
        XCTAssertTrue(later.isEmpty)
        XCTAssertEqual(link.sent.filter { $0.first == 1 }.count, 3)
    }

    func testStopEndsTheWholeSplitDose() {
        calibrateAll(20)
        dispenser.dispense([.magnesium: 60])
        waitForRun()
        dispenser.stop()
        wait { outcome == .stopped }
        pause()
        XCTAssertEqual(link.sent.filter { $0.first == 1 }.count, 1)
    }

    func testSplitDoseWaitsWhenAppWasAway() {
        dispenser.setCalibration(Calibration(mlPerSecond: 200), for: .magnesium)
        dispenser.dispense([.magnesium: 40])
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
        XCTAssertNil(dispenser.doseProblem(for: .magnesium))
        XCTAssertEqual(dispenser.runs(for: .magnesium), 2)
        XCTAssertEqual(dispenser.wantedButtons[.magnesium], 0)
    }

    // MARK: Doses from ppm

    /// 1 g of salt in each ml, so ml are grams and add almost no volume.
    private let grams = Bottles(gramsPerLiter: [.magnesium: 1000, .calcium: 1000, .bicarbonate: 1000])

    /// 20 L of tap water with 4 g MgSO4.7H2O, 5 g CaCl2.2H2O and 2 g NaHCO3, entered in
    /// https://www.brewersfriend.com/water-chemistry/ on 2026-12-28, gave these levels.
    func testAgreesWithBrewersFriend() throws {
        let source: [Ion: Double] = [.calcium: 40, .magnesium: 5, .sulfate: 20, .sodium: 15, .chloride: 25, .bicarbonate: 120]
        for (dilution, theirs) in [(0.0, [108.0, 25, 98, 43, 145, 192]), (50, [88, 23, 88, 36, 133, 132])] {
            var plan = WaterPlan(source: source, dilution: dilution)
            plan.target = [.sulfate: theirs[2], .calcium: theirs[0], .bicarbonate: theirs[5]]
            let result = plan.result(waterMl: 20_000, bottles: grams)
            XCTAssertEqual(try XCTUnwrap(result.ml[.magnesium]), 4, accuracy: 0.06)
            XCTAssertEqual(try XCTUnwrap(result.ml[.calcium]), 5, accuracy: 0.06)
            XCTAssertEqual(try XCTUnwrap(result.ml[.bicarbonate]), 2, accuracy: 0.03)
            for (ion, level) in zip(Ion.allCases, theirs) {
                XCTAssertEqual(try XCTUnwrap(result.levels[ion]), level, accuracy: 1.5, ion.name)
            }
        }
    }

    func testSaltsGiveTheirIons() {
        XCTAssertEqual(grams.milligramsPerGram(.magnesium, from: .magnesium), 98.6, accuracy: 0.1)
        XCTAssertEqual(grams.milligramsPerGram(.sulfate, from: .magnesium), 389.7, accuracy: 0.1)
        XCTAssertEqual(grams.milligramsPerGram(.calcium, from: .calcium), 272.6, accuracy: 0.1)
        XCTAssertEqual(grams.milligramsPerGram(.chloride, from: .calcium), 482.3, accuracy: 0.1)
        XCTAssertEqual(Bottles(calciumIsDihydrate: false).milligramsPerGram(.calcium, from: .calcium), 361.1, accuracy: 0.1)
        XCTAssertEqual(grams.milligramsPerGram(.sodium, from: .bicarbonate), 273.7, accuracy: 0.1)
        XCTAssertEqual(grams.milligramsPerGram(.bicarbonate, from: .bicarbonate), 726.3, accuracy: 0.1)
        XCTAssertEqual(grams.milligramsPerGram(.sodium, from: .calcium), 0)
    }

    /// Weak bottles add a lot of water, which must not weaken the result.
    func testCountsTheVolumeOfTheDoses() throws {
        let weak = Bottles(gramsPerLiter: [.magnesium: 25, .calcium: 15])
        let plan = WaterPlan(target: [.magnesium: 20, .calcium: 60])
        let result = plan.result(waterMl: 1000, bottles: weak)
        let mg = try XCTUnwrap(result.ml[.magnesium]), ca = try XCTUnwrap(result.ml[.calcium])
        XCTAssertEqual(mg * 25 * 0.09861 / (1000 + mg + ca) * 1000, 20, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(result.levels[.calcium]), 60, accuracy: 0.01)
    }

    func testChoosesBetweenTheTwoIonsOfASalt() throws {
        var plan = WaterPlan(target: [.magnesium: 5, .sulfate: 150])
        XCTAssertEqual(try XCTUnwrap(plan.result(waterMl: 1000, bottles: grams).levels[.magnesium]), 5, accuracy: 0.01)
        plan.meets[.magnesium] = .sulfate
        let levels = plan.result(waterMl: 1000, bottles: grams).levels
        XCTAssertEqual(try XCTUnwrap(levels[.sulfate]), 150, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(levels[.magnesium]), 38, accuracy: 0.1)
    }

    func testUnusablePlans() {
        let plan = WaterPlan(target: [.calcium: 75])
        XCTAssertEqual(plan.result(waterMl: 1000, bottles: Bottles()).missingStrength, [.calcium])
        XCTAssertFalse(plan.result(waterMl: 1000, bottles: Bottles()).isUsable)
        XCTAssertTrue(plan.result(waterMl: 1000, bottles: Bottles(gramsPerLiter: [.calcium: 1])).isTooWeak)
        // Water that already has enough needs nothing.
        let hard = WaterPlan(source: [.calcium: 110], target: [.calcium: 75])
        XCTAssertFalse(hard.result(waterMl: 1000, bottles: grams).isUsable)
        XCTAssertEqual(hard.result(waterMl: 1000, bottles: grams).levels[.calcium], 110)
    }

    func testUsesPlanWithoutRounding() throws {
        let bottles = Bottles(gramsPerLiter: [.magnesium: 250, .calcium: 250, .bicarbonate: 80])
        let plan = WaterPlan(target: [.magnesium: 10, .calcium: 75, .chloride: 200])
        let expected = plan.result(waterMl: 20_000, bottles: bottles).ml
        dispenser.select(dispenser.drinks[1].id)
        XCTAssertTrue(dispenser.drink.use(plan, bottles: bottles, waterMl: 20_000))
        dispenser.bottles = bottles
        XCTAssertEqual(dispenser.drink.pumps, [.magnesium, .calcium])
        for pump in dispenser.drink.pumps {
            XCTAssertEqual(dispenser.drink.scaledMl(of: pump), try XCTUnwrap(expected[pump]), accuracy: 1e-9)
            XCTAssertLessThanOrEqual(dispenser.drink.ml(of: pump), 20)
        }
        XCTAssertGreaterThan(dispenser.drink.scaledMl(of: .calcium), 20)
        let saved = dispenser.drink
        open()
        XCTAssertEqual(dispenser.drink, saved)
        XCTAssertEqual(dispenser.drink.waterPlan, plan)
        XCTAssertEqual(dispenser.bottles, bottles)
    }
}
