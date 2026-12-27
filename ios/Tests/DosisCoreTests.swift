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
        link = SimulatedLink()
        dispenser = Dispenser(link: link, store: store, confirmTimeout: 0.2)
    }

    private func spin(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private func outcome() -> Dispenser.Outcome? {
        if case .finished(_, _, let outcome) = dispenser.activity { return outcome }
        return nil
    }

    // MARK: Messages

    func testRunMessageMatchesFirmwareLayout() {
        let run = PumpRun(id: 0x1234, pump: .bicarbonate, milliseconds: 60_000, purpose: .calibration)
        XCTAssertEqual([UInt8](PumpProtocol.run(run)), [1, 2, 0x34, 0x12, 0x60, 0xEA, 0, 0])
    }

    func testReadsFirmwareStatus() {
        XCTAssertEqual(PumpStatus(Data([1, 2, 0x34, 0x12, 0x02, 0x01, 0, 0])),
                       PumpStatus(state: .running, runID: 0x1234, elapsedMilliseconds: 0x0102))
        XCTAssertNil(PumpStatus(Data([1, 2, 3])))
        XCTAssertNil(PumpStatus(Data([9, 0, 0, 0, 0, 0, 0, 0])))
    }

    // MARK: Dose arithmetic

    func testCalibrationTurnsMlIntoTime() throws {
        // Five 5-second runs weighing 25.25 g are 25 ml in 25 s.
        let calibration = try XCTUnwrap(Calibration(totalGrams: 25.25, runs: 5))
        XCTAssertEqual(calibration.mlPerSecond, 1, accuracy: 1e-9)
        XCTAssertEqual(calibration.milliseconds(forMl: 5.2), 5200)
        XCTAssertEqual(calibration.ml(afterMilliseconds: 1500), 1.5, accuracy: 1e-9)
        XCTAssertNil(Calibration(totalGrams: 0, runs: 5))
        XCTAssertNil(Calibration(totalGrams: 5, runs: 0))
    }

    func testDoseThatWouldTakeTooLongIsRefused() {
        let slow = Calibration(mlPerSecond: 0.1)
        XCTAssertNil(slow.milliseconds(forMl: 20))
        dispenser.setCalibration(slow, for: .calcium)
        dispenser.dispense(20, from: .calcium)
        XCTAssertEqual(dispenser.activity, .idle)
        XCTAssertTrue(link.sent.isEmpty)
    }

    func testDoseIsRoundedAndKeptInRange() {
        XCTAssertEqual(Dose.clamped(5.04), 5.0)
        XCTAssertEqual(Dose.clamped(0), 0.5)
        XCTAssertEqual(Dose.clamped(500), 20)
        XCTAssertEqual(Dose.clamped(.nan), 0.5)
    }

    func testSettingsAreRemembered() {
        dispenser.setDose(7.3, for: .calcium)
        dispenser.setCalibration(Calibration(mlPerSecond: 0.8), for: .calcium)
        let reopened = Dispenser(link: SimulatedLink(), store: store)
        XCTAssertEqual(reopened.dose(for: .calcium), 7.3)
        XCTAssertEqual(reopened.calibrations[.calcium], Calibration(mlPerSecond: 0.8))
        XCTAssertNil(reopened.calibrations[.magnesium])
    }

    // MARK: Runs

    func testUncalibratedPumpDoesNotRun() {
        dispenser.dispense(5, from: .magnesium)
        XCTAssertEqual(dispenser.activity, .idle)
        XCTAssertTrue(link.sent.isEmpty)
    }

    func testDoseRunsToTheEnd() {
        dispenser.setCalibration(Calibration(mlPerSecond: 10), for: .magnesium)
        dispenser.dispense(3, from: .magnesium)
        XCTAssertTrue(dispenser.isRunning)
        spin(0.6)
        XCTAssertEqual(outcome(), .completed)
    }

    func testOnlyOnePumpAtATime() {
        dispenser.calibrationRun(.magnesium)
        dispenser.calibrationRun(.calcium)
        XCTAssertEqual(link.sent.count, 1)
    }

    func testStopReportsTimeRun() {
        dispenser.calibrationRun(.magnesium)
        spin(0.3)
        dispenser.stop()
        guard case .finished(_, let ms, .stopped) = dispenser.activity else { return XCTFail("\(dispenser.activity)") }
        XCTAssertGreaterThan(ms, 200)
        XCTAssertLessThan(ms, 1500)
    }

    func testLostConnectionReportsWhatRanAfterReconnecting() {
        dispenser.calibrationRun(.magnesium)
        spin(0.1)
        // The phone does not hear the controller stop, because the link is down.
        let deliver = link.onStatus
        link.onStatus = nil
        link.disconnect()
        XCTAssertTrue(dispenser.isRunning)
        XCTAssertFalse(dispenser.canStart)
        link.onStatus = deliver
        link.connect()
        XCTAssertEqual(outcome(), .linkLost)
    }

    func testControllerRestartIsReportedAsUnknown() {
        dispenser.calibrationRun(.magnesium)
        spin(0.1)
        let deliver = link.onStatus
        link.onStatus = nil
        link.disconnect()
        link.restart()
        link.onStatus = deliver
        link.connect()
        XCTAssertEqual(outcome(), .unknown)
    }

    func testUnconfirmedRunIsStopped() {
        link.onStatus = nil
        dispenser.calibrationRun(.magnesium)
        spin(0.4)
        XCTAssertEqual(outcome(), .unknown)
        XCTAssertEqual(link.sent.last, PumpProtocol.stop)
    }

    func testCannotStartWhileDisconnected() {
        link.disconnect()
        dispenser.calibrationRun(.magnesium)
        XCTAssertEqual(dispenser.activity, .idle)
        XCTAssertTrue(link.sent.isEmpty)
    }
}
