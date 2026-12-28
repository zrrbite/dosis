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
        dispenser.drink.setWaterMl(2000)
        XCTAssertTrue(dispenser.drinkIsReady)
        dispenser.drink.setWaterMl(2100)
        XCTAssertEqual(dispenser.doseProblem(for: .bicarbonate), .tooLarge(mostWaterMl: 2000))
        XCTAssertNil(dispenser.doseProblem(for: .magnesium))
        dispenser.dispenseDrink()
        dispenser.dispenseOnly(.bicarbonate)
        XCTAssertEqual(dispenser.activity, .idle)
        XCTAssertEqual(dispenser.wantedButtons, PumpTimes([.magnesium: 10_500]))

        dispenser.drink.setMl(1, of: .bicarbonate)
        dispenser.drink.setWaterMl(400)
        XCTAssertEqual(dispenser.doseProblem(for: .bicarbonate), .tooSmall(leastWaterMl: 500))
        dispenser.drink.setWaterMl(500)
        XCTAssertNil(dispenser.doseProblem(for: .bicarbonate))
    }

    func testSlowPumpLimitsTheWaterByRunTime() {
        calibrateAll(0.2)
        dispenser.drink.setWaterMl(3000)
        XCTAssertEqual(dispenser.doseProblem(for: .magnesium), .tooLarge(mostWaterMl: 2400))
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
}
