import XCTest
@testable import CalcCore

private func rows(_ query: String) -> [AlfredItem] {
    miscBlockingEvaluate(FractionTool(), query, Settings()) ?? miscBlockingEvaluate(MathTool(), query, Settings()) ?? []
}

final class PendingMathTests: XCTestCase {
    private func assertTitle(_ cases: [(String, String)], line: UInt = #line) {
        for (query, title) in cases { XCTAssertEqual(rows(query).first?.title, title, query, line: line) }
    }

    private func assertRange(_ cases: [(String, Bool)], line: UInt = #line) {
        for (query, large) in cases {
            let item = rows(query).first
            XCTAssertEqual(item?.title, "Invalid input", query, line: line)
            XCTAssertEqual(item?.subtitle, large ? "Result is too large" : "Result is too small", query, line: line)
        }
    }

    func testPowersOfOutOfRangeValues() {
        assertRange([
            ("exp(1000)^-1", false), ("3001!^-2", false),
            ("exp(-1000)^-1", true), ("(1e308+1e308)^-(10^400)", false), ("(1e308+1e308)^2", true),
            ("1e-400 + 1e400", true), ("2^-(10^400)", false)
        ])
        assertTitle([("(1e308+1e308)^0", "1"), ("(1e308+1e308)^-1", "5e-309"), ("(-1e308-1e308)^-1", "-5e-309")])
    }

    func testTinyTypedNumbersKeepTheirDigits() {
        assertTitle([
            ("1e-320", "1e-320"), ("1.23456789e-320", "1.23456789e-320"), ("-1e-320", "-1e-320"),
            ("1.23456789012345e-320*1e20", "1.23456789e-300"), ("1e-310+0", "1e-310"), ("1e-320+1e-320", "2e-320"),
            ("1e-320-1e-320", "0"), ("1e-320 % 5", "1e-320"), ("sqrt(1.6e-319)", "4e-160"), ("(4e-320)^0.5", "2e-160"),
            ("1e-320 * 100%", "1e-320"), ("0." + String(repeating: "0", count: 319) + "1 * 1", "1e-320"),
            ("1/(1e308*10)", "1e-309")
        ])
        XCTAssertEqual(rows("1.23456789012345e-320").first?.mods?.cmd?.arg, "1.23456789012345e-320")
    }

    func testStrandedNumberIsInvalid() {
        for query in ["1e-200 (1e-200) 0", "(2) (3) 0", "2 (3) 0", "1/2 (1/4) 0", "sqrt(4) 2"] {
            XCTAssertEqual(rows(query).first?.title, "Invalid input", query)
            XCTAssertEqual(rows(query).first?.valid, false, query)
        }
        XCTAssertTrue(rows("(555) 1234").isEmpty)
        XCTAssertTrue(rows("(2) (3) 0 usd").isEmpty)
    }

    func testModuloByHugeNumber() {
        assertTitle([("5 % 10^400", "5"), ("-5 % 1e400", "-5"), ("5 % -(10^400)", "5")])
        assertRange([("10^400 % 5", true), ("5 % 10^-400", false), ("5 % (10^400 - 10^400)", true)])
    }

    func testFractionOverflowSaysWhichWay() {
        assertRange([
            ("frac 1e20", true), ("frac 1e400", true), ("frac 1e99999", true), ("simplify 1e-20", false), ("frac 1e-400", false),
            ("frac 1e-99999", false), ("frac 10000000000 * 10000000000", true),
            ("frac 1/10000000000 * 1/10000000000", false),
            ("frac 9000000000000e6 + 9000000000000e6", true)
        ])
    }
}
