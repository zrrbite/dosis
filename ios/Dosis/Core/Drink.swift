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
    /// One for each pump, in pump order. A pump that is off keeps its dose for later.
    private(set) var portions: [Portion]

    init(name: String, pumps: Set<Pump>, ml: Double = 5) {
        self.name = name
        portions = Pump.allCases.map { Portion(pump: $0, ml: ml, isOn: pumps.contains($0)) }
    }

    func ml(of pump: Pump) -> Double { portions[pump.rawValue].ml }
    func uses(_ pump: Pump) -> Bool { portions[pump.rawValue].isOn }

    mutating func setMl(_ ml: Double, of pump: Pump) { portions[pump.rawValue].ml = Dose.clamped(ml) }
    mutating func setUses(_ pump: Pump, _ isOn: Bool) { portions[pump.rawValue].isOn = isOn }

    var pumps: [Pump] { portions.filter(\.isOn).map(\.pump) }
    var totalMl: Double { portions.filter(\.isOn).reduce(0) { $0 + $1.ml } }

    static let examples = [
        Drink(name: "Coffee", pumps: [.magnesium, .bicarbonate]),
        Drink(name: "Beer", pumps: Set(Pump.allCases)),
    ]
}
