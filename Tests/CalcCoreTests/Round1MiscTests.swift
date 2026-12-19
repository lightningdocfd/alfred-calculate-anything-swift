import XCTest
@testable import CalcCore

/// Fraction sums near Int.max, tiny interest rates, huge LCH hues and signed data sizes.
final class Round1MiscTests: XCTestCase {
    private func titles(_ tool: Tool, _ query: String) -> [String] {
        miscBlockingEvaluate(tool, query, Settings())?.map(\.title) ?? []
    }

    func testFractionSumReducesBeforeOverflow() {
        let big = titles(FractionTool(), "frac 1/4000000000000000000 + 1/6000000000000000000")
        XCTAssertEqual(big.first, "1/2400000000000000000")
        XCTAssertEqual(titles(FractionTool(), "1/4 + 1/6").first, "5/12")
        XCTAssertEqual(titles(FractionTool(), "1/6 - 1/4").first, "-1/12")
    }

    func testTinyRateKeepsInterest() {
        let rows = titles(InterestTool(), "1000 at 0.000000001% for 1 year adding 1000000000000 per month")
        XCTAssertTrue(rows.contains("Interest earned 55"), "\(rows)")
        XCTAssertTrue(titles(InterestTool(), "1000 at 5% for 10 years").contains("Final balance 1,628.89"))
    }

    func testHugeHueWraps() {
        let wrapped = 1e308.truncatingRemainder(dividingBy: 360)
        let expected = titles(ColorTool(), "lch(50 40 \(wrapped)) to hex").first
        XCTAssertEqual(titles(ColorTool(), "lch(50 40 1e308) to hex").first, expected)
        XCTAssertNotEqual(titles(ColorTool(), "lch(50 40 1e308) to hex").first, "#000000")
    }

    func testNegativeDataSize() {
        XCTAssertEqual(titles(DataStorageTool(), "-5 GB to MB").first, "-5,000 MB")
        XCTAssertEqual(titles(DataStorageTool(), "5 GB to MB").first, "5,000 MB")
    }
}
