import SwiftUI

/// Works out the drink's doses from levels in ppm, the way Brewer's Friend's water calculator
/// is filled in: starting water, dilution and target.
struct WaterPlanView: View {
    let dispenser: Dispenser
    @Environment(\.dismiss) private var dismiss
    @State private var plan: WaterPlan
    @State private var bottles: Bottles
    @State private var liters: Double?
    @FocusState private var isTyping: Bool

    init(dispenser: Dispenser) {
        self.dispenser = dispenser
        _plan = State(initialValue: dispenser.drink.waterPlan ?? WaterPlan())
        _bottles = State(initialValue: dispenser.bottles)
        _liters = State(initialValue: dispenser.drink.waterMl / 1000)
    }

    /// Brewer's Friend shows a difference in green up to this many ppm.
    private static let closeEnough = 20.0

    private var waterMl: Double { Water.clamped((liters ?? 0) * 1000) }
    private var result: WaterPlan.Result { plan.result(waterMl: waterMl, bottles: bottles) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    water
                    levels
                    bottleStrengths
                    doses
                }
                .listRowBackground(Color.card)
            }
            .scrollContentBackground(.hidden)
            .background(Color.ground)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Doses from ppm")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { isTyping = false }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !isTyping {
                    Button("Use these doses", action: use)
                        .buttonStyle(BigButtonStyle())
                        .disabled(!result.isUsable || liters == nil)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(Color.ground)
                }
            }
        }
        .foregroundStyle(Color.ink)
        .tint(Color.ink)
        // Kept even if the doses aren't used, so the strengths are only typed once.
        .onDisappear { dispenser.bottles = bottles }
    }

    private func use() {
        if dispenser.drink.use(plan, bottles: bottles, waterMl: waterMl) { dismiss() }
    }

    private var water: some View {
        Section {
            row("Water", unit: "L", $liters)
            row("Distilled or RO water in it", unit: "%", Binding(
                get: { plan.dilution == 0 ? nil : plan.dilution },
                set: { plan.dilution = min(max($0 ?? 0, 0), 100) }))
        } footer: {
            Text("For beer, count all the water that goes in, also what boils off.").foregroundStyle(Color.quietInk)
        }
    }

    private var levels: some View {
        Section {
            Menu("Fill in a target profile") {
                ForEach(WaterPlan.profiles, id: \.name) { profile in
                    Button(profile.name) { plan.target = profile.target }
                }
                Button("Clear the target", role: .destructive) { plan.target = [:] }
            }
            HStack {
                Text("ppm").frame(maxWidth: .infinity, alignment: .leading)
                Text("Start").frame(width: 62)
                Text("Target").frame(width: 62)
                Text("Result").frame(width: 62, alignment: .trailing)
            }
            .font(.subheadline)
            .foregroundStyle(Color.quietInk)
            ForEach(Ion.allCases, content: levelRow)
        } header: {
            Text("Levels").foregroundStyle(Color.quietInk)
        } footer: {
            Text("Start is your tap water, from the waterworks' report. Leave it empty for distilled or RO water. Leave a target empty if it doesn't matter. ppm is the same as mg/L. If the report gives alkalinity as CaCO₃, multiply by 1.22 to get bicarbonate.")
                .foregroundStyle(Color.quietInk)
        }
    }

    private func levelRow(_ ion: Ion) -> some View {
        let level = result.levels[ion] ?? 0
        let difference = plan.target[ion].map { (level - $0).rounded() }
        return HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(ion.symbol).font(.headline)
                Text(ion.name).font(.caption).foregroundStyle(Color.quietInk)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            field("\(ion.name) at the start", value($plan.source, ion)).frame(width: 62)
            field("\(ion.name) target", value($plan.target, ion)).frame(width: 62)
            VStack(alignment: .trailing, spacing: 1) {
                Text(level.formatted(.number.precision(.fractionLength(0)))).font(.headline.monospacedDigit())
                if let difference, difference != 0 {
                    Text(difference.formatted(.number.sign(strategy: .always()).precision(.fractionLength(0))))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(abs(difference) > Self.closeEnough ? Color.warning : Color.quietInk)
                }
            }
            .frame(width: 62, alignment: .trailing)
            .accessibilityElement(children: .combine)
        }
    }

    private var bottleStrengths: some View {
        Section {
            ForEach(Pump.allCases) { pump in
                row(pump == .calcium && bottles.calciumIsDihydrate ? "CaCl₂·2H₂O" : pump.salt, unit: "g/L",
                    value($bottles.gramsPerLiter, pump))
            }
            Picker("Calcium chloride", selection: $bottles.calciumIsDihydrate) {
                Text("Dihydrate").tag(true)
                Text("Water-free").tag(false)
            }
        } header: {
            Text("Your bottles").foregroundStyle(Color.quietInk)
        } footer: {
            Text("Grams of salt in each litre of finished solution. The calcium chloride label says which kind it is.")
                .foregroundStyle(Color.quietInk)
        }
    }

    private var doses: some View {
        Section {
            if plan.target.isEmpty {
                Text("Enter a target to see the doses.").foregroundStyle(Color.quietInk)
            } else {
                if result.isTooWeak {
                    Text("The bottles are too weak for this target. Mix a stronger solution.").foregroundStyle(Color.warning)
                }
                ForEach(Pump.allCases, content: doseRow)
            }
        } header: {
            Text("Doses").foregroundStyle(Color.quietInk)
        } footer: {
            Text("Each mineral adds two things at once, so both can't always be met.").foregroundStyle(Color.quietInk)
        }
    }

    @ViewBuilder private func doseRow(_ pump: Pump) -> some View {
        let ml = result.ml[pump]
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                RoundedRectangle(cornerRadius: 4).fill(pump.color).frame(width: 10, height: 24)
                Text(pump.name).font(.headline)
                Spacer()
                if result.missingStrength.contains(pump) {
                    Text("Enter its strength").foregroundStyle(Color.warning)
                } else if !result.isTooWeak {
                    Text(mlText(ml ?? 0)).font(.title3.bold().monospacedDigit())
                }
            }
            if pump.ions.allSatisfy({ plan.target[$0] != nil }) {
                Picker("Meet", selection: Binding(get: { plan.meets[pump] }, set: { plan.meets[pump] = $0 })) {
                    Text("Go over neither").tag(Ion?.none)
                    ForEach(pump.ions) { Text($0.name).tag(Ion?.some($0)) }
                }
                .pickerStyle(.menu)
                .font(.subheadline)
            }
            if let note = note(pump, ml) {
                Text(note).font(.subheadline).foregroundStyle(Color.quietInk)
            }
        }
    }

    private func note(_ pump: Pump, _ ml: Double?) -> String? {
        let over = pump.ions.filter { plan.level(ofSource: $0) > (plan.target[$0] ?? .infinity) + 0.5 }
        if !over.isEmpty {
            return "Your water already has more \(over.map { $0.name.lowercased() }.formatted(.list(type: .and))) than the target. Mix in distilled or RO water."
        }
        if let ml, ml < Dose.range.lowerBound {
            return "Too little to measure. Use a weaker solution or more water."
        }
        if pump == .magnesium, (result.levels[.magnesium] ?? 0) > 30 {
            return "More than 30 ppm magnesium can taste bitter. For more sulfate, weigh in gypsum by hand."
        }
        return nil
    }

    // MARK: Fields

    private func value<Key: Hashable>(_ values: Binding<[Key: Double]>, _ key: Key) -> Binding<Double?> {
        Binding(get: { values.wrappedValue[key] }, set: { values.wrappedValue[key] = $0.map { max(0, $0) } })
    }

    private func row(_ title: String, unit: String, _ value: Binding<Double?>) -> some View {
        HStack {
            Text(title)
            Spacer()
            field(title, value).frame(width: 90)
            Text(unit).foregroundStyle(Color.quietInk).frame(width: 32, alignment: .leading)
        }
    }

    private func field(_ label: String, _ value: Binding<Double?>) -> some View {
        TextField("–", value: value, format: .number.precision(.fractionLength(0...2)))
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.center)
            .focused($isTyping)
            .frame(minHeight: 40)
            .background(Color.softButton, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityLabel(label)
    }
}
