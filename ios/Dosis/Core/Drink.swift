import Foundation

/// Which bottles go into a drink, and how much of each.
struct Drink: Codable, Equatable, Identifiable {
    struct Portion: Codable, Equatable {
        var bottle: Bottle.ID
        var ml: Double
        var isOn: Bool
    }

    var id = UUID()
    var name: String
    /// The doses are for this much water.
    private(set) var recipeWaterMl = 1000.0
    /// How much water there is to treat now.
    private(set) var waterMl = 1000.0
    /// A bottle that is off keeps its dose for later.
    private(set) var portions: [Portion]

    init(name: String, bottles: [Bottle.ID]) {
        self.name = name
        portions = bottles.map { Portion(bottle: $0, ml: Dose.standard, isOn: true) }
    }

    /// The dose in the recipe, for `recipeWaterMl` of water.
    func ml(of bottle: Bottle.ID) -> Double { portion(bottle)?.ml ?? Dose.standard }
    /// The dose for the water there is now.
    func scaledMl(of bottle: Bottle.ID) -> Double { ml(of: bottle) * waterMl / recipeWaterMl }
    func uses(_ bottle: Bottle.ID) -> Bool { portion(bottle)?.isOn ?? false }

    mutating func setMl(_ ml: Double, of bottle: Bottle.ID) { portions[index(bottle)].ml = Dose.clamped(ml) }
    mutating func setRecipeWaterMl(_ ml: Double) { recipeWaterMl = Water.clamped(ml) }
    mutating func setWaterMl(_ ml: Double) { waterMl = Water.clamped(ml) }
    mutating func setUses(_ bottle: Bottle.ID, _ isOn: Bool) { portions[index(bottle)].isOn = isOn }

    var bottles: [Bottle.ID] { portions.filter(\.isOn).map(\.bottle) }
    var totalMl: Double { bottles.reduce(0) { $0 + scaledMl(of: $1) } }

    static let examples = [
        Drink(name: "Coffee", bottles: [Bottle.magnesium.id, Bottle.bicarbonate.id]),
        Drink(name: "Beer", bottles: Bottle.originals.map(\.id)),
    ]

    private func portion(_ bottle: Bottle.ID) -> Portion? { portions.first { $0.bottle == bottle } }

    private mutating func index(_ bottle: Bottle.ID) -> Int {
        if let index = portions.firstIndex(where: { $0.bottle == bottle }) { return index }
        portions.append(Portion(bottle: bottle, ml: Dose.standard, isOn: false))
        return portions.count - 1
    }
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

extension Drink.Portion {
    private enum OldKeys: String, CodingKey { case pump }

    /// Drinks saved before bottles could be changed name a pump. Each pump had a fixed mineral then.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if let bottle = try values.decodeIfPresent(Bottle.ID.self, forKey: .bottle) {
            self.bottle = bottle
        } else {
            let pump = try decoder.container(keyedBy: OldKeys.self).decode(Pump.self, forKey: .pump)
            bottle = Bottle.originals[pump.rawValue].id
        }
        ml = try values.decode(Double.self, forKey: .ml)
        isOn = try values.decode(Bool.self, forKey: .isOn)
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
