import SwiftUI

/// Measures a pump: run it a few times into a cup on a scale, then enter the total weight.
struct CalibrationView: View {
    let pump: Pump
    @Environment(Dispenser.self) private var dispenser
    @Environment(\.dismiss) private var dismiss
    @FocusState private var weighing: Bool
    @State private var runs = 0
    @State private var grams: Double?
    @State private var problem: String?

    private let suggestedRuns = 5

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    step("1. Fill the tube", "Run the pump until liquid reaches the tip, then press Stop.") {
                        if runningPurpose == .fillTube {
                            stopButton
                        } else {
                            Button("Fill the tube") { begin { dispenser.fillTube(pump) } }
                                .buttonStyle(BigButtonStyle(kind: .soft))
                                .disabled(!dispenser.canStart)
                        }
                    }
                    step("2. Run it \(suggestedRuns) times",
                         "Put an empty cup on the scale under the tip and zero the scale. Do not empty the cup between runs.") {
                        Text("\(runs) of \(suggestedRuns) runs done").font(.headline)
                        if runningPurpose == .calibration {
                            stopButton
                        } else {
                            Button("Run for 5 seconds") { begin { dispenser.calibrationRun(pump) } }
                                .buttonStyle(BigButtonStyle())
                                .disabled(!dispenser.canStart)
                            if runs > 0 {
                                Button("Start over") { runs = 0; grams = nil }
                                    .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                                    .disabled(dispenser.isRunning)
                            }
                        }
                    }
                    step("3. Enter the total weight", "The weight of everything in the cup.") {
                        HStack {
                            TextField("0.00", value: $grams, format: .number.precision(.fractionLength(0...2)))
                                .keyboardType(.decimalPad)
                                .focused($weighing)
                                .font(.title.bold().monospacedDigit())
                                .accessibilityLabel("Total weight in grams")
                            Text("g").font(.headline)
                        }
                        .padding(14)
                        .background(Color.softButton, in: RoundedRectangle(cornerRadius: 14))
                        if let result {
                            Text("The pump delivers \(mlText(result.mlPerSecond * 60)) a minute.")
                                .font(.subheadline).foregroundStyle(Color.quietInk)
                        }
                    }
                    if let help = dispenser.connectionHelp {
                        Text(help).font(.subheadline).foregroundStyle(Color.quietInk)
                    }
                    if let problem {
                        Text(problem).font(.subheadline.weight(.semibold)).foregroundStyle(Color.warning)
                    }
                    Button("Save") {
                        guard let result else { return }
                        dispenser.setCalibration(result, for: pump)
                        dismiss()
                    }
                    .buttonStyle(BigButtonStyle())
                    .disabled(result == nil || dispenser.isRunning)
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.ground)
            .foregroundStyle(Color.ink)
            .navigationTitle("Calibrate \(pump.name.lowercased())")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(dispenser.isRunning)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { weighing = false }
                }
            }
        }
        .tint(Color.ink)
        .interactiveDismissDisabled(dispenser.isRunning)
        .onChange(of: dispenser.activity) { _, activity in activityChanged(activity) }
    }

    private var result: Calibration? {
        grams.flatMap { Calibration(totalGrams: $0, runs: runs) }
    }

    private var runningPurpose: PumpRun.Purpose? {
        if case .running(let run, _, _) = dispenser.activity { return run.purpose }
        return nil
    }

    private var stopButton: some View {
        Button("Stop") {
            if dispenser.linkState == .connected { dispenser.stop() } else { dispenser.dismiss() }
        }
        .buttonStyle(BigButtonStyle(kind: .stop))
    }

    private func begin(_ run: () -> Void) {
        problem = nil
        weighing = false
        run()
    }

    private func activityChanged(_ activity: Dispenser.Activity) {
        if case .running(let run, _, _) = activity, run.purpose == .button, runs > 0 {
            startOver("A dispense button was pressed. Empty the cup, zero the scale and start again.")
        }
        guard case .finished(let run, _, let outcome) = activity else { return }
        if run.purpose == .calibration {
            if outcome == .completed {
                runs += 1
            } else {
                // A part run is already in the cup, so the total weight would be wrong.
                startOver("That run did not finish. Empty the cup, zero the scale and start again.")
            }
        } else if outcome != .completed && outcome != .stopped {
            problem = "The pump did not finish. Check the connection and try again."
        }
        dispenser.dismiss()
    }

    private func startOver(_ reason: String) {
        runs = 0
        grams = nil
        problem = reason
    }

    private func step(_ title: String, _ detail: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            Text(detail).font(.subheadline).foregroundStyle(Color.quietInk)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 18))
    }
}
