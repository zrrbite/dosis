import SwiftUI

/// Primes a tube: gets the air out by pumping from the bottle back into the bottle.
struct FillTubeStep: View {
    let pump: Pump
    @Environment(Dispenser.self) private var dispenser

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Put both ends of the tube in the \(bottle). Run the pump until there are no air bubbles left, then press Stop.")
            PumpUntilStopped(pump: pump)
        }
    }

    private var bottle: String {
        dispenser.bottle(in: pump).map { "\($0.name) bottle" } ?? "bottle at \(pump.name.lowercased())"
    }
}

/// Runs the pump until Stop is pressed, for at most 30 seconds.
struct PumpUntilStopped: View {
    let pump: Pump
    @Environment(Dispenser.self) private var dispenser

    var body: some View {
        if isFilling {
            StopButton()
        } else {
            Button("Run the pump") { dispenser.fillTube(pump) }
                .buttonStyle(BigButtonStyle(kind: .soft))
                .disabled(!dispenser.canStart)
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

/// The same step on its own page, for one tube.
struct PrimeTubePage: View {
    let pump: Pump
    @Environment(Dispenser.self) private var dispenser
    @Environment(\.dismiss) private var dismiss
    @State private var problem: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                FillTubeStep(pump: pump)
                if let help = dispenser.connectionHelp ?? problem {
                    Text(help).font(.subheadline).foregroundStyle(Color.quietInk)
                }
                Text("If air keeps coming, check that both ends are below the surface and that the tube fits tightly on the pump.")
                    .foregroundStyle(Color.quietInk)
                Text("When you're done, wipe the tip and put it back over the glass.")
            }
            .padding(20)
        }
        .background(Color.ground)
        .foregroundStyle(Color.ink)
        .navigationTitle("Prime \(dispenser.name(of: pump)) tube")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(dispenser.isRunning)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }.disabled(dispenser.isRunning)
            }
        }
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

/// Why and when to prime the tubes, with a way to do it for each one.
struct PrimingGuideView: View {
    @Environment(Dispenser.self) private var dispenser
    @Environment(\.dismiss) private var dismiss

    private let occasions = [
        "Before the first use",
        "After changing or refilling a bottle",
        "When Dosis has not been used for some days",
        "Whenever you see a bubble in a tube",
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    section("Keep the tubes full") {
                        Text("A primed tube is full of solution from the bottle to the tip, with no air in it. The pump runs for a set time, so any air that comes through takes the place of solution and the dose is too small.")
                    }
                    section("Check for air") {
                        ForEach(occasions, id: \.self) { occasion in
                            Label(occasion, systemImage: "circle.fill").labelStyle(BulletStyle())
                        }
                    }
                    section("Prime a tube") {
                        Text("Put both ends in the bottle, so nothing is wasted, and run the pump until the air is out.")
                        ForEach(Pump.allCases) { pump in
                            NavigationLink { PrimeTubePage(pump: pump) } label: {
                                HStack(spacing: 10) {
                                    RoundedRectangle(cornerRadius: 4).fill(dispenser.color(of: pump)).frame(width: 12, height: 24)
                                    Text(dispenser.name(of: pump)).font(.headline)
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(Color.quietInk)
                                }
                                .padding(.horizontal, 14)
                                .frame(minHeight: 52)
                                .background(Color.softButton, in: RoundedRectangle(cornerRadius: 14))
                            }
                        }
                    }
                }
                .padding(20)
            }
            .background(Color.ground)
            .foregroundStyle(Color.ink)
            .navigationTitle("Priming the tubes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .tint(Color.ink)
        .interactiveDismissDisabled(dispenser.isRunning)
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 18))
    }
}

private struct BulletStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            configuration.icon.font(.system(size: 6)).foregroundStyle(Color.quietInk).accessibilityHidden(true)
            configuration.title
        }
    }
}
