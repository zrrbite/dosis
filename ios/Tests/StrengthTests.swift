import XCTest
@testable import DosisCore

final class StrengthTests: XCTestCase {
    func testStrengthFromMolarMass() throws {
        // 100 ppm as CaCO3 is 1 mmol/L of calcium or magnesium, or 2 mmol/L of bicarbonate.
        func strength(_ strength: Strength, _ salt: Salt) throws -> Double { try XCTUnwrap(strength.gramsPerLitre(of: salt)) }
        XCTAssertEqual(try strength(.timesCaCO3(100, ppm: 100), .magnesiumSulfate), 24.6, accuracy: 0.05)
        XCTAssertEqual(try strength(.timesCaCO3(100, ppm: 100), .calciumChloride), 14.7, accuracy: 0.05)
        XCTAssertEqual(try strength(.timesCaCO3(100, ppm: 100), .calciumChlorideAnhydrous), 11.1, accuracy: 0.05)
        XCTAssertEqual(try strength(.timesCaCO3(100, ppm: 100), .sodiumBicarbonate), 16.8, accuracy: 0.05)
        // 10 ppm magnesium is 0.1014 g/L of MgSO4.7H2O.
        XCTAssertEqual(try strength(.times(100, ppm: 10, of: .magnesium), .magnesiumSulfate), 10.14, accuracy: 0.01)
        XCTAssertEqual(try strength(.mixed(grams: 50, ml: 200), .magnesiumSulfate), 250)
        XCTAssertEqual(try strength(.gramsPerLitre(80), .sodiumBicarbonate), 80)
    }

    func testStrengthThatMakesNoSense() {
        XCTAssertNil(Strength.times(100, ppm: 10, of: .calcium).gramsPerLitre(of: .magnesiumSulfate))
        XCTAssertNil(Strength.timesCaCO3(100, ppm: 100).gramsPerLitre(of: .sodiumChloride))
        XCTAssertNil(Strength.mixed(grams: 50, ml: 0).gramsPerLitre(of: .magnesiumSulfate))
        XCTAssertNil(Strength.gramsPerLitre(0).gramsPerLitre(of: .magnesiumSulfate))
    }
}
