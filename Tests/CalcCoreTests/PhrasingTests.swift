import XCTest
@testable import CalcCore

/// Everyday phrasings: "x" as times, space-grouped thousands, "√", a lone radix literal and "what percent is A of B".
final class PhrasingTests: XCTestCase {
    private func title(_ query: String) -> String? { round2Run(query).first?.title }

    private func assertTitles(_ cases: [(String, String)], file: StaticString = #filePath, line: UInt = #line) {
        for (query, expected) in cases { XCTAssertEqual(title(query), expected, query, file: file, line: line) }
    }

    func testSpacedXMultiplies() {
        assertTitles([("2 x 3", "6"), ("2 X 3", "6"), ("2 x 3 + 1", "7"), ("1 + 2 x 3", "7"), ("(1+1) x (2+1)", "6"), ("10% x 50", "5"), ("100 + 20% x 50", "110")])
    }

    func testSpaceGroupedThousands() {
        assertTitles([("1 000 + 1", "1,001"), ("1 000 000 / 4", "250,000"), ("1\u{00A0}000 + 1", "1,001"), ("2 x 1 000", "2,000")])
    }

    func testPhoneNumbersAndDatesAreNotJoined() {
        for q in ["555 123-4567", "800 555-1234", "+1 800 555-1234", "555 123-456", "2026-12-24 100", "12/24 100", "24/12 100",
                  "+1 (800) 123 456", "5 000-6 000"] {
            XCTAssertNil(title(q), q)
        }
        assertTitles([("1 000 - 1", "999"), ("1 000/4", "250"), ("1 000 - 2 000", "-1,000"), ("(1 000 + 1) * 2", "2,002")])
    }

    func testRootSign() {
        assertTitles([("√16", "4"), ("√(9+7)", "4"), ("√16 + 1", "5"), ("2√16", "8"), ("2 * √ 9", "6"), ("√-1", "Invalid input")])
    }

    func testLoneRadixLiteral() {
        assertTitles([("0x1F", "31"), ("0X1f", "31"), ("0b1010", "10"), ("0o17", "15"), ("0x1F + 1", "32")])
    }

    func testWhatPercent() {
        assertTitles([
            ("what percent is 5 of 20", "5 is 25% of 20"), ("what percentage is 5 of 20?", "5 is 25% of 20"),
            ("what % is 5 of 20", "5 is 25% of 20"), ("what percent of 20 is 5", "5 is 25% of 20"),
        ])
    }

    func testStillUnclaimed() {
        for q in ["2x3", "2 x", "x 3", "1 2", "1 00 + 1", "1 0000 + 1", "1,000 000 + 1", "1 000", "√", "0x", "0b2", "what percent is 5"] {
            XCTAssertNil(title(q), q)
        }
    }
}
