import SwiftUI

/// Covers the screen while the pumps run, so Stop is always in reach.
struct DosingView: View {
    @Environment(Dispenser.self) private var dispenser

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            switch dispenser.activity {
            case .running(let run, let elapsed, _):
                running(run, elapsed)
            case .finished(let run, let elapsed, let outcome):
                finished(run, elapsed, outcome)
            case .idle:
                Spacer()
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color.ground)
        .foregroundStyle(Color.ink)
    }

    @ViewBuilder private func running(_ run: PumpRun, _ elapsed: PumpTimes) -> some View {
        let lost = dispenser.linkState != .connected
        let current = Pump.allCases.first { elapsed[$0] < run.times[$0] }
        if lost {
            header("Connection lost", run.purpose == .button
                ? "This dose was started on Dosis, so it carries on without the phone."
                : "Dosis turns the pump off by itself when it loses the phone. Reconnecting to see how much went in.")
        } else {
            let left = max(1, (run.times.total - elapsed.total + millisecondsLater(run) + 999) / 1000)
            header("Adding \(current.map(dispenser.name) ?? "minerals")",
                   (run.purpose == .button ? "Started with the button. " : "") + "About \(left) seconds left")
        }
        Spacer()
        progress(run, elapsed)
        Spacer()
        if lost {
            Button("Close") { dispenser.dismiss() }.buttonStyle(BigButtonStyle(kind: .soft))
        } else {
            Button("Stop") { dispenser.stop() }.buttonStyle(BigButtonStyle(kind: .stop))
        }
    }

    @ViewBuilder private func finished(_ run: PumpRun, _ elapsed: PumpTimes, _ outcome: Dispenser.Outcome) -> some View {
        let rest = remaining(run, elapsed)
        header(title(outcome), detail(outcome))
        Spacer()
        if outcome != .unknown && outcome != .notStarted { progress(run, elapsed) }
        Spacer()
        if [.stopped, .linkLost, .noPower, .paused].contains(outcome), !rest.isEmpty {
            if let help = dispenser.connectionHelp {
                Text(help).font(.subheadline).foregroundStyle(Color.quietInk)
            }
            Button("Dispense the remaining \(mlText(rest.values.reduce(0, +)))") { dispenser.dispense(rest, given: given(run, elapsed)) }
                .buttonStyle(BigButtonStyle())
                .disabled(!dispenser.canStart)
            Button("End this dose") { dispenser.dismiss() }.buttonStyle(BigButtonStyle(kind: .soft))
        } else {
            Button("Done") { dispenser.dismiss() }.buttonStyle(BigButtonStyle())
        }
    }

    private func header(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            Text(detail).font(.body).foregroundStyle(Color.quietInk)
        }
    }

    private func progress(_ run: PumpRun, _ elapsed: PumpTimes) -> some View {
        VStack(spacing: 28) {
            ForEach(Pump.allCases.filter { target(run, $0) > 0 }) { pump in
                let done = given(run, elapsed)[pump] ?? 0
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(dispenser.name(of: pump)).font(.headline)
                        Spacer()
                        Text(done.formatted(.number.precision(.fractionLength(2))) + " ml").font(.title.bold().monospacedDigit())
                        Text("of \(mlText(target(run, pump)))").font(.subheadline).foregroundStyle(Color.quietInk)
                    }
                    GeometryReader { box in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.track)
                            Capsule().fill(dispenser.color(of: pump)).frame(width: box.size.width * min(1, done / max(target(run, pump), 0.001)))
                        }
                    }
                    .frame(height: 14)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func target(_ run: PumpRun, _ pump: Pump) -> Double {
        if case .dose(let ml, let given, let later) = run.purpose {
            return (given[pump] ?? 0) + (ml[pump] ?? 0) + (later[pump] ?? 0)
        }
        return dispenser.calibrations[pump]?.ml(afterMilliseconds: run.times[pump]) ?? 0
    }

    /// What has gone in so far, earlier runs of a split dose included.
    private func given(_ run: PumpRun, _ elapsed: PumpTimes) -> [Pump: Double] {
        guard case .dose(let ml, let given, _) = run.purpose else {
            return Dictionary(uniqueKeysWithValues: Pump.allCases.map {
                ($0, dispenser.calibrations[$0]?.ml(afterMilliseconds: elapsed[$0]) ?? 0)
            })
        }
        let now = ml.map { pump, ml in (pump, ml * Double(elapsed[pump]) / Double(max(1, run.times[pump]))) }
        return given.merging(now, uniquingKeysWith: +)
    }

    private func millisecondsLater(_ run: PumpRun) -> Int {
        guard case .dose(_, _, let later) = run.purpose else { return 0 }
        return later.reduce(0) { $0 + Int($1.value / (dispenser.calibrations[$1.key]?.mlPerSecond ?? 1) * 1000) }
    }

    /// Leaves out pumps with too little left to be worth running.
    private func remaining(_ run: PumpRun, _ elapsed: PumpTimes) -> [Pump: Double] {
        guard case .dose = run.purpose else { return [:] }
        let given = given(run, elapsed)
        var rest: [Pump: Double] = [:]
        for pump in Pump.allCases {
            let left = target(run, pump) - (given[pump] ?? 0)
            if left >= 0.1 { rest[pump] = left }
        }
        return rest
    }

    private func title(_ outcome: Dispenser.Outcome) -> String {
        switch outcome {
        case .completed: "Done"
        case .stopped: "Stopped"
        case .linkLost: "Connection was lost"
        case .noPower: "The pumps lost power"
        case .paused: "Paused"
        case .notStarted: "Not started"
        case .unknown: "Check your water"
        }
    }

    private func detail(_ outcome: Dispenser.Outcome) -> String {
        switch outcome {
        case .completed: "Give the water a stir."
        case .stopped: "The pumps are off."
        case .linkLost: "Dosis turned the pump off when it lost the phone."
        case .noPower: "The stop button was pressed, or the 12 V supply was cut."
        case .paused: "The app was away when a run ended, so Dosis is waiting. Check that the tubes are over your water."
        case .notStarted: "Dosis was busy or refused this dose, so nothing was added."
        case .unknown: "Dosis did not report back, so some or none of the dose may have gone in."
        }
    }
}
