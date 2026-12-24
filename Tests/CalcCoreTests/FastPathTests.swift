import XCTest
@testable import CalcCore

/// Each tool's early exit lets through every kind of query that tool answers.
final class FastPathTests: XCTestCase {
    private func assertClaims(_ tool: Tool, _ queries: [String], file: StaticString = #filePath, line: UInt = #line) {
        for q in queries {
            XCTAssertNotNil(miscBlockingEvaluate(tool, q, Settings()), "\(tool.name) ignored '\(q)'", file: file, line: line)
        }
    }

    func testTipVatPercentageInterest() {
        assertClaims(TipTool(), ["tip 80", "80 TIP 15"])
        assertClaims(VatTool(), ["vat 100", "100 VAT 25"])
        assertClaims(PercentageTool(), ["15% of 80", "15 percent of 80", "15 Percentage of 80"])
        assertClaims(InterestTool(), ["1000 at 5% for 3 years"])
    }

    func testDiscount() {
        assertClaims(DiscountTool(), [
            "20% then 10% off 80", "80 plus 8% tax", "TAX 80 at 8%", "was 80 now 60", "OLD 80 new 60", "cost 50 price 80",
            "cogs 5 sells for 8", "cost 50 sale 80", "markup 20 margin 10", "cost 50 mark-up 20", "price 80 margin 20",
        ])
    }

    func testFraction() {
        assertClaims(FractionTool(), ["1/2 + 1/3", "frac 0.5", "0.5 as fraction", "simplify 0.25", "reduce 0.25", "1/2 ÷ 1/4"])
    }

    func testUnitScales() {
        assertClaims(PxEmRemTool(), ["16px", "2EM", "2 rem", "12pt"])
        assertClaims(DataStorageTool(), ["5 GB to MB", "1024 KiB to MB"])
        assertClaims(RadixTool(), ["0xff to DEC", "5 to bin", "8 to oct", "10 to hex", "ff hex to binary"])
    }

    func testColor() {
        assertClaims(ColorTool(), ["#ff8800", "#123", "#000 on #fff", "rgb(1,2,3) to hex", "lighten #123456"])
    }

    func testMath() {
        assertClaims(MathTool(), ["15% of 80 + 1", "15% OF 80 + 1", "1.5E3 * 2"])
        for q in ["0x20000000000003 - 0x1", "0X20000000000003 - 0X1"] {
            XCTAssertEqual(miscBlockingEvaluate(MathTool(), q, Settings())?.first?.mods?.cmd?.arg, "9007199254740994", q)
        }
        XCTAssertNil(miscBlockingEvaluate(MathTool(), "15% OF 80", Settings()), "a lone percentage is the percentage tool's")
        XCTAssertEqual(NumberFormat.parse("1.5E3", settings: Settings()), 1500)
    }

    func testTime() {
        let tool = DeferredTimeTool(settings: Settings())
        assertClaims(tool, ["now", "TIME", "1700000000", "@1700000000", "2026-01-01", "2026-01-01 - 2025-01-01", "time 12:30", "2026-01-01 12:30", "3 days ago", "3pm in tokyo"])
        for q in ["2+2*3", "(4)", "2^8", "50%", "5!", "1=1"] { XCTAssertFalse(q.mayBeTime, q) }
    }
}
