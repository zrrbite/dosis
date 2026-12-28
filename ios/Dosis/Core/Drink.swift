import Foundation

/// Which minerals go into a drink, and how much of each.
struct Drink: Codable, Equatable, Identifiable {
    struct Portion: Codable, Equatable {
        var pump: Pump
        var ml: Double
        var isOn: Bool
    }

    var id = UUID()
    var name: String
    /// The doses are for this much water.
    private(set) var recipeWaterMl = 1000.0
    /// How much water there is to treat now.
    private(set) var waterMl = 1000.0
    /// One for each pump, in pump order. A pump that is off keeps its dose for later.
    private(set) var portions: [Portion]

    init(name: String, pumps: Set<Pump>, ml: Double = 5) {
        self.name = name
        portions = Pump.allCases.map { Portion(pump: $0, ml: ml, isOn: pumps.contains($0)) }
    }

    /// The dose in the recipe, for `recipeWaterMl` of water.
    func ml(of pump: Pump) -> Double { portions[pump.rawValue].ml }
    /// The dose for the water there is now.
    func scaledMl(of pump: Pump) -> Double { ml(of: pump) * waterMl / recipeWaterMl }
    func uses(_ pump: Pump) -> Bool { portions[pump.rawValue].isOn }

    mutating func setMl(_ ml: Double, of pump: Pump) { portions[pump.rawValue].ml = Dose.clamped(ml) }
    mutating func setRecipeWaterMl(_ ml: Double) { recipeWaterMl = Water.clamped(ml) }
    mutating func setWaterMl(_ ml: Double) { waterMl = Water.clamped(ml) }
    mutating func setUses(_ pump: Pump, _ isOn: Bool) { portions[pump.rawValue].isOn = isOn }

    var pumps: [Pump] { portions.filter(\.isOn).map(\.pump) }
    var totalMl: Double { pumps.reduce(0) { $0 + scaledMl(of: $1) } }

    static let examples = [
        Drink(name: "Coffee", pumps: [.magnesium, .bicarbonate]),
        Drink(name: "Beer", pumps: Set(Pump.allCases)),
    ]
}

extension Drink {
    /// Drinks saved before there were water amounts have none, and count as 1 litre.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        portions = try values.decode([Portion].self, forKey: .portions)
        recipeWaterMl = try values.decodeIfPresent(Double.self, forKey: .recipeWaterMl) ?? 1000
        waterMl = try values.decodeIfPresent(Double.self, forKey: .waterMl) ?? 1000
    }
}

enum Water {
    static let range = 100.0...100_000.0
    static let step = 100.0

    /// Rounded to 1 ml and kept in range.
    static func clamped(_ ml: Double) -> Double {
        guard ml.isFinite else { return range.lowerBound }
        return min(max(ml.rounded(), range.lowerBound), range.upperBound)
    }
}
