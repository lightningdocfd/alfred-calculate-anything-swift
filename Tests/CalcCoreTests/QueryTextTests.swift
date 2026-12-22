import XCTest
@testable import CalcCore

final class QueryTextTests: XCTestCase {
    func testUnitGuardKeepsLettersQuotesDollarAndNonASCII() {
        for q in ["10 km", "10 KM", "5'", "5\"", "$5", "5 €", "45°"] { XCTAssertTrue(q.mayNameUnit, q) }
        for q in ["", "12*(3+4)", "1,234.5 + 2", "50%", "2^8 = 256"] { XCTAssertFalse(q.mayNameUnit, q) }
    }

    func testMultiplierGuardKeepsEverySpelling() {
        for q in ["5 lakh", "5 LAKHS", "5lac", "2 Lacs usd", "1.5 crore", "3 CRORES", "5 la\u{212A}h"] { XCTAssertTrue(q.mayNameIndianMultiplier, q) }
        for q in ["", "la", "12*(3+4)", "10 km to mi"] { XCTAssertFalse(q.mayNameIndianMultiplier, q) }
    }
}
