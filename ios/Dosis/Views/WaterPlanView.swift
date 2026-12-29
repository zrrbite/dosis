import SwiftUI

/// Works out the drink's doses from levels in ppm, the way Brewer's Friend's water calculator
/// is filled in: starting water, dilution and target.
struct WaterPlanView: View {
    let dispenser: Dispenser
    @Environment(\.dismiss) private var dismiss
    @State private var plan: WaterPlan
    @State private var suggestion: [Salt] = []
    @State private var liters: Double?
    @FocusState private var isTyping: Bool

    init(dispenser: Dispenser) {
        self.dispenser = dispenser
        var plan = dispenser.drink.waterPlan ?? WaterPlan()
        if plan.leftOut == nil {
            let loaded = Pump.allCases.compactMap { dispenser.bottle(in: $0)?.id }
            plan.leftOut = Set(loaded.filter { !dispenser.drink.uses($0) })
        }
        _plan = State(initialValue: plan)
        _liters = State(initialValue: dispenser.drink.waterMl / 1000)
    }

    /// Brewer's Friend shows a difference in green up to this many ppm.
    private static let closeEnough = 20.0

    private var waterMl: Double { Water.clamped((liters ?? 0) * 1000) }
    private var result: WaterPlan.Result { plan.result(waterMl: waterMl, bottles: stock) }

    private var loaded: [Bottle] { Pump.allCases.compactMap { dispenser.bottle(in: $0) } }

    /// The bottles this drink may use.
    private var stock: [WaterPlan.Stock] { allStock.filter { !isLeftOut($0.id) } }

    private func isLeftOut(_ bottle: Bottle.ID) -> Bool { plan.leftOut?.contains(bottle) ?? false }

    /// The loaded bottles that can be calculated with.
    private var allStock: [WaterPlan.Stock] {
        loaded.compactMap { bottle in
            guard let salt = bottle.salt, let strength = bottle.gramsPerLitre, strength > 0 else { return nil }
            return WaterPlan.Stock(id: bottle.id, salt: salt, gramsPerLiter: strength)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    water
                    levels
                    doses
                    betterMinerals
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
                        .disabled(result.ml.isEmpty || liters == nil)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(Color.ground)
                }
            }
        }
        .foregroundStyle(Color.ink)
        .tint(Color.ink)
        .task(id: [plan.countingOwnGypsum(waterMl: waterMl)]) { suggestion = plan.countingOwnGypsum(waterMl: waterMl).bestThree() }
    }

    private func use() {
        if dispenser.drink.use(plan, bottles: stock, waterMl: waterMl) { dismiss() }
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
            Menu("Fill in a beer profile") {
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

    private var doses: some View {
        Section {
            if plan.target.isEmpty {
                Text("Enter a target to see the doses.").foregroundStyle(Color.quietInk)
            } else if result.isTooWeak {
                Text("The bottles are too weak for this target. Mix a stronger solution.").foregroundStyle(Color.warning)
            } else {
                ForEach(loaded, content: doseRow)
            }
            if !over.isEmpty {
                note("Before any doses, there is already more \(over.map { $0.name.lowercased() }.formatted(.list(type: .and))) than the target. Mix in distilled or RO water.")
            }
            Toggle("I add gypsum by hand", isOn: $plan.usesGypsum)
            if plan.usesGypsum {
                row("Gypsum", unit: "g", $plan.ownGypsumGrams)
                note(plan.ownGypsumGrams == nil
                    ? "Suggested: \(result.gypsumGrams.formatted(.number.precision(.fractionLength(1)))) g. Enter your own amount to use that instead."
                    : "The other doses make room for this. Clear it to see a suggestion.")
                note("In the mash or not, the ppm count it as spread over all \(literText(waterMl)).")
            }
            Toggle("Levels may go over the target", isOn: $plan.mayGoOver)
        } header: {
            Text("Doses").foregroundStyle(Color.quietInk)
        } footer: {
            Text("Each mineral adds two things at once, so not every target can be met. Gypsum adds calcium and sulfate, but dissolves too poorly for a bottle.")
                .foregroundStyle(Color.quietInk)
        }
    }

    private var over: [Ion] {
        let plan = plan.countingOwnGypsum(waterMl: waterMl)
        return Ion.allCases.filter { plan.level(ofSource: $0) > (plan.target[$0] ?? .infinity) + 0.5 }
    }

    @ViewBuilder private func doseRow(_ bottle: Bottle) -> some View {
        let ml = result.ml[bottle.id]
        VStack(alignment: .leading, spacing: 4) {
            if bottle.salt == nil {
                row(bottle.name, "Not counted")
            } else if (bottle.gramsPerLitre ?? 0) <= 0 {
                row(bottle.name, "No strength set")
                note("Enter this bottle's strength in g/L to include it.")
            } else {
                Toggle(isOn: Binding(get: { !isLeftOut(bottle.id) }, set: { isOn in
                    var leftOut = plan.leftOut ?? []
                    if isOn { leftOut.remove(bottle.id) } else { leftOut.insert(bottle.id) }
                    plan.leftOut = leftOut
                })) {
                    row(bottle.name, isLeftOut(bottle.id) ? "Off" : mlText(ml ?? 0))
                }
                .tint(bottle.color)
                if let ml, let fixes = WaterPlan.fixes(forTooSmall: ml, waterMl: waterMl, gramsPerLiter: bottle.gramsPerLitre ?? 0) {
                    note("Too little to measure. Treat at least \(literText(fixes.leastWaterMl)), or use a bottle of at most \(fixes.mostGramsPerLiter.formatted(.number.precision(.significantDigits(1...2)).rounded(rule: .down))) g/L.")
                }
            }
        }
    }

    /// Only shown when other minerals get clearly closer than the loaded ones.
    @ViewBuilder private var betterMinerals: some View {
        let plan = plan.countingOwnGypsum(waterMl: waterMl)
        let now = plan.miss(with: allStock.map(\.salt)), best = plan.miss(with: suggestion)
        if !plan.target.isEmpty, !suggestion.isEmpty, best < now - 10 {
            Section {
                Text(suggestion.map(\.name).formatted(.list(type: .and)))
            } header: {
                Text("Closest minerals for this target").foregroundStyle(Color.quietInk)
            } footer: {
                Text("With these loaded, the differences add up to \(Int(best.rounded())) ppm instead of \(Int(now.rounded())).")
                    .foregroundStyle(Color.quietInk)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(Color.quietInk)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).font(.headline.monospacedDigit())
        }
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
