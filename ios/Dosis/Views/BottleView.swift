import SwiftUI

/// Choose what a pump holds. Changing it goes through rinsing, swapping and priming.
struct BottleView: View {
    let pump: Pump
    @Environment(Dispenser.self) private var dispenser
    @Environment(\.dismiss) private var dismiss
    @State private var path: [Page] = []

    enum Page: Hashable { case new, edit(Bottle.ID), swap(Bottle.ID) }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Tap the bottle you want in \(pump.name.lowercased()).").foregroundStyle(Color.quietInk)
                    ForEach(dispenser.bottles) { bottle in row(bottle) }
                    Button("New bottle", systemImage: "plus") { path.append(.new) }
                        .buttonStyle(BigButtonStyle(kind: .soft))
                    if dispenser.bottle(in: pump) != nil {
                        Button("Leave \(pump.name.lowercased()) empty") {
                            dispenser.load(nil, into: pump)
                            dismiss()
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                .padding(20)
            }
            .background(Color.ground)
            .foregroundStyle(Color.ink)
            .navigationTitle("Bottle in \(pump.name.lowercased())")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .new: BottleForm(bottle: Bottle(name: "")) { path = [.swap($0)] }
                case .edit(let id):
                    if let bottle = dispenser.bottle(id) { BottleForm(bottle: bottle) { _ in path = [] } }
                case .swap(let id):
                    if let bottle = dispenser.bottle(id) { SwapPage(pump: pump, bottle: bottle) { dismiss() } }
                }
            }
        }
        .tint(Color.ink)
        .interactiveDismissDisabled(dispenser.isRunning || !path.isEmpty)
    }

    private func row(_ bottle: Bottle) -> some View {
        let holder = dispenser.pump(holding: bottle.id)
        return HStack(spacing: 0) {
            Button { path.append(.swap(bottle.id)) } label: {
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 4).fill(bottle.color).frame(width: 12, height: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(bottle.name).font(.headline)
                        Text(bottle.detail).font(.subheadline).foregroundStyle(Color.quietInk)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer()
                    if let holder {
                        Text(holder == pump ? "In here now" : "In \(holder.name.lowercased())")
                            .font(.subheadline).foregroundStyle(Color.quietInk)
                    }
                }
                .contentShape(Rectangle())
            }
            .disabled(holder != nil)
            Button { path.append(.edit(bottle.id)) } label: {
                Image(systemName: "pencil").frame(width: 48, height: 48).contentShape(Rectangle())
            }
            .accessibilityLabel("Edit \(bottle.name)")
        }
        .buttonStyle(.plain)
        .padding(.leading, 14)
        .frame(minHeight: 64)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 14))
    }
}

/// The bottle's name, mineral and strength.
private struct BottleForm: View {
    @State var bottle: Bottle
    let saved: (Bottle.ID) -> Void
    @Environment(Dispenser.self) private var dispenser
    @Environment(\.dismiss) private var dismiss
    @FocusState private var typing: Bool

    var body: some View {
        Form {
            Section {
                Picker("Mineral", selection: salt) {
                    ForEach(Salt.allCases) { Text("\($0.name), \($0.formula)").tag(Salt?.some($0)) }
                    Text("Something else").tag(Salt?.none)
                }
                .pickerStyle(.navigationLink)
                LabeledContent("Name") {
                    TextField("Name", text: $bottle.name).multilineTextAlignment(.trailing).focused($typing)
                }
            } footer: {
                if bottle.salt?.canBeBottled == false {
                    Text("Gypsum barely dissolves, about 2 g per litre, so it does not work as a concentrate.")
                }
            }
            .listRowBackground(Color.card)
            Section {
                StrengthFields(bottle: $bottle, typing: $typing)
            } header: {
                Text("Strength").foregroundStyle(Color.quietInk)
            } footer: {
                Text("Optional, but needed to set doses from ppm. Changing it does not change the ml in your drinks.")
            }
            .listRowBackground(Color.card)
            if exists {
                Section {
                    Button("Delete bottle", role: .destructive) {
                        dispenser.deleteBottle(bottle.id)
                        dismiss()
                    }
                    .foregroundStyle(dispenser.canDelete(bottle.id) ? Color.warning : Color.quietInk)
                    .disabled(!dispenser.canDelete(bottle.id))
                } footer: {
                    if !dispenser.canDelete(bottle.id) {
                        Text("Take it out of the pump and out of every drink before deleting it.")
                    }
                }
                .listRowBackground(Color.card)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.ground)
        .foregroundStyle(Color.ink)
        .navigationTitle(exists ? "Edit bottle" : "New bottle")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save).disabled(name.isEmpty)
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { typing = false }
            }
        }
    }

    private var exists: Bool { dispenser.bottle(bottle.id) != nil }
    private var name: String { bottle.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Choosing a mineral fills in the name, unless the user has typed their own.
    private var salt: Binding<Salt?> {
        Binding(get: { bottle.salt }, set: { new in
            if name.isEmpty || name == bottle.salt?.bottleName { bottle.name = new?.bottleName ?? "" }
            bottle.salt = new
        })
    }

    private func save() {
        bottle.name = name
        bottle.gramsPerLitre = bottle.strength?.gramsPerLitre(of: bottle.salt)
        dispenser.save(bottle)
        saved(bottle.id)
    }
}

/// The ways to enter a strength. Whatever way is used, it comes down to grams per litre.
private struct StrengthFields: View {
    @Binding var bottle: Bottle
    let typing: FocusState<Bool>.Binding
    @State private var way: Way
    @State private var perLitre: Double?
    @State private var grams: Double?
    @State private var ml: Double?
    @State private var times: Double? = 100
    @State private var ppm: Double?
    /// Nil for ppm as CaCO₃.
    @State private var ion: Ion?

    private enum Way: Hashable { case perLitre, mixed, times }

    init(bottle: Binding<Bottle>, typing: FocusState<Bool>.Binding) {
        _bottle = bottle
        self.typing = typing
        var way = Way.perLitre
        switch bottle.wrappedValue.strength ?? bottle.wrappedValue.gramsPerLitre.map({ .gramsPerLitre($0) }) {
        case .gramsPerLitre(let value):
            _perLitre = State(initialValue: value)
        case .mixed(let grams, let ml):
            way = .mixed
            _grams = State(initialValue: grams)
            _ml = State(initialValue: ml)
        case .times(let times, let ppm, let ion):
            way = .times
            _times = State(initialValue: times)
            _ppm = State(initialValue: ppm)
            _ion = State(initialValue: ion)
        case .timesCaCO3(let times, let ppm):
            way = .times
            _times = State(initialValue: times)
            _ppm = State(initialValue: ppm)
        case nil: break
        }
        _way = State(initialValue: way)
    }

    var body: some View {
        Picker("Enter it as", selection: $way) {
            Text("Grams per litre").tag(Way.perLitre)
            Text("What I mixed").tag(Way.mixed)
            if bottle.salt != nil { Text("Times a level, as ×100").tag(Way.times) }
        }
        .onChange(of: entered, initial: true) { _, new in bottle.strength = new }
        .onChange(of: bottle.salt) { _, salt in
            if salt == nil, way == .times { way = .perLitre }
            if let salt, !levels(of: salt).contains(ion) { ion = levels(of: salt).first ?? nil }
        }
        .onAppear {
            if let salt = bottle.salt, !levels(of: salt).contains(ion) { ion = levels(of: salt).first ?? nil }
        }
        switch way {
        case .perLitre:
            field("Salt in each litre", "g", $perLitre)
        case .mixed:
            field("Salt weighed out", "g", $grams)
            field("Finished solution", "ml", $ml)
        case .times:
            field("Times stronger", "×", $times)
            field("Than water with", "ppm", $ppm)
            Picker("Counted as", selection: $ion) {
                ForEach(bottle.salt.map(levels) ?? [], id: \.self) { Text($0?.name ?? "CaCO₃").tag($0) }
            }
        }
        if way != .perLitre, let result = bottle.strength?.gramsPerLitre(of: bottle.salt) {
            LabeledContent("Strength", value: result.formatted(.number.precision(.fractionLength(0...1))) + " g per litre")
        }
    }

    private var entered: Strength? {
        switch way {
        case .perLitre: perLitre.map { .gramsPerLitre($0) }
        case .mixed: grams.flatMap { grams in ml.map { .mixed(grams: grams, ml: $0) } }
        case .times:
            times.flatMap { times in
                ppm.map { ppm in ion.map { .times(times, ppm: ppm, of: $0) } ?? .timesCaCO3(times, ppm: ppm) }
            }
        }
    }

    /// What "ppm" can be counted as for a salt. Nil is as CaCO₃.
    private func levels(of salt: Salt) -> [Ion?] {
        (salt.caCO3PerGram == nil ? [] : [nil]) + Ion.allCases.filter { salt.ppmPerGram[$0] != nil }
    }

    private func field(_ title: String, _ unit: String, _ value: Binding<Double?>) -> some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                TextField("0", value: value, format: .number.precision(.fractionLength(0...2)))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .focused(typing)
                    .accessibilityLabel(title)
                Text(unit)
            }
        }
    }
}

/// Rinse, swap, prime. The app switches to the new bottle at the swap, not before.
private struct SwapPage: View {
    let pump: Pump
    let bottle: Bottle
    let done: () -> Void
    @Environment(Dispenser.self) private var dispenser

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !isIn {
                    StepCard(title: "1. Rinse the tube") {
                        Text("Put the bottle end of \(pump.name.lowercased())'s tube in a glass of clean water and the other end in an empty cup. Run the pump until only water comes out.")
                        PumpUntilStopped(pump: pump)
                        Text("Leftovers can react with the new mineral. Calcium forms solids with sulfate and with bicarbonate.")
                            .font(.subheadline).foregroundStyle(Color.quietInk)
                    }
                    StepCard(title: "2. Put in \(bottle.name)") {
                        Text("Take the old bottle away and put \(bottle.name) in its place.")
                        Button("\(bottle.name) is in place") { dispenser.load(bottle.id, into: pump) }
                            .buttonStyle(BigButtonStyle())
                            .disabled(dispenser.isRunning)
                    }
                } else {
                    StepCard(title: "3. Prime the tube") { FillTubeStep(pump: pump) }
                    if dispenser.buttonsMayBeWrong {
                        Text("Don't press the buttons on Dosis until the phone has connected. They still have the old bottle's doses.")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Color.warning)
                    }
                    Text(dispenser.calibrations[pump] == nil
                        ? "\(pump.name) has not been calibrated yet. Do that before the first dose."
                        : "The calibration is kept, because it belongs to the pump and its tube. If you changed the tube too, calibrate again.")
                        .foregroundStyle(Color.quietInk)
                    Text("Turn \(bottle.name) on in each drink that should have it.")
                    Button("Done", action: done).buttonStyle(BigButtonStyle()).disabled(dispenser.isRunning)
                }
                if let help = dispenser.connectionHelp {
                    Text(help).font(.subheadline).foregroundStyle(Color.quietInk)
                }
            }
            .padding(20)
        }
        .background(Color.ground)
        .foregroundStyle(Color.ink)
        .navigationTitle("Change bottle")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(dispenser.isRunning || isIn)
        .onChange(of: dispenser.activity) { _, activity in
            if case .finished = activity { dispenser.dismiss() }
        }
    }

    private var isIn: Bool { dispenser.pump(holding: bottle.id) == pump }
}

struct StepCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.card, in: RoundedRectangle(cornerRadius: 18))
    }
}
