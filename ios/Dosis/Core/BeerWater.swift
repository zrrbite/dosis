import Foundation

/// The six levels a brewing water calculator works with, in the order Brewer's Friend lists them.
enum Ion: String, CaseIterable, Codable, Identifiable {
    case calcium, magnesium, sulfate, sodium, chloride, bicarbonate

    var id: String { rawValue }
    var name: String { rawValue.capitalized }

    var symbol: String {
        switch self {
        case .calcium: "Ca"
        case .magnesium: "Mg"
        case .sulfate: "SO₄"
        case .sodium: "Na"
        case .chloride: "Cl"
        case .bicarbonate: "HCO₃"
        }
    }

    /// Molar mass in g/mol.
    var molarMass: Double {
        switch self {
        case .calcium: 40.078
        case .magnesium: 24.305
        case .sulfate: 96.06
        case .sodium: 22.990
        case .chloride: 35.453
        case .bicarbonate: 61.017
        }
    }
}

extension Pump {
    /// Every mineral adds two ions, and no two minerals share one.
    var ions: [Ion] {
        switch self {
        case .magnesium: [.magnesium, .sulfate]
        case .calcium: [.calcium, .chloride]
        case .bicarbonate: [.sodium, .bicarbonate]
        }
    }
}

/// What the three bottles hold.
struct Bottles: Codable, Equatable {
    /// Grams of the salt as weighed, in each litre of finished solution. Missing until entered.
    var gramsPerLiter: [Pump: Double] = [:]
    /// CaCl₂·2H₂O rather than water-free CaCl₂.
    var calciumIsDihydrate = true

    /// How many mg of each ion one gram of the salt gives.
    func milligramsPerGram(_ ion: Ion, from pump: Pump) -> Double {
        guard pump.ions.contains(ion) else { return 0 }
        let saltMass = switch pump {
        case .magnesium: 246.47
        case .calcium: calciumIsDihydrate ? 147.01 : 110.98
        case .bicarbonate: 84.007
        }
        return 1000 * ion.molarMass * (ion == .chloride ? 2 : 1) / saltMass
    }
}

/// Works out doses from levels in ppm (mg/L), as a brewing water calculator does.
struct WaterPlan: Codable, Equatable {
    /// What the water holds before anything is added. Missing means 0.
    var source: [Ion: Double] = [:]
    /// The share of the water that is distilled or reverse osmosis water, in percent.
    var dilution = 0.0
    /// The levels wanted. Missing means it doesn't matter.
    var target: [Ion: Double] = [:]
    /// For a mineral whose two ions want different doses: the one to meet.
    /// Missing means the lower dose, so neither goes over.
    var meets: [Pump: Ion] = [:]

    struct Result: Equatable {
        var ml: [Pump: Double] = [:]
        /// The levels in the finished water, with the volume of the doses counted.
        var levels: [Ion: Double] = [:]
        /// Minerals that are needed, but whose bottle strength is missing.
        var missingStrength: [Pump] = []
        /// True when the bottles are too weak to reach the target in a sensible volume.
        var isTooWeak = false

        var isUsable: Bool { missingStrength.isEmpty && !isTooWeak && !ml.isEmpty }
    }

    /// More than this many ml for each ml of water counts as too weak a bottle.
    private static let mostDosePerWater = 0.1

    func level(ofSource ion: Ion) -> Double {
        max(0, source[ion] ?? 0) * (1 - min(max(dilution, 0), 100) / 100)
    }

    func result(waterMl: Double, bottles: Bottles) -> Result {
        var result = Result()
        /// Grams of salt for each litre of starting water.
        var grams: [Pump: Double] = [:]
        // The doses add water of their own, which calls for slightly more. This settles quickly.
        var growth = 1.0
        for _ in 0..<60 {
            grams = [:]
            var added = 0.0
            for pump in Pump.allCases {
                let need = gramsPerLiter(of: pump, growth: growth, bottles: bottles)
                guard need > 1e-9 else { continue }
                grams[pump] = need
                if let strength = bottles.gramsPerLiter[pump], strength > 0 { added += need / strength }
            }
            guard added <= Self.mostDosePerWater else {
                result.isTooWeak = true
                break
            }
            growth = 1 + added
        }
        result.missingStrength = Pump.allCases.filter { grams[$0] != nil && (bottles.gramsPerLiter[$0] ?? 0) <= 0 }
        if !result.isTooWeak {
            for (pump, need) in grams {
                if let strength = bottles.gramsPerLiter[pump], strength > 0 { result.ml[pump] = need / strength * waterMl }
            }
        }
        for ion in Ion.allCases {
            let added = result.isTooWeak ? 0 : grams.reduce(0) { $0 + $1.value * bottles.milligramsPerGram(ion, from: $1.key) }
            result.levels[ion] = (level(ofSource: ion) + added) / (result.isTooWeak ? 1 : growth)
        }
        return result
    }

    private func gramsPerLiter(of pump: Pump, growth: Double, bottles: Bottles) -> Double {
        var needs: [Ion: Double] = [:]
        for ion in pump.ions {
            guard let target = target[ion] else { continue }
            needs[ion] = max(0, (target * growth - level(ofSource: ion)) / bottles.milligramsPerGram(ion, from: pump))
        }
        if let ion = meets[pump], let need = needs[ion] { return need }
        return needs.values.min() ?? 0
    }

    /// Target profiles listed by https://www.brewersfriend.com/water-chemistry/
    static let profiles: [(name: String, target: [Ion: Double])] = [
        profile("Default brewing levels", 75, 15, 75, 10, 50, 125),
        profile("Balanced", 80, 5, 80, 25, 75, 100),
        profile("Light coloured and malty", 60, 5, 55, 10, 95, 0),
        profile("Light coloured and hoppy", 75, 5, 150, 10, 50, 0),
        profile("Dublin, dry stout", 110, 4, 53, 12, 19, 280),
        profile("London, porter and dark ales", 100, 5, 50, 35, 60, 265),
        profile("Munich, dark lager", 82, 20, 16, 4, 2, 320),
        profile("Pilsen, light lager", 7, 3, 5, 2, 5, 25),
    ]

    private static func profile(_ name: String, _ levels: Double...) -> (name: String, target: [Ion: Double]) {
        (name, Dictionary(uniqueKeysWithValues: zip(Ion.allCases, levels)))
    }
}
