import SwiftUI

/// The main screen: choose a drink, choose its minerals and doses, and dispense.
struct DrinkView: View {
    @Environment(Dispenser.self) private var dispenser
    @State private var sheet: PumpSheet?
    @State private var naming: Naming?
    @State private var name = ""
    @FocusState private var editing: Field?

    private enum Naming { case new, rename }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    drinkPicker
                    if let help = dispenser.connectionHelp {
                        Text(help).font(.subheadline).foregroundStyle(Color.quietInk)
                    }
                    WaterCard(editing: $editing)
                    Button {
                        editing = nil
                        sheet = .waterPlan
                    } label: {
                        Label("Set doses from ppm", systemImage: "function")
                    }
                    .buttonStyle(BigButtonStyle(kind: .soft))
                    ForEach(Pump.allCases) { pump in
                        PumpCard(pump: pump, editing: $editing) { sheet = $0 }
                    }
                    Text(buttonsNote).font(.subheadline).foregroundStyle(Color.quietInk)
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.ground)
            .safeAreaInset(edge: .bottom) {
                if editing == nil { dispenseButton }
            }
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
        .alert(naming == .rename ? "Rename drink" : "New drink", isPresented: isNaming) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Save", action: saveName)
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .guide: PrimingGuideView()
            case .waterPlan: WaterPlanView(dispenser: dispenser)
            case .prime(let pump):
                NavigationStack { PrimeTubePage(pump: pump) }
                    .tint(Color.ink)
                    .interactiveDismissDisabled(dispenser.isRunning)
            case .calibrate(let pump): CalibrationView(pump: pump)
            }
        }
        .fullScreenCover(isPresented: showsRun) { DosingView() }
    }

    private var header: some View {
        HStack {
            Text(dispenser.drink.name).font(.largeTitle.bold()).lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
            Menu {
                Button("Rename", systemImage: "pencil") { ask(.rename, dispenser.drink.name) }
                Button("Delete", systemImage: "trash", role: .destructive) { dispenser.deleteDrink() }
                    .disabled(dispenser.drinks.count < 2)
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Change this drink")
            Spacer()
            LinkBadge(state: dispenser.linkState)
        }
    }

    private var drinkPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(dispenser.drinks) { drink in
                    let selected = drink.id == dispenser.selectedID
                    Button(drink.name) {
                        editing = nil
                        dispenser.select(drink.id)
                    }
                    .font(.headline)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 44)
                    .foregroundStyle(selected ? Color.ground : Color.ink)
                    .background(selected ? Color.ink : Color.softButton, in: Capsule())
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                Button { ask(.new, "") } label: {
                    Image(systemName: "plus").font(.headline).frame(width: 44, height: 44)
                        .background(Color.softButton, in: Circle())
                }
                .accessibilityLabel("New drink")
            }
        }
    }

    private var dispenseButton: some View {
        VStack(spacing: 2) {
            Button { sheet = .guide } label: {
                Label("Any air in the tubes? Prime them first", systemImage: "info.circle")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .foregroundStyle(Color.quietInk)
            Button(dispenser.drink.pumps.isEmpty ? "Choose a mineral"
                : "Dispense \(mlText(dispenser.drink.totalMl)) for \(literText(dispenser.drink.waterMl))") {
                dispenser.dispenseDrink()
            }
            .buttonStyle(BigButtonStyle())
            .disabled(!dispenser.canStart || !dispenser.drinkIsReady)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 10)
        .background(Color.ground)
    }

    private var buttonsNote: String {
        if dispenser.buttonsAreUpToDate || dispenser.calibrations.isEmpty {
            return "Each button on Dosis gives its mineral's dose for \(literText(dispenser.drink.waterMl)) of this drink, "
                + "also when the phone is away. Minerals that are off, or whose dose doesn't fit in one run, do nothing."
        }
        return dispenser.linkState == .connected ? "Updating the buttons on Dosis."
            : "The buttons on Dosis still give the earlier doses. They update when the phone connects."
    }

    // MARK: Names

    private var isNaming: Binding<Bool> {
        Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })
    }

    private func ask(_ kind: Naming, _ current: String) {
        editing = nil
        name = current
        naming = kind
    }

    private func saveName() {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if naming == .rename { dispenser.drink.name = name } else { dispenser.addDrink(named: name) }
    }

    /// Priming a tube and calibrating show their own progress.
    private var showsRun: Binding<Bool> {
        Binding(get: {
            switch dispenser.activity {
            case .running(let run, _, _), .finished(let run, _, _):
                run.purpose != .fillTube && run.purpose != .calibration && sheet == nil
            case .idle: false
            }
        }, set: { if !$0 { dispenser.dismiss() } })
    }
}

extension Dispenser {
    /// Why nothing can be dispensed right now.
    var connectionHelp: String? {
        switch linkState {
        case .connected:
            pumpsHavePower ? nil : "The pumps have no power. Check the stop button on Dosis and the 12 V supply."
        case .searching: "Looking for Dosis. Check that it is switched on and nearby."
        case .bluetoothOff: "Turn on Bluetooth to reach Dosis."
        case .notAllowed: "Allow Bluetooth for Dosis in the Settings app."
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

enum PumpSheet: Identifiable, Hashable {
    case guide, waterPlan, prime(Pump), calibrate(Pump)

    var id: Self { self }
}

/// The number being typed.
enum Field: Hashable {
    case water, recipeWater, dose(Pump)
}

/// How much water there is now, and how much the recipe's doses are for.
struct WaterCard: View {
    let editing: FocusState<Field?>.Binding
    @Environment(Dispenser.self) private var dispenser

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Your water").font(.headline)
            HStack(spacing: 12) {
                StepButton(symbol: "minus", label: "Less water") { step(-Water.step) }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    field("Water in litres", water, .water)
                        .font(.system(size: 36, weight: .bold).monospacedDigit())
                    Text("L").font(.headline)
                }
                .frame(maxWidth: .infinity)
                StepButton(symbol: "plus", label: "More water") { step(Water.step) }
            }
            HStack(spacing: 8) {
                Text("The doses below are for")
                HStack(spacing: 4) {
                    field("Water the doses are for, in litres", recipeWater, .recipeWater)
                    Text("L")
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.ink)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(Color.softButton, in: RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
                .onTapGesture { editing.wrappedValue = .recipeWater }
            }
            .font(.subheadline)
            .foregroundStyle(Color.quietInk)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 18))
    }

    private func field(_ label: String, _ liters: Binding<Double>, _ field: Field) -> some View {
        // The placeholder sets the least width, so it is short.
        TextField("0", value: liters, format: .number.precision(.fractionLength(0...3)))
            .keyboardType(.decimalPad)
            .multilineTextAlignment(.trailing)
            .focused(editing, equals: field)
            .fixedSize()
            .accessibilityLabel(label)
    }

    private var water: Binding<Double> {
        Binding(get: { dispenser.drink.waterMl / 1000 }, set: { dispenser.drink.setWaterMl($0 * 1000) })
    }

    private var recipeWater: Binding<Double> {
        Binding(get: { dispenser.drink.recipeWaterMl / 1000 }, set: { dispenser.drink.setRecipeWaterMl($0 * 1000) })
    }

    private func step(_ ml: Double) {
        dispenser.drink.setWaterMl(dispenser.drink.waterMl + ml)
    }
}

/// One mineral in the drink: on or off, and its dose.
struct PumpCard: View {
    let pump: Pump
    let editing: FocusState<Field?>.Binding
    let open: (PumpSheet) -> Void
    @Environment(Dispenser.self) private var dispenser

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle(isOn: isOn) {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 4).fill(pump.color).frame(width: 12, height: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pump.name).font(.headline)
                        Text(pump.salt).font(.subheadline).foregroundStyle(Color.quietInk)
                    }
                }
            }
            .tint(pump.color)
            if isOn.wrappedValue { dose }
        }
        .padding(16)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder private var dose: some View {
        let drink = dispenser.drink
        let problem = dispenser.doseProblem(for: pump)
        HStack(spacing: 12) {
            StepButton(symbol: "minus", label: "Less \(pump.name.lowercased())") { step(-Dose.step) }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                TextField("Dose", value: mlBinding, format: .number.precision(.fractionLength(1)))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .font(.system(size: 36, weight: .bold).monospacedDigit())
                    .focused(editing, equals: .dose(pump))
                    .fixedSize()
                    .accessibilityLabel("\(pump.name) dose in millilitres")
                Text("ml").font(.headline)
            }
            .frame(maxWidth: .infinity)
            StepButton(symbol: "plus", label: "More \(pump.name.lowercased())") { step(Dose.step) }
        }
        if drink.waterMl != drink.recipeWaterMl {
            Text("\(mlText(drink.scaledMl(of: pump))) for your \(literText(drink.waterMl))")
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        if problem == .notCalibrated {
            Button("Calibrate before first use") { open(.calibrate(pump)) }.buttonStyle(BigButtonStyle(kind: .soft))
        } else {
            if let note = note(problem) {
                Text(note).font(.subheadline).foregroundStyle(Color.quietInk)
            }
            HStack {
                Button("Dispense only this") { dispenser.dispenseOnly(pump) }
                    .disabled(!dispenser.canStart || editing.wrappedValue != nil || problem != nil)
                Spacer()
                Button("Prime tube") { open(.prime(pump)) }
                Spacer()
                Button("Calibrate") { open(.calibrate(pump)) }
            }
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: 44)
        }
    }

    private var isOn: Binding<Bool> {
        Binding(get: { dispenser.drink.uses(pump) }, set: { dispenser.drink.setUses(pump, $0) })
    }

    private var mlBinding: Binding<Double> {
        Binding(get: { dispenser.drink.ml(of: pump) }, set: { dispenser.drink.setMl($0, of: pump) })
    }

    private func note(_ problem: Dispenser.DoseProblem?) -> String? {
        switch problem {
        case .tooLarge(let most):
            "Too much to dispense. With this dose, Dosis can treat at most \(literText(most)) at a time."
        case .tooSmall(let least):
            "Too little to measure. With this dose, Dosis needs at least \(literText(least)) of water."
        case .notCalibrated: nil
        case nil:
            if dispenser.runs(for: pump) > 1 {
                "Goes in as \(dispenser.runs(for: pump)) runs, one after another. The button on Dosis can't give this much."
            } else {
                dispenser.drink.scaledMl(of: pump) < Dose.lessAccurateBelow ? "Doses under 2 ml are less accurate." : nil
            }
        }
    }

    private func step(_ ml: Double) {
        dispenser.drink.setMl(dispenser.drink.ml(of: pump) + ml, of: pump)
    }
}
