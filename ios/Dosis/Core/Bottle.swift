import Foundation

enum Salt: String, Codable, CaseIterable, Identifiable {
    case magnesiumSulfate, calciumChloride, sodiumBicarbonate, calciumSulfate, sodiumChloride, magnesiumChloride, potassiumBicarbonate

    /// Those that dissolve well enough for a bottle of concentrate. Gypsum stops at about 2 g per litre.
    static let concentrates = allCases.filter { $0 != .calciumSulfate }

    var id: Self { self }

    var name: String {
        switch self {
        case .magnesiumSulfate: "Magnesium sulfate"
        case .calciumChloride: "Calcium chloride"
        case .sodiumBicarbonate: "Sodium bicarbonate"
        case .calciumSulfate: "Calcium sulfate"
        case .sodiumChloride: "Sodium chloride"
        case .magnesiumChloride: "Magnesium chloride"
        case .potassiumBicarbonate: "Potassium bicarbonate"
        }
    }

    var formula: String {
        switch self {
        case .magnesiumSulfate: "MgSO₄·7H₂O"
        case .calciumChloride: "CaCl₂·2H₂O"
        case .sodiumBicarbonate: "NaHCO₃"
        case .calciumSulfate: "CaSO₄·2H₂O"
        case .sodiumChloride: "NaCl"
        case .magnesiumChloride: "MgCl₂·6H₂O"
        case .potassiumBicarbonate: "KHCO₃"
        }
    }

    /// What a new bottle of it is called, until the user types something else.
    var bottleName: String {
        switch self {
        case .magnesiumSulfate: "Magnesium"
        case .calciumChloride: "Calcium"
        case .sodiumBicarbonate: "Bicarbonate"
        case .calciumSulfate: "Gypsum"
        case .sodiumChloride: "Salt"
        case .magnesiumChloride, .potassiumBicarbonate: name
        }
    }
}

/// A bottle of concentrate. A pump holds one at a time, and drinks ask for bottles, not pumps.
struct Bottle: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    /// Nil for a mineral that is not in the list.
    var salt: Salt?
    /// Nil until the user enters it.
    var gramsPerLitre: Double?
    /// How the user entered the strength. `gramsPerLitre` is worked out from it.
    var strength: Strength?

    /// The three that every pump held before bottles could be changed. The IDs are fixed, so
    /// drinks saved then still find them.
    static let magnesium = Bottle(id: UUID(uuidString: "D0515000-0000-4000-8000-000000000001")!, name: "Magnesium", salt: .magnesiumSulfate)
    static let calcium = Bottle(id: UUID(uuidString: "D0515000-0000-4000-8000-000000000002")!, name: "Calcium", salt: .calciumChloride)
    static let bicarbonate = Bottle(id: UUID(uuidString: "D0515000-0000-4000-8000-000000000003")!, name: "Bicarbonate", salt: .sodiumBicarbonate)

    static let originals = [magnesium, calcium, bicarbonate]
}
