import Foundation

extension Ion {
    /// g/mol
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

    /// The charge, which gives the hardness or alkalinity. Nil for ions that count towards neither.
    fileprivate var caCO3Charge: Double? {
        switch self {
        case .calcium, .magnesium: 2
        case .bicarbonate: 1
        case .sulfate, .sodium, .chloride: nil
        }
    }
}

extension Salt {
    /// g/mol, with the water of crystallisation that belongs to the salt.
    var molarMass: Double {
        switch self {
        case .magnesiumSulfate: 246.47
        case .calciumChloride: 147.01
        case .calciumChlorideAnhydrous: 110.98
        case .sodiumBicarbonate: 84.007
        case .calciumSulfate: 172.17
        case .sodiumChloride: 58.443
        case .magnesiumChloride: 203.30
        case .potassiumBicarbonate: 100.115
        }
    }

    /// How many of each ion one unit of the salt gives. Potassium is left out, because brewing
    /// water calculators don't count it.
    private var ionCounts: [Ion: Double] {
        switch self {
        case .magnesiumSulfate: [.magnesium: 1, .sulfate: 1]
        case .calciumChloride, .calciumChlorideAnhydrous: [.calcium: 1, .chloride: 2]
        case .sodiumBicarbonate: [.sodium: 1, .bicarbonate: 1]
        case .calciumSulfate: [.calcium: 1, .sulfate: 1]
        case .sodiumChloride: [.sodium: 1, .chloride: 1]
        case .magnesiumChloride: [.magnesium: 1, .chloride: 2]
        case .potassiumBicarbonate: [.bicarbonate: 1]
        }
    }

    /// What one gram in one litre of water adds, in ppm.
    var ppmPerGram: [Ion: Double] {
        ionCounts.reduce(into: [:]) { $0[$1.key] = 1000 * $1.value * $1.key.molarMass / molarMass }
    }

    /// What one gram in one litre adds in ppm as CaCO₃: hardness from calcium or magnesium,
    /// alkalinity from bicarbonate. Nil for table salt, which adds neither.
    var caCO3PerGram: Double? {
        let charge = ionCounts.reduce(0) { $0 + $1.value * ($1.key.caCO3Charge ?? 0) }
        return charge > 0 ? 1000 * charge * 100.09 / 2 / molarMass : nil
    }
}

/// The ways to say how strong a bottle is. All of them come down to grams of salt per litre.
enum Strength: Codable, Equatable {
    case gramsPerLitre(Double)
    /// Salt weighed out, and how much finished solution it became.
    case mixed(grams: Double, ml: Double)
    /// "×100" of water with this much of one of the salt's ions, in ppm.
    case times(Double, ppm: Double, of: Ion)
    /// "×100" of water with this hardness or alkalinity, in ppm as CaCO₃.
    case timesCaCO3(Double, ppm: Double)

    /// Nil when the numbers are missing or don't fit the salt.
    func gramsPerLitre(of salt: Salt?) -> Double? {
        let grams: Double? = switch self {
        case .gramsPerLitre(let grams): grams
        case .mixed(let grams, let ml): ml > 0 ? grams / ml * 1000 : nil
        case .times(let times, let ppm, let ion): salt?.ppmPerGram[ion].map { times * ppm / $0 }
        case .timesCaCO3(let times, let ppm): salt?.caCO3PerGram.map { times * ppm / $0 }
        }
        guard let grams, grams.isFinite, grams > 0 else { return nil }
        return grams
    }
}
