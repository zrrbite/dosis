import SwiftUI

/// Gets the air out of a tube, by pumping from the bottle back into the bottle.
struct FillTubeStep: View {
    let pump: Pump
    @Environment(Dispenser.self) private var dispenser

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Put both ends of the tube in the \(pump.name.lowercased()) bottle. Run the pump until there are no air bubbles left, then press Stop.")
            if isFilling {
                StopButton()
            } else {
                Button("Run the pump") { dispenser.fillTube(pump) }
                    .buttonStyle(BigButtonStyle(kind: .soft))
                    .disabled(!dispenser.canStart)
            }
        }
    }

    private var isFilling: Bool {
        if case .running(let run, _, _) = dispenser.activity { return run.purpose == .fillTube }
        return false
    }
}

struct StopButton: View {
    @Environment(Dispenser.self) private var dispenser

    var body: some View {
        Button("Stop") {
            if dispenser.linkState == .connected { dispenser.stop() } else { dispenser.dismiss() }
        }
        .buttonStyle(BigButtonStyle(kind: .stop))
    }
}

/// The same step on its own, for after a bottle change.
struct FillTubeView: View {
    let pump: Pump
    @Environment(Dispenser.self) private var dispenser
    @Environment(\.dismiss) private var dismiss
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Do this after changing a bottle, or when you see air in the tube. Air makes the dose too small.")
                        .foregroundStyle(Color.quietInk)
                    FillTubeStep(pump: pump)
                    if let help = dispenser.connectionHelp ?? problem {
                        Text(help).font(.subheadline).foregroundStyle(Color.quietInk)
                    }
                    Text("When you're done, wipe the tip and put it back over the glass.")
                }
                .padding(20)
            }
            .background(Color.ground)
            .foregroundStyle(Color.ink)
            .navigationTitle("Fill \(pump.name.lowercased()) tube")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.disabled(dispenser.isRunning)
                }
            }
        }
        .tint(Color.ink)
        .interactiveDismissDisabled(dispenser.isRunning)
        .onChange(of: dispenser.activity) { _, activity in
            if case .running = activity { problem = nil }
            guard case .finished(_, _, let outcome) = activity else { return }
            if outcome != .completed && outcome != .stopped {
                problem = "The pump did not finish. Check the connection and try again."
            }
            dispenser.dismiss()
        }
    }
}
