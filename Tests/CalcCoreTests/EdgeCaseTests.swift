import XCTest
@testable import CalcCore

final class EdgeCaseTests: XCTestCase {
    private func title(_ query: String, _ env: [String: String] = [:]) -> String? {
        round2Run(query, Settings(environment: env)).first?.title
    }

    private func check(_ cases: [(String, String)], line: UInt = #line) {
        for (query, expected) in cases { XCTAssertEqual(title(query), expected, query, line: line) }
    }

    // MARK: data sizes

    func testExactCaseIecBitSymbolsAreBits() {
        check([
            ("1 Gib to Mib", "1,024 Mibit"), ("1 Gib to MiB", "128 MiB"), ("1 GiB to Mib", "8,192 Mibit"),
            ("8 Kib to B", "1,024 B"), ("8 Tib to TiB", "1 TiB"), ("8 Pib to PiB", "1 PiB"), ("8 Eib to EiB", "1 EiB"),
        ])
        XCTAssertEqual(title("1 Gib to MiB", ["size_b_unit": "bits"]), "128 MiB")
    }

    func testOtherSizeSpellingsStayBytes() {
        check([
            ("1 gib to mib", "1,024 MiB"), ("1 GIB to MIB", "1,024 MiB"), ("1 GiB to MiB", "1,024 MiB"),
            ("1 gb to mb", "1,000 MB"), ("1 Gb to MB", "1,000 MB"), ("8 kb to kB", "8 kB"), ("8 Mb to MB", "8 MB"), ("8 b to B", "8 B"),
        ])
    }

    // MARK: fractions

    func testSumWithDecimalOperandIsMath() {
        check([("1e5 + 1/2 + 1/3", "100,000.83"), ("1/2 + 1/3 - 1.5", "-0.67"), ("1/2 + 1/3 + 1e-1", "0.93")])
    }

    func testFractionSumsStayFractions() {
        check([
            ("1/2 + 1/3", "5/6"), ("1 1/2 + 1/3", "11/6"), ("1 + 1/2", "1.5"), ("1 1/2 + 0.5", "2"),
            ("frac 1.5 + 1/2 + 1/3", "7/3"), ("1/2 * 1/3 * 1.5", "1/4"), ("-1/2 + 1/3", "-1/6"),
        ])
    }
}
