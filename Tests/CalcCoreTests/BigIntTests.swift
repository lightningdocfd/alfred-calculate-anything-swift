import XCTest
@testable import CalcCore

/// `%`, differences and trigonometry on whole numbers past 38 digits.
final class BigIntTests: XCTestCase {
    private func check(_ cases: [(String, String)], line: UInt = #line) {
        for (query, expected) in cases { XCTAssertEqual(round2Run(query).first?.title, expected, query, line: line) }
    }

    private func tooLarge(_ queries: [String], line: UInt = #line) {
        for query in queries {
            let item = round2Run(query).first
            XCTAssertEqual(item?.title, "Invalid input", query, line: line)
            XCTAssertEqual(item?.subtitle, "Result is too large", query, line: line)
        }
    }

    func testRemainderOfLongWholeNumbers() {
        check([
            ("2^130 % 1000003", "12,104"), ("2^135 % 1000000007", "792,931,211"), ("35! % 1000007", "316,419"), ("2^129 % 10", "2"),
            ("30^33 % 1000", "0"), ("34! % 7", "0"), ("170! % 2", "0"), ("100! % 7", "0"), ("3^200 % 7", "2"), ("-3^200 % 7", "-2"),
            ("(3^200 + 1) % 7", "3"), ("(3^200 * 5 - 2^300) % 1000003", "200,846"),
            ("3000! % 3001", "3,000"), ("0xFFFFFFFFFFFFFFFFFFFF % 1000", "175"), ("12345678901234567890123456789012345678901234567890 % 97", "16"),
            ("(2^200 + 1)/1 % 10", "7"), ("2^200/2 % 7", "2"), ("1.234567890123456e200 % 0.7", "0"), ("floor(3^200) % 7", "2"), ("(-1)^(3^100)", "-1"),
        ])
    }

    func testExactDifferences() {
        check([
            ("(1e300+7)-1e300", "7"), ("((1e400+1)-1e400)*3", "3"), ("(100!+1)-100!", "1"), ("3^200 - 3^200 + 5", "5"), ("(2^500-1) - (2^500+1)", "-2"),
            ("(-1e300-7)+1e300", "-7"), ("sin((1e300+7)-1e300)", "0.66"),
        ])
    }

    func testBeyondTheDigitLimitStaysRefused() {
        tooLarge(["3^100000 % 7", "9000! % 7", "(3^100000+7)-3^100000", "1e300 % pi", "sqrt(1e300+7) % 7", "sin(1)*1e17 % 7", "(3^79+1)*1.5-3^79*1.5"])
        check([("(9^50+0.1-9^50)+1e300", "1e+300"), ("54298e277 / 91^212", "2.618235223e-134")])
        // an unknown remainder or difference is not passed off as 0
        for query in ["sqrt(2) % 1e-40", "(9^50+0.1-9^50)/9^50"] { XCTAssertEqual(round2Run(query).first?.title, "Invalid input", query) }
    }

    func testTrigonometryOfUnknownAngles() {
        tooLarge(["sin(116!)", "cos(116!)", "tan(116!)", "sin(3^200)", "cos(1.1e200)", "sin(sin(1)*1e20)", "2*sin(116!)", "sin(1e300+7)"])
        // a power of two is exactly its Double; shorter arguments are reduced on 37 digits
        check([("sin(2^200)", "-0.48"), ("cos(1e22)", "0.52"), ("sin(1e15/3)", "0.34"), ("sin(1e23)", "0.7"), ("cos(359255007737775671/735)", "0.08"), ("sin(1e9)", "0.55"), ("sin(pi)", "0")])
    }

    func testLongSumsStayFast() {
        for term in ["999!", "2^9999", "1300!", "(1e300+7)-1e300", "5000! % 7"] {
            let start = Date()
            _ = round2Run(Array(repeating: term, count: 300).joined(separator: "+"))
            XCTAssertLessThan(Date().timeIntervalSince(start), 3, term)
        }
    }
}
