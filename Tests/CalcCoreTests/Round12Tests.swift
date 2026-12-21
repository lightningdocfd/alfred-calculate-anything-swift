import XCTest
@testable import CalcCore

final class Round12Tests: XCTestCase {
    private func title(_ query: String) -> String? { round2Run(query).first?.title }

    func testPercentSuffixOnWideLiteral() {
        XCTAssertEqual(title("1e300 * 1e-400%"), "1e-102")
        XCTAssertEqual(title("1e300 * 1e-400% + 1"), "1")
        XCTAssertEqual(title("1e-300 / 1e-400%"), "1e+102")
    }

    func testImplicitFactorAfterParenthesisedWideLiteral() {
        XCTAssertEqual(title("1e300 * (1e-400)(2)"), "2e-100")
    }

    func testRemainderKeepsTypedIntegerDigits() {
        XCTAssertEqual(title("9007199254740993 % 2"), "1")
        XCTAssertEqual(title("-9007199254740993 % 2"), "-1")
        XCTAssertEqual(title("9007199254740993 % 10"), "3")
    }

    func testCompoundPercentOfUsesOverflowAwareProduct() {
        XCTAssertEqual(title("1e-323% of 1e308 + 0"), "9.881312917e-18")
    }

    func testWideMantissaCombinesExponentsFirst() {
        XCTAssertEqual(title("1e300 * 10000000000e-400"), "1e-90")
    }

    func testNeighbouringBehaviourUnchanged() {
        XCTAssertEqual(title("1e-300 / 1e-400"), "1e+100")
        XCTAssertEqual(title("2^64 % 10"), "6")
        XCTAssertEqual(title("1e23 % 3"), "1")
        XCTAssertEqual(title("100 + 20% * 50"), "110")
        XCTAssertEqual(title("20 + 10%"), "22")
        XCTAssertEqual(title("50% of 80"), "40")
    }
}

final class Round12ReviewTests: XCTestCase {
    func testRemainderOfUInt64MaxDoesNotTrap() {
        XCTAssertEqual(round2Run("18446744073709551615 % 10").first?.title, "5")
        XCTAssertEqual(round2Run("-18446744073709551615 % 10").first?.title, "-5")
    }

    func testRoundedRightOperandSkipsExactPath() {
        XCTAssertEqual(round2Run("9007199254740993 % 9007199254740993").first?.title, "0")
    }
}
