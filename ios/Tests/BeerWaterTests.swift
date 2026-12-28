import XCTest
@testable import DosisCore

final class BeerWaterTests: XCTestCase {
    private func stock(_ salt: Salt, _ gramsPerLiter: Double = 1000) -> WaterPlan.Stock {
        WaterPlan.Stock(id: UUID(), salt: salt, gramsPerLiter: gramsPerLiter)
    }

    /// Entered in https://www.brewersfriend.com/water-chemistry/ on 2026-12-28: 20 L of tap water
    /// with 4 g MgSO4.7H2O, 5 g CaCl2.2H2O and 2 g NaHCO3 gave these levels.
    func testAgreesWithBrewersFriend() throws {
        let source: [Ion: Double] = [.calcium: 40, .magnesium: 5, .sulfate: 20, .sodium: 15, .chloride: 25, .bicarbonate: 120]
        // At 1000 g/L, ml are grams and add almost no volume.
        let bottles = [stock(.magnesiumSulfate), stock(.calciumChloride), stock(.sodiumBicarbonate)]
        for (dilution, theirs) in [(0.0, [108.0, 25, 98, 43, 145, 192]), (50, [88, 23, 88, 36, 133, 132])] {
            let plan = WaterPlan(source: source, dilution: dilution,
                                 target: [.sulfate: theirs[2], .calcium: theirs[0], .bicarbonate: theirs[5]])
            let result = plan.result(waterMl: 20_000, bottles: bottles)
            for (bottle, grams) in zip(bottles, [4.0, 5, 2]) {
                XCTAssertEqual(try XCTUnwrap(result.ml[bottle.id]), grams, accuracy: 0.06)
            }
            for (ion, level) in zip(Ion.allCases, theirs) {
                XCTAssertEqual(try XCTUnwrap(result.levels[ion]), level, accuracy: 1.5, ion.name)
            }
        }
    }

    /// 10 g in 10 L, from the same calculator. Its sodium from baking soda, 284, is left out: the
    /// molar masses give 274.
    func testSaltsAddWhatBrewersFriendSays() throws {
        let theirs: [Salt: [Ion: Double]] = [
            .magnesiumSulfate: [.magnesium: 98, .sulfate: 390], .calciumChloride: [.calcium: 273, .chloride: 481],
            .sodiumBicarbonate: [.bicarbonate: 723], .calciumSulfate: [.calcium: 233, .sulfate: 558],
            .sodiumChloride: [.sodium: 394, .chloride: 606],
        ]
        for (salt, levels) in theirs {
            for (ion, level) in levels {
                XCTAssertEqual(try XCTUnwrap(salt.ppmPerGram[ion]), level, accuracy: 4, "\(salt) \(ion)")
            }
        }
    }

    /// Weak bottles add a lot of water, which must not weaken the result.
    func testCountsTheVolumeOfTheDoses() throws {
        let mg = stock(.magnesiumSulfate, 25), ca = stock(.calciumChloride, 15)
        let result = WaterPlan(target: [.magnesium: 20, .calcium: 60]).result(waterMl: 1000, bottles: [mg, ca])
        let mgMl = try XCTUnwrap(result.ml[mg.id]), caMl = try XCTUnwrap(result.ml[ca.id])
        XCTAssertEqual(mgMl * 25 * 0.0986 / (1000 + mgMl + caMl) * 1000, 20, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(result.levels[.calcium]), 60, accuracy: 0.01)
    }

    func testStopsAtTheFirstTargetUnlessItMayGoOver() throws {
        var plan = WaterPlan(target: [.magnesium: 5, .sulfate: 150])
        let bottles = [stock(.magnesiumSulfate)]
        var levels = plan.result(waterMl: 1000, bottles: bottles).levels
        XCTAssertEqual(try XCTUnwrap(levels[.magnesium]), 5, accuracy: 0.01)
        plan.mayGoOver = true
        levels = plan.result(waterMl: 1000, bottles: bottles).levels
        XCTAssertGreaterThan(try XCTUnwrap(levels[.sulfate]), 135)
        XCTAssertGreaterThan(try XCTUnwrap(levels[.magnesium]), 30)
    }

    /// Salts that share an ion have to split it. 2 g gypsum and 1 g calcium chloride give this target.
    func testSolvesSaltsThatShareAnIon() throws {
        let cl = stock(.calciumChloride), na = stock(.sodiumChloride)
        let plan = WaterPlan(target: [.calcium: 2 * 232.8 + 272.6, .sulfate: 2 * 557.9, .chloride: 482.3 + 303.3, .sodium: 196.7],
                             usesGypsum: true)
        let result = plan.result(waterMl: 1000, bottles: [cl, na])
        XCTAssertEqual(result.gypsumGrams, 2, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(result.ml[cl.id]), 1, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(result.ml[na.id]), 0.5, accuracy: 0.01)
    }

    func testMakesRoomForOwnGypsum() throws {
        let ca = stock(.calciumChloride)
        // 4 g in 20 L adds 46.6 ppm calcium and 111.6 ppm sulfate.
        let plan = WaterPlan(source: [.calcium: 20], dilution: 50, target: [.calcium: 100], usesGypsum: true, ownGypsumGrams: 4)
        let result = plan.result(waterMl: 20_000, bottles: [ca])
        XCTAssertEqual(result.gypsumGrams, 4)
        XCTAssertEqual(try XCTUnwrap(result.levels[.calcium]), 100, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(result.levels[.sulfate]), 111.6, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(result.ml[ca.id]), (100 - 10 - 46.55) / 272.6 * 20, accuracy: 0.02)
    }

    /// Compared with a plain search over a grid.
    func testFindsTheBestFit() throws {
        let salts: [Salt] = [.magnesiumSulfate, .calciumChloride, .sodiumChloride]
        for mayGoOver in [false, true] {
            for profile in WaterPlan.profiles {
                let source: [Ion: Double] = [.calcium: 20, .sodium: 5, .chloride: 10]
                let plan = WaterPlan(source: source, target: profile.target, mayGoOver: mayGoOver)
                func cost(_ levels: [Ion: Double]) -> Double {
                    profile.target.reduce(0) { $0 + pow(levels[$1.key]! - $1.value, 2) }
                }
                let found = plan.result(waterMl: 1000, bottles: salts.map { stock($0, 1e9) }).levels
                var best = Double.infinity
                for a in 0..<25 { for b in 0..<25 { for c in 0..<25 {
                    var levels = Dictionary(uniqueKeysWithValues: Ion.allCases.map { ($0, source[$0] ?? 0) })
                    for (salt, step) in zip(salts, [a, b, c]) {
                        for (ion, rate) in salt.ppmPerGram { levels[ion]! += rate * Double(step) * 0.02 }
                    }
                    if !mayGoOver, levels.contains(where: { $0.value > max(profile.target[$0.key]!, source[$0.key] ?? 0) }) { continue }
                    best = min(best, cost(levels))
                } } }
                XCTAssertLessThanOrEqual(cost(found), best + 0.01, "\(profile.name) \(mayGoOver)")
                if !mayGoOver {
                    for ion in Ion.allCases {
                        XCTAssertLessThanOrEqual(found[ion]!, max(profile.target[ion]!, source[ion] ?? 0) + 0.01)
                    }
                }
            }
        }
    }

    func testUnusableBottles() {
        let plan = WaterPlan(target: [.calcium: 75])
        XCTAssertTrue(plan.result(waterMl: 1000, bottles: []).ml.isEmpty)
        XCTAssertTrue(plan.result(waterMl: 1000, bottles: [stock(.calciumSulfate)]).ml.isEmpty)
        XCTAssertTrue(plan.result(waterMl: 1000, bottles: [stock(.calciumChloride, 1)]).isTooWeak)
        // Water that already has enough needs nothing.
        let hard = WaterPlan(source: [.calcium: 110], target: [.calcium: 75])
        XCTAssertTrue(hard.result(waterMl: 1000, bottles: [stock(.calciumChloride)]).ml.isEmpty)
        XCTAssertEqual(hard.result(waterMl: 1000, bottles: [stock(.calciumChloride)]).levels[.calcium], 110)
    }

    /// The water of the other doses thins out a level that was met, which must not ask for a tiny dose.
    func testLevelAlreadyMetNeedsNoDose() {
        let mg = stock(.magnesiumSulfate, 250), ca = stock(.calciumChloride, 250)
        let plan = WaterPlan(source: [.magnesium: 5], target: [.magnesium: 5, .calcium: 75])
        XCTAssertEqual(Set(plan.result(waterMl: 20_000, bottles: [mg, ca]).ml.keys), [ca.id])
    }

    /// Coffee: half a litre from distilled water, with weak x100 bottles and with strong beer ones.
    func testSmallBatch() throws {
        let plan = WaterPlan(target: [.magnesium: 20, .bicarbonate: 50])
        let weak = [stock(.magnesiumSulfate, 24.6), stock(.sodiumBicarbonate, 16.8)]
        let result = plan.result(waterMl: 500, bottles: weak)
        XCTAssertEqual(try XCTUnwrap(result.ml[weak[0].id]), 20 / 98.61 / 24.6 * 500, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(result.levels[.magnesium]), 20, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(result.levels[.bicarbonate]), 50, accuracy: 0.01)

        let strong = stock(.magnesiumSulfate, 250)
        let ml = try XCTUnwrap(plan.result(waterMl: 500, bottles: [strong]).ml[strong.id])
        let fixes = try XCTUnwrap(WaterPlan.fixes(forTooSmall: ml, waterMl: 500, gramsPerLiter: 250))
        XCTAssertEqual(fixes.leastWaterMl, 700)
        for (water, strength) in [(fixes.leastWaterMl, 250), (500, fixes.mostGramsPerLiter)] {
            let bottle = stock(.magnesiumSulfate, strength)
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(plan.result(waterMl: water, bottles: [bottle]).ml[bottle.id]), 0.5 - 1e-3)
        }
        XCTAssertNil(WaterPlan.fixes(forTooSmall: 0.5, waterMl: 500, gramsPerLiter: 250))
    }

    /// Plans saved before bottles could be left out must still load, or the drinks would be lost.
    func testOldPlanStillLoads() throws {
        var plan = WaterPlan(target: [.magnesium: 20])
        let old = try JSONEncoder().encode(plan)
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("leftOut"))
        XCTAssertEqual(try JSONDecoder().decode(WaterPlan.self, from: old), plan)
        plan.leftOut = [UUID()]
        XCTAssertEqual(try JSONDecoder().decode(WaterPlan.self, from: JSONEncoder().encode(plan)), plan)
    }

    func testSuggestsMinerals() {
        XCTAssertEqual(WaterPlan(target: [.calcium: 60, .chloride: 106]).bestThree(), [.calciumChloride])
        XCTAssertEqual(WaterPlan(target: [.sodium: 39, .chloride: 61]).bestThree(), [.sodiumChloride])
        XCTAssertEqual(WaterPlan().bestThree(), [])
    }
}
