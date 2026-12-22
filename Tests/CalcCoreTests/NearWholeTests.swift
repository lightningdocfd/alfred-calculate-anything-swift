import XCTest
@testable import CalcCore

/// A number that only rounds to a whole one, and square roots of long perfect squares.
final class NearWholeTests: XCTestCase {
    private func title(_ query: String) -> String { round2Run(query).first?.title ?? "" }

    func testModulusThatRoundsToWholeIsNotWhole() {
        XCTAssertEqual(title("2^100 % (7 + 1/3e16)"), "1.76")
        XCTAssertEqual(title("10^20 % (7 + 1/3e16)"), "1.81")
        for query in ["3^200 % (7 + 1/3e16)", "100! % (7 + 1/3e16)"] {
            XCTAssertEqual(round2Run(query).first?.subtitle, "Result is too large", query)
        }
    }

    func testRootOfLongSquareIsExact() {
        for query in ["sqrt(2^200) - 2^100", "sqrt(3^100) - 3^50", "sqrt(2^140) - 2^70", "(2^200)^0.5 - 2^100",
                      "sqrt(7^300) - 7^150"] {
            XCTAssertEqual(title(query), "0", query)
        }
        XCTAssertNotEqual(title("sqrt(2^200 + 1) - 2^100"), "0")
    }
}
