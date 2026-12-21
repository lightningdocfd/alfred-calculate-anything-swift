import XCTest
@testable import CalcCore

final class Round11Tests: XCTestCase {
    func testWideBinaryIntegerRemainder() {
        XCTAssertEqual(round2Run("2^65 % 2^64").first?.title, "0")
        XCTAssertEqual(round2Run("-2^65 % 2^64").first?.title, "0")
    }

    func testExplicitUnixConversion() {
        XCTAssertEqual(round2Run("time 2026-05-01T12:00:00Z to unix").map(\.title), ["1777636800", "1777636800000"])
    }

    func testInclusiveVatKeepsSubnormalRate() {
        XCTAssertEqual(round2Run("vat 1e308 incl 1e-323%").dropFirst().first?.title, "VAT of 1e+308 = 9.881312917e-18")
        XCTAssertEqual(round2Run("vat 1e307 incl 100%").dropFirst().first?.title, "VAT of 1e+307 = 5e+306")
    }

    func testFractionExponentCancelsFactorsIndividually() {
        XCTAssertEqual(round2Run("frac 5e-19").first?.title, "1/2000000000000000000")
        XCTAssertEqual(round2Run("frac 2e-19").first?.title, "1/5000000000000000000")
        XCTAssertEqual(round2Run("frac 2.0e18").first?.title, "2000000000000000000")
    }

    func testIsoFractionWithoutSecondsMeasuresMinutes() {
        XCTAssertEqual(round2Run("2026-02-28T12:00.5Z").last?.title, "1772280030")
    }

    func testIsoCommaFraction() {
        let invalid = round2Run("2026-02-29T12:00:00,5Z").first
        XCTAssertEqual(invalid?.subtitle, "Enter a valid date")
        XCTAssertEqual(invalid?.valid, false)
        XCTAssertEqual(round2Run("unix 2026-02-28T12:00:00,5Z").map(\.title), ["1772280000", "1772280000500"])
    }

    func testWideLiteralWithSignOrParentheses() {
        for (query, expected) in [
            ("1e300 * -1e-400", "-1e-100"), ("1e-300 / -1e-400", "-1e+100"),
            ("1e300 * + 1e-400", "1e-100"), ("1e300 * (1e-400)", "1e-100"),
            ("1e300 * ( 1e-400 ) * 2", "2e-100"),
        ] {
            XCTAssertEqual(round2Run(query).first?.title, expected, query)
        }
    }

    func testModuloAfterWideLiteralAndPercentSuffix() {
        XCTAssertEqual(round2Run("1e300 * 1e-400 % 7").first?.title, "1e-100")
        XCTAssertEqual(round2Run("1e300 * 1e-400%").first?.subtitle, "Result is too small")
        XCTAssertEqual(round2Run("1e300 * 1e-400% + 1").first?.subtitle, "Result is too small")
    }

    func testSpacedMinusInFractionDivision() {
        XCTAssertEqual(round2Run("1/2 / - 1/4").first?.title, "-2")
    }
}

final class Round11CommaTests: XCTestCase {
    func testCommaFractionNeedsSeconds() {
        XCTAssertFalse(round2Run("2026-05-01 12:00,2026").contains { $0.title.contains("12:00:12") })
        XCTAssertEqual(round2Run("2026-02-29T12:00:00,5Z").first?.subtitle, "Enter a valid date")
    }
}
