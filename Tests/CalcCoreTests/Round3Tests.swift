import XCTest
@testable import CalcCore

/// Round-three review reproducers run through the full default engine.
final class Round3UnitsTests: XCTestCase {
    private func first(_ query: String) -> String? { round2Run(query).first?.title }

    func testSpacedCompoundSymbolsStillResolve() {
        XCTAssertEqual(first("1 ft lb to j"), "1.35581795 j")
        XCTAssertEqual(first("1 kg f to n"), "9.80665 n")
        XCTAssertEqual(first("1 kW h to J"), "3,600,000 J")
        XCTAssertNotEqual(first("3 m to m m"), "3,000 mm")
        XCTAssertNotEqual(first("3 m to k m"), "0.003 km")
    }

    func testDefaultTargetsShowCasedSymbols() {
        XCTAssertEqual(first("2 kWh"), "7.2 MJ")
        XCTAssertEqual(round2Run("7200000 J").map(\.title).last, "7,200 kJ")
        XCTAssertEqual(first("5000000 W"), "5,000 kW")
        XCTAssertEqual(first("1 MJ"), "0.27777778 kWh")
        XCTAssertEqual(first("1 MWh to kWh"), "1,000 kWh")
        XCTAssertEqual(first("1 keV to eV"), "1,000 eV")
        XCTAssertEqual(first("1 mWh to Wh"), "0.001 Wh")
        XCTAssertEqual(first("1 j to j"), "1 j")
    }

    func testKilobar() {
        XCTAssertEqual(first("1 kbar to bar"), "1,000 bar")
        XCTAssertEqual(first("1 mbar to Pa"), "100 Pa")
    }
}
