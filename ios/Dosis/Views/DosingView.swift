import SwiftUI

/// Covers the screen while a dose runs, so Stop is always in reach.
struct DosingView: View {
    @Environment(Dispenser.self) private var dispenser

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            switch dispenser.activity {
            case .running(let run, let ms, _):
                let lost = dispenser.linkState != .connected
                header(lost ? "Connection lost" : "Adding \(run.pump.name.lowercased())",
                       lost ? "Dosis turns the pump off by itself when it loses the phone. Reconnecting to see how much went in."
                            : "About \(max(1, (run.milliseconds - ms + 999) / 1000)) seconds left")
                Spacer()
                progress(run, ms)
                Spacer()
                if lost {
                    Button("Close") { dispenser.dismiss() }.buttonStyle(BigButtonStyle(kind: .soft))
                } else {
                    Button("Stop") { dispenser.stop() }.buttonStyle(BigButtonStyle(kind: .stop))
                }
            case .finished(let run, let ms, let outcome):
                header(title(outcome), detail(run, outcome))
                Spacer()
                if outcome != .unknown { progress(run, ms) }
                Spacer()
                if outcome == .stopped || outcome == .linkLost, let rest = remaining(run, ms) {
                    Button("Dispense the remaining \(mlText(rest))") { dispenser.dispense(rest, from: run.pump) }
                        .buttonStyle(BigButtonStyle())
                        .disabled(!dispenser.canStart)
                    Button("End this dose") { dispenser.dismiss() }.buttonStyle(BigButtonStyle(kind: .soft))
                } else {
                    Button("Done") { dispenser.dismiss() }.buttonStyle(BigButtonStyle())
                }
            case .idle:
                Spacer()
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color.ground)
        .foregroundStyle(Color.ink)
    }

    private func header(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            Text(detail).font(.body).foregroundStyle(Color.quietInk)
        }
    }

    private func progress(_ run: PumpRun, _ ms: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(mlText(given(run, ms), decimals: 2))
                .font(.system(size: 64, weight: .bold).monospacedDigit())
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            GeometryReader { box in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.track)
                    Capsule().fill(run.pump.color)
                        .frame(width: box.size.width * min(1, Double(ms) / Double(run.milliseconds)))
                }
            }
            .frame(height: 14)
            Text("of \(mlText(target(run)))").font(.headline).foregroundStyle(Color.quietInk)
        }
        .accessibilityElement(children: .combine)
    }

    private func target(_ run: PumpRun) -> Double {
        if case .dose(let ml) = run.purpose { return ml }
        return 0
    }

    private func given(_ run: PumpRun, _ ms: Int) -> Double {
        target(run) * Double(ms) / Double(run.milliseconds)
    }

    /// Nil when what is left is too little to be worth running.
    private func remaining(_ run: PumpRun, _ ms: Int) -> Double? {
        let rest = target(run) - given(run, ms)
        return rest >= 0.1 ? rest : nil
    }

    private func title(_ outcome: Dispenser.Outcome) -> String {
        switch outcome {
        case .completed: "Done"
        case .stopped: "Stopped"
        case .linkLost: "Connection was lost"
        case .rejected: "Not started"
        case .unknown: "Check your water"
        }
    }

    private func detail(_ run: PumpRun, _ outcome: Dispenser.Outcome) -> String {
        switch outcome {
        case .completed: "\(run.pump.name) has been added. Give the water a stir."
        case .stopped: "The pump is off."
        case .linkLost: "Dosis turned the pump off when it lost the phone."
        case .rejected: "Dosis refused this dose, so nothing was added."
        case .unknown: "Dosis did not report back, so some or none of the \(run.pump.name.lowercased()) may have gone in."
        }
    }
}
