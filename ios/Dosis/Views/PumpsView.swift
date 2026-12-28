import SwiftUI

struct PumpsView: View {
    @Environment(Dispenser.self) private var dispenser
    @State private var calibrating: Pump?
    @FocusState private var editing: Pump?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Pumps").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                        Spacer()
                        LinkBadge(state: dispenser.linkState)
                    }
                    if let help = dispenser.linkState.help {
                        Text(help).font(.subheadline).foregroundStyle(Color.quietInk)
                    }
                    ForEach(Pump.allCases) { pump in
                        PumpCard(pump: pump, editing: $editing) { calibrating = pump }
                    }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.ground)
            .toolbar(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { editing = nil }
                }
            }
        }
        .foregroundStyle(Color.ink)
        .tint(Color.ink)
        .sheet(item: $calibrating) { CalibrationView(pump: $0) }
        .fullScreenCover(isPresented: showsDose) { DosingView() }
    }

    private var showsDose: Binding<Bool> {
        Binding(get: { dispenser.doseRun != nil }, set: { if !$0 { dispenser.dismiss() } })
    }
}

extension Dispenser {
    /// The dose being given or just finished. Calibration shows its own progress.
    var doseRun: PumpRun? {
        switch activity {
        case .running(let run, _, _), .finished(let run, _, _):
            if case .dose = run.purpose { return run }
            return nil
        case .idle:
            return nil
        }
    }
}

struct LinkBadge: View {
    let state: LinkState

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .strokeBorder(Color.ink, lineWidth: 2)
                .background(Circle().fill(state == .connected ? Color.ink : .clear))
                .frame(width: 10, height: 10)
            Text(state == .connected ? connectedText : "Not connected")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.quietInk)
        }
        .accessibilityElement(children: .combine)
    }

    private var connectedText: String {
        #if targetEnvironment(simulator)
        "Simulated"
        #else
        "Connected"
        #endif
    }
}

extension LinkState {
    var help: String? {
        switch self {
        case .connected: nil
        case .searching: "Looking for Dosis. Check that it is switched on and nearby."
        case .bluetoothOff: "Turn on Bluetooth to reach Dosis."
        case .notAllowed: "Allow Bluetooth for Dosis in the Settings app."
        }
    }
}

struct PumpCard: View {
    let pump: Pump
    let editing: FocusState<Pump?>.Binding
    let calibrate: () -> Void
    @Environment(Dispenser.self) private var dispenser

    var body: some View {
        let dose = dispenser.dose(for: pump)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 4).fill(pump.color).frame(width: 12, height: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(pump.name).font(.headline)
                    Text(pump.salt).font(.subheadline).foregroundStyle(Color.quietInk)
                }
                Spacer()
                if isCalibrated {
                    Button("Calibrate", action: calibrate).font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                }
            }
            HStack(spacing: 12) {
                stepButton("minus", label: "Less \(pump.name.lowercased())", by: -Dose.step)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    TextField("Dose", value: doseBinding, format: .number.precision(.fractionLength(1)))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .font(.system(size: 36, weight: .bold).monospacedDigit())
                        .focused(editing, equals: pump)
                        .fixedSize()
                        .accessibilityLabel("\(pump.name) dose in millilitres")
                    Text("ml").font(.headline)
                }
                .frame(maxWidth: .infinity)
                stepButton("plus", label: "More \(pump.name.lowercased())", by: Dose.step)
            }
            if isCalibrated {
                if let note = note(for: dose) {
                    Text(note).font(.subheadline).foregroundStyle(Color.quietInk)
                }
                Button("Dispense \(mlText(dose))") { dispenser.dispense(dose, from: pump) }
                    .buttonStyle(BigButtonStyle())
                    .disabled(!dispenser.canStart || editing.wrappedValue != nil || dispenser.doseMilliseconds(dose, for: pump) == nil)
            } else {
                Button("Calibrate before first use", action: calibrate).buttonStyle(BigButtonStyle())
            }
        }
        .padding(16)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 18))
    }

    private var isCalibrated: Bool { dispenser.calibrations[pump] != nil }

    private var doseBinding: Binding<Double> {
        Binding(get: { dispenser.dose(for: pump) }, set: { dispenser.setDose($0, for: pump) })
    }

    private func note(for dose: Double) -> String? {
        if dispenser.doseMilliseconds(dose, for: pump) == nil {
            return "This would take the pump more than a minute. Split it into smaller doses."
        }
        return dose < Dose.lessAccurateBelow ? "Doses under 2 ml are less accurate." : nil
    }

    private func stepButton(_ symbol: String, label: String, by change: Double) -> some View {
        Button {
            dispenser.setDose(dispenser.dose(for: pump) + change, for: pump)
        } label: {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .frame(width: 56, height: 52)
                .background(Color.softButton, in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }
}
