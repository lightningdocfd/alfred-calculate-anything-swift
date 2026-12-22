import XCTest
@testable import CalcCore

/// Exact digits, remainders and hexadecimal arithmetic.
final class MathExactTests: XCTestCase {
    private func titleEdge(_ query: String, _ env: [String: String] = [:]) -> String? {
        round2Run(query, Settings(environment: env)).first?.title
    }
    private func check(_ cases: [(String, String)], line: UInt = #line) {
        for (query, expected) in cases { XCTAssertEqual(titleEdge(query), expected, query, line: line) }
    }
    private func runHardened(_ q: String, _ settings: Settings = Settings(), rates: RatesProviding? = nil) async -> [String] {
        let ctx = Context(settings: settings, rates: rates, dataDir: URL(fileURLWithPath: NSTemporaryDirectory()))
        return await Engine(tools: DefaultEngine.tools()).run(q, context: ctx).items.map(\.title)
    }
    private func mathCased(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? { miscBlockingEvaluate(MathTool(), q, s) }
    private func mathTitle(_ q: String, _ s: Settings = Settings()) -> String? { mathCased(q, s)?.first?.title }
    private func mathBinary(_ q: String) -> String? { miscBlockingEvaluate(MathTool(), q, Settings())?.first?.title }
    private func runEngine(_ q: String, _ s: Settings = Settings()) -> [AlfredItem] {
        final class Box: @unchecked Sendable { var value: [AlfredItem] = [] }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let ctx = Context(settings: s, dataDir: URL(fileURLWithPath: "/tmp"))
        Task.detached { box.value = await Engine(tools: DefaultEngine.tools(settings: s)).run(q, context: ctx).items; done.signal() }
        done.wait()
        return box.value
    }
    private func firstEngine(_ q: String, _ s: Settings = Settings()) -> String? { runEngine(q, s).first?.title }
    private func assertTitle(_ cases: [(String, String)], line: UInt = #line) {
        for (query, title) in cases { XCTAssertEqual(firstTiny(query)?.title, title, query, line: line) }
    }
    private func item(_ query: String) -> AlfredItem? { round2Run(query).first }
    private func titleWide(_ query: String) -> String? { round2Run(query).first?.title }
    private func mathSci(_ query: String, _ settings: Settings = Settings()) -> String? {
        miscBlockingEvaluate(MathTool(), query, settings)?.first?.title
    }
    private func raw(_ query: String, _ settings: Settings = Settings()) -> String? {
        round2Run(query, settings).first?.mods?.cmd?.arg
    }
    private func firstHuge(_ query: String) -> AlfredItem? { round2Run(query).first }
    private func mathModulo(_ query: String) -> String? { miscBlockingEvaluate(MathTool(), query, Settings())?.first?.title }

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

    func testTypedDecimalsBelowTenTrillionStayExact() {
        func raw(_ query: String) -> String? { round2Run(query).first?.mods?.cmd?.arg }
        XCTAssertEqual(titleEdge("9999999999999 + 0.0001", ["decimals": "4"]), "9,999,999,999,999.0001")
        XCTAssertEqual(titleEdge("-9999999999999 - 0.0001", ["decimals": "4"]), "-9,999,999,999,999.0001")
        XCTAssertEqual(titleEdge("123456789012 + 0.12345", ["decimals": "5", "decimal_separator": ","]), "123.456.789.012,12345")
        XCTAssertEqual(titleEdge("999999999999 + 0.0001", ["decimals": "4"]), "999,999,999,999.0001")
        XCTAssertEqual(titleEdge("999999999999.1234 + 0", ["decimals": "4"]), "999,999,999,999.1234")
        XCTAssertEqual(raw("9999999999999 + 0.0001"), "9999999999999.0001")
        XCTAssertEqual(raw("1000000000000000 + 0.00000000001"), "1000000000000000.00000000001")
        XCTAssertEqual(raw("1000000000000000 + 0.0000000000000001"), "1000000000000000.0000000000000001")
        XCTAssertEqual(raw("0.1+0.2"), "0.3")
        XCTAssertEqual(raw("7/3"), "2.3333333333")
        check([("0.1+0.2", "0.3"), ("7/3", "2.33"), ("100/7*7", "100"), ("0.1249999999999999999 + 0", "0.12"), ("0.000123456789012345678 + 0", "0.00012346")])
        XCTAssertEqual(titleEdge("-0.4999999999999999999 + 0", ["decimals": "0"]), "0")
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
        XCTAssertEqual(titleEdge("(1,0000000000000000000000000000000000001 - 1) * 1e37", ["decimal_separator": ","]), "1")
    }

    func testRawCopyKeepsTypedDigits() {
        func raw(_ query: String) -> String? { round2Run(query).first?.mods?.cmd?.arg }
        XCTAssertEqual(raw("9007199254740993 + 0"), "9007199254740993")
        XCTAssertEqual(raw("-9007199254740993 * 3"), "-27021597764222979")
        XCTAssertEqual(raw("999999999999999 + 1"), "1e+15")
        XCTAssertEqual(raw("7 / 3"), "2.3333333333")
    }

    func testEngineDispatchModuloAndPercent() async {
        let mod = await runHardened("10 % 3")
        XCTAssertEqual(mod, ["1"])
        let seven = await runHardened("7%3")
        XCTAssertEqual(seven, ["1"])
        let pct = await runHardened("50 is what % of 200")
        XCTAssertEqual(pct.first, "50 is 25% of 200")
        let of = await runHardened("20% of 150")
        XCTAssertEqual(of, ["30"])
    }

    // 1
    func testModuloWholeNumbersExact() {
        XCTAssertEqual(mathTitle("1e15 % 7"), "6")
        XCTAssertEqual(mathTitle("2^53 % 3"), "2")
        XCTAssertEqual(mathTitle("1e16 % 7"), "4")
        XCTAssertEqual(mathTitle("1e200 % 3e-150"), "1e-150")
        XCTAssertEqual(mathTitle("0.3 % 0.1"), "0")
        XCTAssertEqual(mathTitle("10 % 3"), "1")
    }

    // 8
    func testHexLiteralPrecision() {
        XCTAssertEqual(mathTitle("0x20000000000001 - 0x20000000000000"), "1")
        XCTAssertEqual(mathTitle("0x10 + 5"), "21")
    }

    func testModuloKeepsRealRemainders() {
        XCTAssertEqual(mathBinary("1e15 % 0.3"), "0.1")
        XCTAssertEqual(mathBinary("1000000000000.001 % 0.1"), "0.001")
        XCTAssertEqual(mathBinary("0.3 % 0.1"), "0")
        XCTAssertEqual(mathBinary("7.5 % 2"), "1.5")
        XCTAssertEqual(mathBinary("1e200 % 3e-150"), "1e-150")
    }

    func testModuloExact() {
        XCTAssertEqual(firstEngine("2000000000001 % 10"), "1")
        XCTAssertEqual(firstEngine("10 % 3"), "1")
        XCTAssertEqual(firstEngine("0.3 % 0.1"), "0")
        XCTAssertEqual(firstEngine("1.5 % 1"), "0.5")
    }

    func testHexLiteralsAndInverseTrig() {
        XCTAssertEqual(firstEngine("0x10 + 5"), "21")
        XCTAssertEqual(firstEngine("0xff * 2"), "510")
        XCTAssertEqual(firstEngine("asin(1)"), "1.57")
        XCTAssertEqual(firstEngine("acos(1)"), "0")
        XCTAssertEqual(firstEngine("atan(1) * 4"), "3.14")
        XCTAssertEqual(firstEngine("asin(2)"), "Invalid input")
    }

    func testSumsPastTheDoubleRangeKeepTheirMagnitude() {
        assertTitle([
            ("5 % (1e308+1e308)", "5"), ("-5 % (-1e308-1e308)", "-5"),
            ("sqrt(1e308+1e308)", "1.414213562e+154"), ("log(1e308+1e308)", "308.3"),
            ("(1e308+1e308)^-1", "5e-309"), ("1/(1e308+1e308)", "5e-309"),
            ("ln(exp(1000))", "1,000"), ("exp(1000)/exp(999)", "2.72")
        ])
    }

    func testModuloKeepsTypedOperandDigits() {
        XCTAssertEqual(item("1e23 % 1000000000000001")?.title, "999,999,900,000,001")
        XCTAssertEqual(item("2^64 % 0.7")?.title, "0.6")
        XCTAssertEqual(item("2^64 % 10")?.title, "6")
        XCTAssertEqual(item("1e23 % 3")?.title, "1")
        XCTAssertEqual(item("0.3 % 0.1")?.title, "0")
        XCTAssertEqual(item("1e15 % 0.3")?.title, "0.1")
    }

    func testWideBinaryIntegerRemainder() {
        XCTAssertEqual(round2Run("2^65 % 2^64").first?.title, "0")
        XCTAssertEqual(round2Run("-2^65 % 2^64").first?.title, "0")
    }

    func testRemainderKeepsTypedIntegerDigits() {
        XCTAssertEqual(titleWide("9007199254740993 % 2"), "1")
        XCTAssertEqual(titleWide("-9007199254740993 % 2"), "-1")
        XCTAssertEqual(titleWide("9007199254740993 % 10"), "3")
    }

    func testNeighbouringBehaviourUnchanged() {
        XCTAssertEqual(titleWide("1e-300 / 1e-400"), "1e+100")
        XCTAssertEqual(titleWide("2^64 % 10"), "6")
        XCTAssertEqual(titleWide("1e23 % 3"), "1")
        XCTAssertEqual(titleWide("100 + 20% * 50"), "110")
        XCTAssertEqual(titleWide("20 + 10%"), "22")
        XCTAssertEqual(titleWide("50% of 80"), "40")
    }

    func testRemainderOfUInt64MaxDoesNotTrap() {
        XCTAssertEqual(round2Run("18446744073709551615 % 10").first?.title, "5")
        XCTAssertEqual(round2Run("-18446744073709551615 % 10").first?.title, "-5")
    }

    func testRoundedRightOperandSkipsExactPath() {
        XCTAssertEqual(round2Run("9007199254740993 % 9007199254740993").first?.title, "0")
    }

    func testModuloWithHugeQuotient() {
        XCTAssertEqual(mathSci("1e30 % 0.1"), "0")
        XCTAssertEqual(mathSci("1e200 % 3e-150"), "1e-150")
        XCTAssertEqual(mathSci("1e30 % 0.7"), "0.3")
        XCTAssertEqual(mathSci("-1e30 % 0.7"), "-0.3")
        XCTAssertEqual(mathSci("0.3 % 0.1"), "0")
    }

    func testHexSumsStayExactThroughOverflow() {
        XCTAssertEqual(mathSci("0x7FFFFFFFFFFFFFFF+0x1-0x7FFFFFFFFFFFFFFF"), "1")
        XCTAssertEqual(mathSci("0x1 + 0x2"), "3")
    }

    func testHexSumRawCopyIsExact() {
        XCTAssertEqual(raw("0x20000000000000 + 0x1"), "9007199254740993")
        XCTAssertEqual(raw("0x1 + 0x2"), "3")
    }

    func testExactHexSumTitleMatchesCopy() {
        let row = firstHuge("0xFFFFFFFFFFFFFFFF - 0xFFFFFFFFFFFFFFFE")
        XCTAssertEqual(row?.title, "1")
        XCTAssertEqual(row?.mods?.cmd?.arg, "1")
    }

    func testModuloAboveTwoToFiftyThreeUsesDecimalDigits() {
        XCTAssertEqual(mathModulo("1e23 % 3"), "1")
        XCTAssertEqual(mathModulo("1e23 % 7"), "5")
        XCTAssertEqual(mathModulo("1e16 % 7"), "4")
        XCTAssertEqual(mathModulo("2^53 % 3"), "2")
        XCTAssertEqual(mathModulo("-1e23 % 7"), "-5")
    }

    func testLargeAmountsKeepCents() {
        XCTAssertEqual(mathModulo("123456789012345.67 + 0"), "123,456,789,012,345.67")
        XCTAssertEqual(mathModulo("99999999999999.99 + 0"), "99,999,999,999,999.99")
        XCTAssertEqual(mathModulo("12345678901234.56 + 0.01"), "12,345,678,901,234.57")
        XCTAssertEqual(NumberFormat.plain(-6995.039999999999, decimals: 12), "-6995.04")
        XCTAssertEqual(mathModulo("0.1 + 0.2"), "0.3")
        XCTAssertEqual(mathModulo("999999999999999 + 1"), "1e+15")
    }

    func testLargeAmountNoiseBelowACentIsSnapped() {
        XCTAssertEqual(NumberFormat.plain(11_000_000_000_000.002, decimals: 12), "11000000000000")
        XCTAssertEqual(NumberFormat.plain(123_456_789_012_345.67, decimals: 2), "123456789012345.67")
    }

    func testModuloOfExactIntegersBeyondFifteenDigits() {
        XCTAssertEqual(item("2^64 % 10")?.title, "6")
        XCTAssertEqual(item("2^60 % 7")?.title, "1")
        XCTAssertEqual(item("2^63 % 1000")?.title, "808")
        XCTAssertEqual(item("1e23 % 3")?.title, "1")
        XCTAssertEqual(item("-1e23 % 7")?.title, "-5")
    }

    func testCentsFinerThanPrecisionAreDropped() {
        XCTAssertEqual(item("1e15/7")?.title, "142,857,142,857,142.8")
        XCTAssertEqual(item("2^47 + 0.5")?.title, "140,737,488,355,328.5")
        XCTAssertEqual(item("2^48 + 0.25")?.title, "281,474,976,710,656.25")
        XCTAssertEqual(item("1e13/7")?.title, "1,428,571,428,571.43")
        XCTAssertEqual(item("10/3")?.title, "3.33")
    }
}

extension MathExactTests {
    func testLastPlaceOfOrdinaryResultsIsKept() {
        XCTAssertEqual(round2Run("(1,234.5 - 12345678901234567) / 344.01").first?.title, "-35,887,558,214,102.3")
    }
}
