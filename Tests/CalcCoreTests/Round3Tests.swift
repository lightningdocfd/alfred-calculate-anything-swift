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

private final class TinyRates: RatesProviding, @unchecked Sendable {
    let stamp = Date()
    func fiatRates() async throws -> RateTable {
        RateTable(base: "USD", rates: ["VND": 25_000], fetchedAt: stamp, source: "fake")
    }
    func cryptoRates(symbols: [String]) async throws -> RateTable {
        RateTable(base: "USD", rates: ["BTC": 0.00001], fetchedAt: stamp, source: "fake")
    }
}

final class Round3RatesTests: XCTestCase {
    func testTinyRateSubtitleIsNotZero() {
        let row = round2Run("1 VND to BTC", rates: TinyRates()).first
        XCTAssertEqual(row?.title, "4e-10 BTC")
        XCTAssertEqual(row?.subtitle, "1 VND = 4e-10 BTC")
    }
}

final class Round3MathTests: XCTestCase {
    private func first(_ query: String) -> AlfredItem? { round2Run(query).first }

    func testVatOfHugeFiniteAmount() {
        let titles = round2Run("vat 1e308").map(\.title)
        XCTAssertEqual(titles.count, 3)
        XCTAssertFalse(titles.contains("Invalid input"))
    }

    func testOverflowingLiteralIsInvalidInput() {
        XCTAssertEqual(first("1e1000 + 1")?.title, "Invalid input")
        XCTAssertEqual(first("2 * 1e309")?.title, "Invalid input")
        XCTAssertEqual(first("1e-1000 + 1")?.title, "1")
    }

    func testHugeFahrenheitToCelsius() {
        XCTAssertEqual(first("1e308 f to c")?.title.hasPrefix("5.555555556e+307"), true)
        XCTAssertEqual(first("212 f to c")?.title, "100 c")
        XCTAssertEqual(first("100 c to f")?.title, "212 f")
    }

    func testExactHexSumTitleMatchesCopy() {
        let row = first("0xFFFFFFFFFFFFFFFF - 0xFFFFFFFFFFFFFFFE")
        XCTAssertEqual(row?.title, "1")
        XCTAssertEqual(row?.mods?.cmd?.arg, "1")
    }

    func testSmallResultCopyKeepsTenSignificantDigits() {
        XCTAssertEqual(first("1/7*1e-5")?.mods?.cmd?.arg, "0.000001428571429")
        XCTAssertEqual(first("1/3")?.mods?.cmd?.arg, "0.3333333333")
        XCTAssertEqual(first("0.05 * 1")?.mods?.cmd?.arg, "0.05")
    }
}

final class Round3RemainderTests: XCTestCase {
    private func titles(_ query: String) -> [String] { round2Run(query).map(\.title) }

    func testHugeFeetRemainderIsExact() {
        XCTAssertEqual(titles("1e15 in to ft").last, "83,333,333,333,333 ft, 4 in")
        XCTAssertEqual(titles("1 m to ft").last, "3 ft, 3.37007874 in")
        XCTAssertEqual(titles("100 ft to m").last, "30 m, 48 cm")
        XCTAssertEqual(titles("6 ft to m").count, 2)
        XCTAssertEqual(titles("1e300 in to ft").count, 1)
    }
}
