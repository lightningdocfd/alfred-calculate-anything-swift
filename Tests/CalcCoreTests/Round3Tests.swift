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
}
