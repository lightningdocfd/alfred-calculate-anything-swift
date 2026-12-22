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

    // MARK: exact integers and decimals

    func testRemainderKeepsTypedDigitsThroughArithmetic() {
        check([
            ("3 * 9007199254740993 % 2", "1"), ("9007199254740993 * 3 % 2", "1"), ("(9007199254740993) % 2", "1"),
            ("(9007199254740992 + 1) % 2", "1"), ("(9007199254740994 - 1) % 2", "1"), ("-(9007199254740993) % 2", "-1"),
            ("18014398509481986 / 2 % 2", "1"), ("3(9007199254740993) % 2", "1"), ("abs(-9007199254740993) % 2", "1"),
            ("3^40 % 10", "1"), ("9007199254740995 % 9007199254740993", "2"), ("9007199254740993 % sqrt(4)", "1"),
            ("0x20000000000001 % 2", "1"), ("-3 % 1", "0"), ("(17 - 20) % 1 / 5", "0"), ("-0 * 5 % 3", "0"),
        ])
    }

    func testExactArithmeticNeverTraps() {
        check([
            ("18446744073709551615 * 184467440737095517 % 10", "5"), ("9999999999999999999 * 9999999999999999999 % 10", "1"),
            ("99999999999999999999999999999999999999999999 % 1", "0"),
        ])
        for query in [
            "18446744073709551615 * 18446744073709551615 % 10", "18446744073709551615 * 18446744073709551615 * 18446744073709551615 % 10", "18446744073709551615^9 % 7",
            "340282366920938463463374607431768211455 + 1", "0xffffffffffffffff * 0xffffffffffffffff % 3",
            "1e60 * 1e60 * 1e60 % 7", "1e-60 * 1e-60 % 1e-59", "2^1e300 * 0", "2^-1e300", "9^9^9^9", "170! % 7",
        ] { XCTAssertFalse(round2Run(query).isEmpty, query) }
    }

    func testTypedCentsSurvive() {
        check([
            ("99999999999999.99 + 0", "99,999,999,999,999.99"), ("0 + 99999999999999.99", "99,999,999,999,999.99"),
            ("99999999999999.99 - 0.01", "99,999,999,999,999.98"), ("-99999999999999.99 - 0", "-99,999,999,999,999.99"),
            ("33333333333333.33 * 3", "99,999,999,999,999.99"), ("999999999999999 + 1", "1e+15"),
        ])
        XCTAssertEqual(round2Run("99999999999999.99 + 0").first?.arg, "99,999,999,999,999.99")
    }

    func testOrdinaryResultsUnchanged() {
        check([
            ("0.1+0.2", "0.3"), ("7/3", "2.33"), ("100/7*7", "100"), ("2^64 % 10", "6"), ("1e23 % 3", "1"),
            ("18446744073709551615 % 10", "5"), ("100 + 20% * 50", "110"), ("0.3 % 0.1", "0"), ("-7 % 3", "-1"),
            ("2.5 * 2", "5"), ("1 + 1e-323%", "1"),
        ])
    }

    // MARK: out-of-range intermediates

    func testOutOfRangeIntermediateEndsInRange() {
        check([
            ("2 * 1e400 * 0", "0"), ("1e-200 (1e-200) * 0", "0"), ("1e-400 * 1e300", "1e-100"), ("10^400 / 10^399", "10"),
            ("1e200 * 1e200 / 1e300", "1e+100"), ("1e-200 * 1e-200 * 1e300", "1e-100"), ("(1e-400) * 1e300", "1e-100"),
            ("-1e-400 * 1e300", "-1e-100"), ("1e400 / 1e399", "10"), ("sqrt(1e400)", "1e+200"), ("log(1e400)", "400"),
            ("2^2000 / 2^1999", "2"), ("(1e200)^2 / 1e399", "10"), ("(1e308+1e308) * 0", "0"),
            ("0.5^2000 * 2^2000", "1"), ("4^1000.5 / 4^1000", "2"), ("171! / 170!", "171"), ("(1e-400)^-1 / 1e300", "1e+100"),
        ])
    }

    func testOutOfRangeResultKeepsItsSubtitle() {
        for (query, large) in [
            ("1/10^400", false), ("1e400", true), ("1e-400", false), ("1e400 * 2", true), ("1e200 * 1e200", true),
            ("1e-200 (1e-200)", false), ("1/(1/10^400)", true), ("1e-1000 + 1", false), ("1 / (1e308+1e308)", false),
            ("1e308 + 1e308", true), ("exp(1000)", true), ("exp(-1000)", false), ("171!", true), ("1e400 % 7", true),
            ("-1e400", true), ("2^1e300", true), ("0.5^1e300", false),
        ] {
            let item = round2Run(query).first
            XCTAssertEqual(item?.title, "Invalid input", query)
            XCTAssertEqual(item?.subtitle, large ? "Result is too large" : "Result is too small", query)
        }
        check([("0 / (1e400 * 0)", "Cannot divide by zero")])
    }

    func testMalformedInputAfterWideLiteralMatchesOrdinaryNumbers() {
        for (wide, plain) in [
            ("1e300 * (1e-400)(", "1e3 * (1e-4)("), ("1e300 * 1e-400e5", "1e3 * 1e-4e5"), 
            ("1e400 *", "1e4 *"), ("(1e400", "(1e4"), ("1e400)", "1e4)"),
            ("1e300 * 1e-400 abc", "1e3 * 1e-4 abc"), ("(1e308 + 1e308)(", "(1e3 + 1e3)("), ("exp(1000)(", "exp(1)("),
        ] {
            XCTAssertTrue(round2Run(plain).isEmpty, plain)
            XCTAssertTrue(round2Run(wide).isEmpty, wide)
        }
        for query in ["1e300 * (1e-400) 2", "1e3 * (1e-4) 2", "1e-200 (1e-200) 0", "1e-3 (1e-3) 0"] {
            XCTAssertEqual(round2Run(query).first?.title, "Invalid input", query)
        }
        check([("1e300 * (1e-400)^1", "1e-100"), ("1e300 * ((1e-400))", "1e-100"), ("1e300 * --1e-400", "1e-100")])
    }

    // MARK: review findings

    private func plainDomainError(_ query: String, line: UInt = #line) {
        let item = round2Run(query).first
        XCTAssertEqual(item?.title, "Invalid input", query, line: line)
        XCTAssertFalse(item?.subtitle.contains("Result is") ?? true, query, line: line)
    }

    func testMantissaThatRoundsToZeroDoesNotTrap() {
        let tiny = "0." + String(repeating: "0", count: 323)
        XCTAssertEqual(round2Run(tiny + "1e633+0").first?.subtitle, "Result is too large")
        check([(tiny + "1e424 * 1", "1e+100"), (tiny + "0e633 + 1", "1"), (tiny + "25e633 / 1e300", "2,500,000,000")])
    }

    func testFractionOperandsGroupInDecimalSums() {
        check([
            ("1/2 x 1/3 + 0.5", "0.67"), ("1/2 / 1/4 + 0.5", "2.5"), ("1/2 ÷ 1/4 + 1e1", "12"), ("1/2 + 1/2 + 0.5 * 2", "2"),
            ("1/2 + 1/0 + 0.5", "Cannot divide by zero"),
        ])
        XCTAssertEqual(round2Run("1e5 + 1/2 + 1/3").count, 1)
    }

    func testFractionOperandsGroupWhenTheSumLeavesInt64() {
        check([
            ("1/2 / 1/4 + 1e-20", "2"), ("1e-20 + 1/2 / 1/4", "2"), ("1/2 / 1/4 - 1e-20", "2"), ("1/2 ÷ 1/4 + 1e-20", "2"),
            ("1/2 x 1/3 + 1e20", "1e+20"), ("1/2 x 1/3 + 1e-20", "0.17"), ("1/2 × 1/3 + 1e-20", "0.17"), ("(1/2 + 1/4) x 2/1 + 1e-20", "1.5"),
            ("1 1/2 / 1/4 + 1e-20", "6"), ("6 / 1 1/2 + 1e-20", "4"), ("-1 1/2 / 1/4 + 1e-20", "-6"), ("1 1/2 x 2 + 1e-20", "3"),
            ("1/2 / -1/4 + 1e20", "1e+20"), ("1/2 / -1/4 + 1e-20", "-2"), ("-1/2 / 1/4 + 1e-20", "-2"),
            ("1/2 / 1/4 * 1e20", "2e+20"), ("1/2 / 1/4 + 1e20 - 1e20", "2"),
        ])
        XCTAssertEqual(round2Run("1/2 / 1/4 + 1e400").first?.subtitle, "Result is too large")
        XCTAssertEqual(title("1/2 / 1/4 + 1,5e-20", ["decimal_separator": ","]), "2")
        XCTAssertEqual(title("1/2 x 1/3 + 0,00000000000000000001", ["decimal_separator": ","]), "0,17")
    }

    func testFractionOperandsGroupNextToLongLiterals() {
        check([
            ("1/2 / 1/4 + 0.00000000000000000001", "2"), ("1/2 / 1/4 + 1.0000000000000001", "3"), ("1/2 / 1/4 + 1234567890123456789 - 1234567890123456789", "2"),
            ("1/2 x 1/3 + 100000000000000000000", "1e+20"), ("1/2 / 1/4 + 1234567890123456789e-40", "2"),
            ("1/2 / 1/20000000000000000000 + 1", "1e+19"), ("1/2 / 10000000000000000/20000000000000000 + 1", "2"),
            ("10000000000000000 1/2 / 1/4 + 1", "4e+16"),
        ])
        XCTAssertTrue(round2Run("frac 1234567890123456789/3").isEmpty)
    }

    func testZeroDenominatorsNextToExtremeTerms() {
        for query in ["1/2 / 1/0 + 1e-20", "1e20 + 1/2 / 1/0", "1e-20 + 1/2 / 0/4", "1e20 + 1/0 x 1/2", "1e20 + 1 1/0 / 1/2", "1/2 / 1/0 + 1234567890123456789"] {
            XCTAssertEqual(title(query), "Cannot divide by zero", query)
        }
    }

    func testGroupingKeepsOtherMathReadings() {
        check([
            ("1/2 + 1/3", "5/6"), ("1 1/2 / 2", "3/4"), ("1/2 / 1/4", "2"), ("100/7*7", "100"),
            ("1e-20 + 1/2 ** 1/1", "0.5"), ("1e-20 + 1/2.5 + 1/2", "0.9"), ("1e-20 + 2(1/2) + 1/4", "1.25"),
        ])
        for query in ["1e20 1/2 + 1/3", "1e20 + 1/2 1/3", "1e20 + 1/2 x 1/3 x", "1e20 + (1/2 x 1/3"] { XCTAssertTrue(round2Run(query).isEmpty, query) }
    }

    func testFractionsGroupNextToAnyMathOperand() {
        check([
            ("1/2 / 1/4 + 1,000", "1,002"), ("1/2 / 1/4 + 1,234,567.5", "1,234,569.5"), ("1/2 / 1/4 + 12,34,567", "1,234,569"),
            ("1,000 + 1/2 / 1/4", "1,002"), ("1,000/2 / 1/4", "2,000"), ("1,000 1/2 / 1/4", "4,002"),
            ("1/2 / 1/4 + 1k", "1,002"), ("1/2 / 1/4 + 1M", "1,000,002"), ("1/2 / 1/4 + 1 lakh", "100002"),
            ("1/2 / 1/4 + sqrt(4)", "4"), ("sqrt(1/2 / 1/8)", "2"), ("1/2 / 1/4 + 2^3", "10"), ("1/2 / 1/4 + 2(3)", "8"), ("2(1/2 / 1/4) + 1", "5"),
            ("1/2 / 1/4 + pi", "5.14"), ("1/2 / 1/4 + 0x1F", "33"), ("+1/2 / 1/4 + 1", "3"), ("1/2 / 1/4 % 3", "2"),
            ("1/2 / 1/4 + 10%", "2.2"), ("10% + 1/2 / 1/4", "2.1"), ("20% of 1/2 / 1/4", "0.4"), ("1/2 / -1/4 + 1,000", "998"),
            ("1 1/2 + 1,000", "1,001.5"), ("1 1/2 * 2 + sqrt(4)", "5"), ("3/4 of 1,000", "750"), ("3/4 of 1k", "750"),
            ("1/2 / 1/0 + 1,000", "Cannot divide by zero"),
        ])
        XCTAssertEqual(title("1/2 / 1/4 + 1.000", ["decimal_separator": ","]), "1.002")
        XCTAssertEqual(title("1/2 / 1/4 + 1.000,5", ["decimal_separator": ","]), "1.002,5")
        XCTAssertEqual(title("1/2 / 1/4 + 12,34,567", ["number_grouping": "indian"]), "12,34,569")
    }

    func testFractionTimesPlainNumber() {
        check([
            ("1/2 x 3 + 1", "2.5"), ("1/2 x 3 + 1e20", "1e+20"), ("1/2 x 3", "1.5"), ("3 x 1/2", "1.5"), ("1/2 X 3 + 1", "2.5"), ("1/2 x 1/3", "1/6"),
            ("1/2 x 1,000", "500"), ("1/2 x 1/3 / 2", "0.08"), ("6 / 1/2 x 3", "9"), ("1/2 x 0x1F", "15.5"), ("0x1F + 1", "32"),
        ])
        for query in ["2 x 3", "1/2 x 3 x", "1/2 x 3 cm", "1/2x3"] { XCTAssertTrue(round2Run(query).isEmpty, query) }
    }

    func testGroupingLeavesTighterOperatorsAlone() {
        check([
            ("1/2 / 1/4^2", "0.03"), ("1/2 / 2^1/4", "0.06"), ("1/2 / 1/4 + 1/2%", "52"), ("1/2 / 4 + 1,000", "1,000.13"), ("4 / 1/2 + 1,000", "1,002"),
            ("1/2/1/4 + 1,000", "1,000.13"), ("1/2 / 1/4 + 3^1/2", "3.5"),
        ])
    }

    func testTypedDecimalsBelowTenTrillionStayExact() {
        func raw(_ query: String) -> String? { round2Run(query).first?.mods?.cmd?.arg }
        XCTAssertEqual(title("9999999999999 + 0.0001", ["decimals": "4"]), "9,999,999,999,999.0001")
        XCTAssertEqual(title("-9999999999999 - 0.0001", ["decimals": "4"]), "-9,999,999,999,999.0001")
        XCTAssertEqual(title("123456789012 + 0.12345", ["decimals": "5", "decimal_separator": ","]), "123.456.789.012,12345")
        XCTAssertEqual(title("999999999999 + 0.0001", ["decimals": "4"]), "999,999,999,999.0001")
        XCTAssertEqual(title("999999999999.1234 + 0", ["decimals": "4"]), "999,999,999,999.1234")
        XCTAssertEqual(raw("9999999999999 + 0.0001"), "9999999999999.0001")
        XCTAssertEqual(raw("1000000000000000 + 0.00000000001"), "1000000000000000.00000000001")
        XCTAssertEqual(raw("1000000000000000 + 0.0000000000000001"), "1000000000000000.0000000000000001")
        XCTAssertEqual(raw("0.1+0.2"), "0.3")
        XCTAssertEqual(raw("7/3"), "2.3333333333")
        check([("0.1+0.2", "0.3"), ("7/3", "2.33"), ("100/7*7", "100"), ("0.1249999999999999999 + 0", "0.12"), ("0.000123456789012345678 + 0", "0.00012346")])
        XCTAssertEqual(title("-0.4999999999999999999 + 0", ["decimals": "0"]), "0")
    }

    func testNegativeOverflowToFractionalPowerIsPlain() {
        for query in ["(-1e308 - 1e308)^0.5", "(-1e308 - 1e308)^-0.5", "(-1e308 - 1e308)^(1/3)"] { plainDomainError(query) }
        XCTAssertEqual(round2Run("(-1e308 - 1e308)^2").first?.subtitle, "Result is too large")
        XCTAssertEqual(round2Run("(1e308 + 1e308)^0.5").first?.subtitle, "Result is too large")
        for query in ["2^1e-400", "exp(1e-400)"] { XCTAssertEqual(round2Run(query).first?.subtitle, "Result is too small", query) }
    }

    func testRoundingFunctionsUseExactDigits() {
        check([
            ("floor(0.9999999999999999 + 0.00000000000000005)", "0"), ("ceil(1 + 0.00000000000000005)", "2"),
            ("round(0.4999999999999999 + 0.00000000000000009)", "0"), ("floor(-1 - 0.00000000000000005)", "-2"),
            ("ceil(-0.9999999999999999 - 0.00000000000000005)", "0"), ("round(-2.5)", "-3"), ("round(2.5)", "3"),
            ("floor(-2.5)", "-3"), ("ceil(-2.5)", "-2"), ("floor(7)", "7"), ("floor(9007199254740993) % 2", "1"),
        ])
    }

    func testExactnessReachesDecimalCapacity() {
        check([
            ("1e37+1-1e37", "1"), ("5 * 19999999999999999999999999999999999999 % 10", "5"), ("(-1)^9007199254740993", "-1"),
            ("(-1)^9007199254740992", "1"), ("(-1)^-9007199254740993", "-1"), ("(-2)^3", "-8"),
            ("99999999999999999999999999999999999999 % 7", "1"),
        ])
        XCTAssertEqual(title("(1,0000000000000000000000000000000000001 - 1) * 1e37", ["decimal_separator": ","]), "1")
    }

    func testRawCopyKeepsTypedDigits() {
        func raw(_ query: String) -> String? { round2Run(query).first?.mods?.cmd?.arg }
        XCTAssertEqual(raw("9007199254740993 + 0"), "9007199254740993")
        XCTAssertEqual(raw("-9007199254740993 * 3"), "-27021597764222979")
        XCTAssertEqual(raw("999999999999999 + 1"), "1e+15")
        XCTAssertEqual(raw("7 / 3"), "2.3333333333")
    }

    func testTinyPercentKeepsItsValueInProducts() {
        check([("1e-323% * 1e400", "1e+75"), ("1e-323% / 1e-300", "1e-25"), ("1e-323% + 1", "1"), ("1 + 1e-323%", "1"), ("1 * 1e-323% + 1", "1"), ("1e-323% * 1 + 1", "1"), ("2 - 1e-323% / 3", "2")])
    }

    func testHugePowersCancel() {
        check([("10^1000000 / 10^999999", "10"), ("(-10)^1000001 / 10^1000000", "-10"), ("2^1000000 / 2^999999", "2")])
        for query in ["10^1e300 / 10", "9^9^9^9 * 9^9^9", "(1e9999)^(1e14) * (1e9999)^(1e14)"] {
            XCTAssertEqual(round2Run(query).first?.subtitle, "Result is too large", query)
        }
    }

    func testOutOfRangeDomainErrorsArePlain() {
        for query in ["(-1e400)!", "sqrt(-1e308 - 1e308)", "ln(-1e400)", "(1e-400)!", "sqrt(1e308 - 1e400)", "asin(1e400)", "sqrt(-(1e308+1e308))"] {
            plainDomainError(query)
        }
        check([("0^-1e400", "Cannot divide by zero"), ("0^(-1e308-1e308)", "Cannot divide by zero"), ("0^1e400", "0"), ("1^1e400", "1")])
        XCTAssertEqual(round2Run("sqrt(1e308 + 1e308)").first?.subtitle, "Result is too large")
        XCTAssertEqual(round2Run("2^-1e400").first?.subtitle, "Result is too small")
        XCTAssertEqual(round2Run("exp(-1e400)").first?.subtitle, "Result is too small")
    }
}
