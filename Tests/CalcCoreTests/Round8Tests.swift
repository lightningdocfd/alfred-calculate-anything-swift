import XCTest
@testable import CalcCore

/// Round-eight decisions and low-severity defect reproducers.
final class Round8VatTests: XCTestCase {
    private func titles(_ query: String) -> [String] { round2Run(query).map(\.title) }

    func testInclusiveShowsMinusFirst() {
        let queries = ["vat 121 incl 21%", "vat 121 inc 21%", "vat 121 incl. 21%",
                       "121 incl vat 21%", "121 inc vat at 21%", "vat 121 incl vat 21%"]
        for query in queries {
            let rows = titles(query)
            XCTAssertEqual(rows.count, 3, query)
            XCTAssertEqual(rows.first, "121 minus VAT = 100", query)
            XCTAssertEqual(Set(rows), ["121 minus VAT = 100", "VAT of 121 = 25.41", "121 plus VAT = 146.41"], query)
        }
    }

    func testExclusiveShowsPlusFirst() {
        let queries = ["vat 100 excl 21%", "vat 100 exc 21%", "vat 100 excl. 21%",
                       "vat 100 ex 21%", "100 excl vat 21%", "100 exc vat at 21%"]
        for query in queries {
            let rows = titles(query)
            XCTAssertEqual(rows.count, 3, query)
            XCTAssertEqual(rows.first, "100 plus VAT = 121", query)
            XCTAssertEqual(Set(rows), ["100 plus VAT = 121", "VAT of 100 = 21", "100 minus VAT = 82.64"], query)
        }
    }

    func testSignFormsStillSelectOneRow() {
        XCTAssertEqual(titles("vat 100 - 21%"), ["100 minus VAT = 82.64"])
        XCTAssertEqual(titles("vat 100 + 21%"), ["100 plus VAT = 121"])
        XCTAssertEqual(titles("121 with vat 21%"), ["121 plus VAT = 146.41"])
        XCTAssertEqual(titles("100 without vat 21%"), ["100 minus VAT = 82.64"])
    }

    func testGluedSignIsNegativeRate() {
        XCTAssertEqual(titles("vat 100 -10%"), titles("vat 100 at -10%"))
        XCTAssertEqual(titles("vat 100 -10%").first, "VAT of 100 = -10")
        XCTAssertEqual(titles("vat 100 +10%").first, "VAT of 100 = 10")
    }

    func testNegativeAmountIsInvalid() {
        for query in ["vat -100", "vat -100 at 5%", "vat - 100"] {
            let items = round2Run(query)
            XCTAssertEqual(items.count, 1, query)
            XCTAssertEqual(items.first?.title, "Invalid input", query)
            XCTAssertEqual(items.first?.valid, false, query)
        }
    }
}

final class Round8MathTests: XCTestCase {
    private func math(_ query: String) -> String? { miscBlockingEvaluate(MathTool(), query, Settings())?.first?.title }

    func testModuloAboveTwoToFiftyThreeUsesDecimalDigits() {
        XCTAssertEqual(math("1e23 % 3"), "1")
        XCTAssertEqual(math("1e23 % 7"), "5")
        XCTAssertEqual(math("1e16 % 7"), "4")
        XCTAssertEqual(math("2^53 % 3"), "2")
        XCTAssertEqual(math("-1e23 % 7"), "-5")
    }
}
