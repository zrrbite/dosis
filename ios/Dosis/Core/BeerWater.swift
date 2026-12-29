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
}

extension Salt {
    /// Gypsum dissolves so poorly, about 2 g/L, that it can't be made into a concentrate.
    var canBeBottled: Bool { Self.concentrates.contains(self) }
}

/// Works out doses from levels in ppm (mg/L), as a brewing water calculator does.
struct WaterPlan: Codable, Equatable {
    /// What the water holds before anything is added. Missing means 0.
    var source: [Ion: Double] = [:]
    /// The share of the water that is distilled or reverse osmosis water, in percent.
    var dilution = 0.0
    /// The levels wanted. Missing means it doesn't matter.
    var target: [Ion: Double] = [:]
    /// Gets closer to the target as a whole by letting some levels go over it.
    var mayGoOver = false
    /// Gypsum is weighed in by hand, because no bottle can hold it.
    var usesGypsum = false
    /// The gypsum weighed in, for all the water. Missing means the amount that suits the target best.
    var ownGypsumGrams: Double?
    /// Bottles this drink must not use, even if they would help. Nil until the user has seen the choice.
    var leftOut: Set<UUID>?

    /// A bottle that can be dosed.
    struct Stock: Equatable {
        var id: UUID
        var salt: Salt
        var gramsPerLiter: Double
    }

    struct Result: Equatable {
        /// For each bottle that is needed.
        var ml: [UUID: Double] = [:]
        var gypsumGrams = 0.0
        /// The levels in the finished water, with the volume of the doses counted.
        var levels: [Ion: Double] = [:]
        /// True when the bottles are too weak to reach the target in a sensible volume.
        var isTooWeak = false
    }

    /// More ml than this for each ml of water counts as too weak a bottle.
    private static let mostDosePerWater = 0.1

    func level(ofSource ion: Ion) -> Double {
        max(0, source[ion] ?? 0) * (1 - min(max(dilution, 0), 100) / 100)
    }

    /// The same plan with a chosen amount of gypsum counted as part of the water, so that the
    /// minerals from the bottles make room for it.
    func countingOwnGypsum(waterMl: Double) -> WaterPlan {
        guard usesGypsum, let grams = ownGypsumGrams, waterMl > 0 else { return self }
        var plan = self
        for ion in Ion.allCases {
            plan.source[ion] = level(ofSource: ion) + (Salt.calciumSulfate.ppmPerGram[ion] ?? 0) * max(0, grams) / waterMl * 1000
        }
        plan.dilution = 0
        plan.usesGypsum = false
        plan.ownGypsumGrams = nil
        return plan
    }

    func result(waterMl: Double, bottles: [Stock]) -> Result {
        if usesGypsum, let grams = ownGypsumGrams {
            var result = countingOwnGypsum(waterMl: waterMl).result(waterMl: waterMl, bottles: bottles)
            result.gypsumGrams = max(0, grams)
            return result
        }
        let bottles = bottles.filter { $0.gramsPerLiter > 0 && $0.salt.canBeBottled }
        let salts = bottles.map(\.salt) + (usesGypsum ? [.calciumSulfate] : [])
        var result = Result()
        var grams: [Double] = []
        // The doses add water of their own, which calls for slightly more salt. This settles quickly.
        var growth = 1.0
        for _ in 0..<20 {
            grams = fit(salts, growth: growth)
            let added = zip(grams, bottles).reduce(0) { $0 + $1.0 / $1.1.gramsPerLiter }
            guard added <= Self.mostDosePerWater else {
                result.isTooWeak = true
                break
            }
            let settled = abs(1 + added - growth) < 1e-9
            growth = 1 + added
            if settled { break }
        }
        if result.isTooWeak {
            grams = salts.map { _ in 0 }
            growth = 1
        }
        for (need, bottle) in zip(grams, bottles) where need > 0 {
            result.ml[bottle.id] = need / bottle.gramsPerLiter * waterMl
        }
        if usesGypsum, let need = grams.last { result.gypsumGrams = need * waterMl / 1000 }
        result.levels = levels(salts, grams).mapValues { $0 / growth }
        return result
    }

    /// What makes a dose under the least one run can give big enough: more water, or a weaker bottle.
    static func fixes(forTooSmall ml: Double, waterMl: Double, gramsPerLiter: Double) -> (leastWaterMl: Double, mostGramsPerLiter: Double)? {
        guard ml > 0, ml < Dose.range.lowerBound else { return nil }
        let short = Dose.range.lowerBound / ml
        return ((waterMl * short / 100).rounded(.up) * 100, gramsPerLiter / short)
    }

    // MARK: Which minerals to load

    /// The minerals a suggestion picks from. Potassium bicarbonate is left out, since its potassium isn't counted.
    static let suggestable: [Salt] = [.magnesiumSulfate, .calciumChloride, .sodiumBicarbonate, .sodiumChloride, .magnesiumChloride]

    /// How far the finished water is from the target: every difference in ppm added together.
    func miss(with salts: [Salt]) -> Double {
        let used = salts + (usesGypsum && !salts.contains(.calciumSulfate) ? [.calciumSulfate] : [])
        let levels = levels(used, fit(used, growth: 1))
        return target.reduce(0) { $0 + abs((levels[$1.key] ?? 0) - $1.value) }
    }

    /// The minerals, at most three, that get closest to the target. More minerals are only
    /// suggested when they get at least 2 ppm closer than fewer do.
    func bestThree() -> [Salt] {
        var best: (salts: [Salt], miss: Double) = ([], miss(with: []))
        for count in 1...3 {
            for salts in Self.choices(of: count, from: Self.suggestable[...]) {
                let miss = miss(with: salts)
                if miss < best.miss - 2 { best = (salts, miss) }
            }
        }
        return best.salts
    }

    private static func choices(of count: Int, from salts: ArraySlice<Salt>) -> [[Salt]] {
        guard count > 0 else { return [[]] }
        return salts.indices.flatMap { index in
            choices(of: count - 1, from: salts[(index + 1)...]).map { [salts[index]] + $0 }
        }
    }

    // MARK: The fit

    /// `growth` is how much the volume grows. The levels are for each litre of starting water.
    private func levels(_ salts: [Salt], _ grams: [Double]) -> [Ion: Double] {
        Dictionary(uniqueKeysWithValues: Ion.allCases.map { ion in
            (ion, zip(salts, grams).reduce(level(ofSource: ion)) { $0 + ($1.0.ppmPerGram[ion] ?? 0) * $1.1 })
        })
    }

    /// Grams of each salt per litre of starting water that give the least sum of squared differences.
    ///
    /// No salt can be negative and, unless `mayGoOver`, no level may pass its target. The best answer
    /// lies where some of these limits are met exactly. There are few enough of them to try every
    /// combination and keep the best answer that respects them all.
    private func fit(_ salts: [Salt], growth: Double) -> [Double] {
        let count = salts.count
        let wanted = Ion.allCases.compactMap { ion in
            target[ion].map { (rates: salts.map { $0.ppmPerGram[ion] ?? 0 }, room: $0 * growth - level(ofSource: ion)) }
        }
        guard count > 0, !wanted.isEmpty else { return salts.map { _ in 0 } }

        // Limits have the form Σ rates × grams ≤ room.
        var limits = (0..<count).map { index in (rates: (0..<count).map { $0 == index ? -1.0 : 0 }, room: 0.0) }
        if !mayGoOver {
            limits += wanted.filter { $0.rates.contains { $0 > 0 } }.map { (rates: $0.rates, room: max(0, $0.room)) }
        }
        var square = [[Double]](repeating: [Double](repeating: 0, count: count), count: count)
        var pull = [Double](repeating: 0, count: count)
        for ion in wanted {
            for row in 0..<count {
                pull[row] += ion.rates[row] * ion.room
                for column in 0..<count { square[row][column] += ion.rates[row] * ion.rates[column] }
            }
        }
        // Keeps out salts that do nothing for the target, and settles ties.
        for row in 0..<count { square[row][row] += 1e-3 }

        func cost(_ grams: [Double]) -> Double {
            wanted.reduce(0) { sum, ion in
                let miss = zip(ion.rates, grams).reduce(-ion.room) { $0 + $1.0 * $1.1 }
                return sum + miss * miss
            } + grams.reduce(0) { $0 + 1e-3 * $1 * $1 }
        }

        var best = [Double](repeating: 0, count: count)
        var bestCost = cost(best)
        func tryLimits(from start: Int, _ active: [Int]) {
            let size = count + active.count
            var matrix = [[Double]](repeating: [Double](repeating: 0, count: size + 1), count: size)
            for row in 0..<count {
                for column in 0..<count { matrix[row][column] = square[row][column] }
                matrix[row][size] = pull[row]
            }
            for (offset, limit) in active.enumerated() {
                for column in 0..<count {
                    matrix[count + offset][column] = limits[limit].rates[column]
                    matrix[column][count + offset] = limits[limit].rates[column]
                }
                matrix[count + offset][size] = limits[limit].room
            }
            if let answer = Self.solve(matrix) {
                let grams = Array(answer.prefix(count))
                let fits = limits.allSatisfy { limit in
                    zip(limit.rates, grams).reduce(0) { $0 + $1.0 * $1.1 } <= limit.room + 1e-6
                }
                if fits, case let new = cost(grams), new < bestCost - 1e-9 {
                    best = grams.map { max(0, $0) }
                    bestCost = new
                }
            }
            guard active.count < count else { return }
            for next in limits.indices where next >= start { tryLimits(from: next + 1, active + [next]) }
        }
        tryLimits(from: 0, [])
        // Less than 1 mg per litre changes no level by a whole ppm, and is no dose at all.
        return best.map { $0 < 1e-3 ? 0 : $0 }
    }

    /// Gauss-Jordan elimination. Nil when there is no single answer.
    private static func solve(_ rows: [[Double]]) -> [Double]? {
        var rows = rows
        let size = rows.count
        for column in 0..<size {
            guard let pivot = (column..<size).max(by: { abs(rows[$0][column]) < abs(rows[$1][column]) }),
                  abs(rows[pivot][column]) > 1e-9 else { return nil }
            rows.swapAt(column, pivot)
            for row in 0..<size where row != column {
                let factor = rows[row][column] / rows[column][column]
                guard factor != 0 else { continue }
                for index in column...size { rows[row][index] -= factor * rows[column][index] }
            }
        }
        return (0..<size).map { rows[$0][size] / rows[$0][$0] }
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
