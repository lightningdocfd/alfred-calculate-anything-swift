import XCTest
@testable import CalcCore

private func first(_ query: String) -> AlfredItem? {
    let tools: [any Tool] = [PercentageTool(), FractionTool(), MathTool()]
    return tools.lazy.compactMap { miscBlockingEvaluate($0, query, Settings()) }.first?.first
}

final class PendingMathMoreTests: XCTestCase {
    private func assertTitle(_ cases: [(String, String)], line: UInt = #line) {
        for (query, title) in cases { XCTAssertEqual(first(query)?.title, title, query, line: line) }
    }

    func testSumsPastTheDoubleRangeKeepTheirMagnitude() {
        assertTitle([
            ("5 % (1e308+1e308)", "5"), ("-5 % (-1e308-1e308)", "-5"),
            ("sqrt(1e308+1e308)", "1.414213562e+154"), ("log(1e308+1e308)", "308.3"),
            ("(1e308+1e308)^-1", "5e-309"), ("1/(1e308+1e308)", "5e-309"), 
            ("ln(exp(1000))", "1,000"), ("exp(1000)/exp(999)", "2.72")
        ])
    }

    func testFunctionsNearZero() {
        assertTitle([
            ("sin(1e-320)", "1e-320"), ("tan(1e-320)", "1e-320"), ("asin(1e-320)", "1e-320"), ("atan(-1e-320)", "-1e-320"),
            ("cos(1e-400)", "1"), ("exp(1e-400)", "1"), ("2^(1e-400)", "1"), ("acos(1e-400)", "1.57"),
            ("floor(-1e-400)", "-1"), ("ceil(1e-400)", "1"), ("round(1e-400)", "0"), ("atan(1e400)", "1.57")
        ])
        for query in ["sin(1e-400)", "abs(-1e-400)", "exp(-1000)"] {
            XCTAssertEqual(first(query)?.subtitle, "Result is too small", query)
        }
    }

    func testTinyAddendsAndAstronomicalModuli() {
        assertTitle([
            ("1e-400 + 1", "1"), ("1 - 1e-400", "1"), ("1e-400 - 1", "-1"), ("1e-1000 + 1", "1"), ("1 + 1/(10^400)", "1"),
            ("5 % 10^(10^400)", "5"), ("-5 % -(10^(10^400))", "-5"), ("5 % exp(1e300)", "5"), ("5 % 3001!", "5"),
            ("5 % 10^(10^20)", "5")
        ])
        for query in ["5 % (10^(10^400) - 10^(10^400))", "5 % ((1e308+1e308)-1e308-1e308)", "1e-400 + 0"] {
            XCTAssertEqual(first(query)?.title, "Invalid input", query)
        }
    }

    func testTinyPowersOfZeroAndNegatives() {
        assertTitle([("0^(1e-400)", "0"), ("(-8)^(1e-400)", "Invalid input")])
        XCTAssertEqual(first("(-8)^(1e-400)")?.subtitle.contains("Result is"), false)
    }

    func testPercentagesOfTinyNumbersKeepTheirDigits() {
        assertTitle([
            ("1e-323% of 1e308", "1e-17"), ("1e-400% of 1e308", "1e-94"), ("1e308 is 1e-320% of what", "Invalid input"),
            ("1e-320 + 10%", "1.1e-320"), ("10% off 1e-320", "9e-321"), ("20% of 150", "30")
        ])
    }
}
