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
                if bottle.salt == .calciumSulfate {
                    Text("Gypsum barely dissolves, about 2 g per litre, so it does not work as a concentrate.")
                }
            }
            .listRowBackground(Color.card)
            Section {
                LabeledContent("Strength") {
                    HStack(spacing: 4) {
                        TextField("0", value: $bottle.gramsPerLitre, format: .number.precision(.fractionLength(0...2)))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .focused($typing)
                            .accessibilityLabel("Strength in grams per litre")
                        Text("g per litre")
                    }
                }
            } footer: {
                Text("Optional. The grams of mineral in each litre of solution. Changing it does not change the ml in your drinks.")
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
        if let strength = bottle.gramsPerLitre, !(strength > 0) { bottle.gramsPerLitre = nil }
        dispenser.save(bottle)
        saved(bottle.id)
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
