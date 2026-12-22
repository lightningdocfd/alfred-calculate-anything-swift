import XCTest
@testable import CalcCore

/// Results and intermediates beyond or near the edges of the Double range.
final class MathRangeTests: XCTestCase {
    private func titleEdge(_ query: String, _ env: [String: String] = [:]) -> String? {
        round2Run(query, Settings(environment: env)).first?.title
    }
    private func check(_ cases: [(String, String)], line: UInt = #line) {
        for (query, expected) in cases { XCTAssertEqual(titleEdge(query), expected, query, line: line) }
    }
    // MARK: review findings

    private func plainDomainError(_ query: String, line: UInt = #line) {
        let item = round2Run(query).first
        XCTAssertEqual(item?.title, "Invalid input", query, line: line)
        XCTAssertFalse(item?.subtitle.contains("Result is") ?? true, query, line: line)
    }
    private func run(_ q: String, _ s: Settings = Settings()) -> [AlfredItem] {
        final class Box: @unchecked Sendable { var value: [AlfredItem] = [] }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let ctx = Context(settings: s, dataDir: URL(fileURLWithPath: "/tmp"))
        Task.detached { box.value = await Engine(tools: DefaultEngine.tools(settings: s)).run(q, context: ctx).items; done.signal() }
        done.wait()
        return box.value
    }
    private func firstEngine(_ q: String, _ s: Settings = Settings()) -> String? { run(q, s).first?.title }
    private func assertTitleTiny(_ cases: [(String, String)], line: UInt = #line) {
        for (query, title) in cases { XCTAssertEqual(firstTiny(query)?.title, title, query, line: line) }
    }
    private func assertTitleRanged(_ cases: [(String, String)], line: UInt = #line) {
        for (query, title) in cases { XCTAssertEqual(rows(query).first?.title, title, query, line: line) }
    }
    private func assertRange(_ cases: [(String, Bool)], line: UInt = #line) {
        for (query, large) in cases {
            let item = rows(query).first
            XCTAssertEqual(item?.title, "Invalid input", query, line: line)
            XCTAssertEqual(item?.subtitle, large ? "Result is too large" : "Result is too small", query, line: line)
        }
    }
    private func itemDepth(_ query: String) -> AlfredItem? { round2Run(query).first }
    private func titleWide(_ query: String) -> String? { round2Run(query).first?.title }
    private func units(_ query: String) -> [AlfredItem]? { miscBlockingEvaluate(UnitsTool(), query, Settings()) }
    private func firstHuge(_ query: String) -> AlfredItem? { round2Run(query).first }
    private func firstBoundary(_ query: String) -> String? { round2Run(query).first?.title }
    private func itemOverflow(_ query: String, _ settings: Settings = Settings()) -> AlfredItem? {
        round2Run(query, settings).first
    }
    private func pct(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? { miscBlockingEvaluate(PercentageTool(), q, s) }
    private func vat(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? { miscBlockingEvaluate(VatTool(), q, s) }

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
            ("1e-200 (1e-200)", false), ("1/(1/10^400)", true),
            ("1e308 + 1e308", true), ("exp(1000)", true), ("exp(-1000)", false), ("171!", true), ("3^100000 % 7", true),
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

    func testMantissaThatRoundsToZeroDoesNotTrap() {
        let tiny = "0." + String(repeating: "0", count: 323)
        XCTAssertEqual(round2Run(tiny + "1e633+0").first?.subtitle, "Result is too large")
        check([(tiny + "1e424 * 1", "1e+100"), (tiny + "0e633 + 1", "1"), (tiny + "25e633 / 1e300", "2,500,000,000")])
    }

    func testNegativeOverflowToFractionalPowerIsPlain() {
        for query in ["(-1e308 - 1e308)^0.5", "(-1e308 - 1e308)^-0.5", "(-1e308 - 1e308)^(1/3)"] { plainDomainError(query) }
        XCTAssertEqual(round2Run("(-1e308 - 1e308)^2").first?.subtitle, "Result is too large")
        check([("(1e308 + 1e308)^0.5", "1.414213562e+154"), ("2^1e-400", "1"), ("exp(1e-400)", "1")])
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
        check([("sqrt(1e308 + 1e308)", "1.414213562e+154")])
        XCTAssertEqual(round2Run("2^-1e400").first?.subtitle, "Result is too small")
        XCTAssertEqual(round2Run("exp(-1e400)").first?.subtitle, "Result is too small")
    }

    func testHugeUnitOutputScientific() {
        let t = firstEngine("1e200 km to mm") ?? ""
        XCTAssertTrue(t.contains("e"), t)
        XCTAssertLessThan(t.count, 30)
        XCTAssertTrue((firstEngine("1e200 mb to kb") ?? "").contains("e"))
    }

    func testFunctionsNearZero() {
        assertTitleTiny([
            ("sin(1e-320)", "1e-320"), ("tan(1e-320)", "1e-320"), ("asin(1e-320)", "1e-320"), ("atan(-1e-320)", "-1e-320"),
            ("cos(1e-400)", "1"), ("exp(1e-400)", "1"), ("2^(1e-400)", "1"), ("acos(1e-400)", "1.57"),
            ("floor(-1e-400)", "-1"), ("ceil(1e-400)", "1"), ("round(1e-400)", "0"), ("atan(1e400)", "1.57")
        ])
        for query in ["sin(1e-400)", "abs(-1e-400)", "exp(-1000)"] {
            XCTAssertEqual(firstTiny(query)?.subtitle, "Result is too small", query)
        }
    }

    func testTinyAddendsAndAstronomicalModuli() {
        assertTitleTiny([
            ("1e-400 + 1", "1"), ("1 - 1e-400", "1"), ("1e-400 - 1", "-1"), ("1e-1000 + 1", "1"), ("1 + 1/(10^400)", "1"),
            ("5 % 10^(10^400)", "5"), ("-5 % -(10^(10^400))", "-5"), ("5 % exp(1e300)", "5"), ("5 % 3001!", "5"),
            ("5 % 10^(10^20)", "5")
        ])
        for query in ["5 % (10^(10^400) - 10^(10^400))", "1e-400 + 0"] {
            XCTAssertEqual(firstTiny(query)?.title, "Invalid input", query)
        }
    }

    func testTinyPowersOfZeroAndNegatives() {
        assertTitleTiny([("0^(1e-400)", "0"), ("(-8)^(1e-400)", "Invalid input")])
        XCTAssertEqual(firstTiny("(-8)^(1e-400)")?.subtitle.contains("Result is"), false)
    }

    func testPercentagesOfTinyNumbersKeepTheirDigits() {
        assertTitleTiny([
            ("1e-323% of 1e308", "1e-17"), ("1e-400% of 1e308", "1e-94"), ("1e308 is 1e-320% of what", "Invalid input"),
            ("1e-320 + 10%", "1.1e-320"), ("10% off 1e-320", "9e-321"), ("20% of 150", "30")
        ])
    }

    func testPowersOfOutOfRangeValues() {
        assertRange([
            ("exp(1000)^-1", false), ("3001!^-2", false),
            ("exp(-1000)^-1", true), ("(1e308+1e308)^-(10^400)", false), ("(1e308+1e308)^2", true),
            ("1e-400 + 1e400", true), ("2^-(10^400)", false)
        ])
        assertTitleRanged([("(1e308+1e308)^0", "1"), ("(1e308+1e308)^-1", "5e-309"), ("(-1e308-1e308)^-1", "-5e-309")])
    }

    func testTinyTypedNumbersKeepTheirDigits() {
        assertTitleRanged([
            ("1e-320", "1e-320"), ("1.23456789e-320", "1.23456789e-320"), ("-1e-320", "-1e-320"),
            ("1.23456789012345e-320*1e20", "1.23456789e-300"), ("1e-310+0", "1e-310"), ("1e-320+1e-320", "2e-320"),
            ("1e-320-1e-320", "0"), ("1e-320 % 5", "1e-320"), ("sqrt(1.6e-319)", "4e-160"), ("(4e-320)^0.5", "2e-160"),
            ("1e-320 * 100%", "1e-320"), ("0." + String(repeating: "0", count: 319) + "1 * 1", "1e-320"),
            ("1/(1e308*10)", "1e-309")
        ])
        XCTAssertEqual(rows("1.23456789012345e-320").first?.mods?.cmd?.arg, "1.23456789012345e-320")
    }

    func testModuloByHugeNumber() {
        assertTitleRanged([("5 % 10^400", "5"), ("-5 % 1e400", "-5"), ("5 % -(10^400)", "5")])
        assertRange([("10^40000 % 5", true), ("5 % 10^-400", false), ("5 % (exp(1000) - exp(1000))", true)])
        assertTitleRanged([("5 % (10^400 - 10^400)", "Cannot divide by zero")])
    }

    func testImplicitProductUnderflowIsTooSmall() {
        for query in ["1e-200(1e-200)", "(1e-200)(1e-200)", "1e-200 (1e-200)"] {
            XCTAssertEqual(itemDepth(query)?.subtitle, "Result is too small", query)
        }
        XCTAssertEqual(itemDepth("(1e200)(1e200)")?.subtitle, "Result is too large")
        XCTAssertEqual(itemDepth("2(3)")?.title, "6")
        XCTAssertEqual(itemDepth("0(5)")?.title, "0")
    }

    func testOutOfRangeLiteralOperandUsesTheQuotientRange() {
        XCTAssertEqual(itemDepth("1e-300 / 1e-400")?.title, "1e+100")
        XCTAssertEqual(itemDepth("1e300 / 1e400")?.title, "1e-100")
        XCTAssertEqual(itemDepth("1e300 * 1e-400")?.title, "1e-100")
        XCTAssertEqual(itemDepth("-2e-300 / 1e-400")?.title, "-2e+100")
        XCTAssertEqual(itemDepth("0 / 1e-400")?.title, "0")
        XCTAssertEqual(itemDepth("1 / 1e-1000")?.subtitle, "Result is too large")
        XCTAssertEqual(itemDepth("1/1e400")?.subtitle, "Result is too small")
        XCTAssertEqual(itemDepth("1e-300 / 1e-400 * 1e300")?.subtitle, "Result is too large")
        XCTAssertEqual(itemDepth("1e300 / 1e-400^2")?.subtitle, "Result is too large")
    }

    func testWideLiteralWithSignOrParentheses() {
        for (query, expected) in [
            ("1e300 * -1e-400", "-1e-100"), ("1e-300 / -1e-400", "-1e+100"),
            ("1e300 * + 1e-400", "1e-100"), ("1e300 * (1e-400)", "1e-100"),
            ("1e300 * ( 1e-400 ) * 2", "2e-100"),
        ] {
            XCTAssertEqual(round2Run(query).first?.title, expected, query)
        }
    }

    func testModuloAfterWideLiteralAndPercentSuffix() {
        XCTAssertEqual(round2Run("1e300 * 1e-400 % 7").first?.title, "1e-100")
        XCTAssertEqual(round2Run("1e300 * 1e-400%").first?.title, "1e-102")
        XCTAssertEqual(round2Run("1e300 * 1e-400% + 1").first?.title, "1")
    }

    func testPercentSuffixOnWideLiteral() {
        XCTAssertEqual(titleWide("1e300 * 1e-400%"), "1e-102")
        XCTAssertEqual(titleWide("1e300 * 1e-400% + 1"), "1")
        XCTAssertEqual(titleWide("1e-300 / 1e-400%"), "1e+102")
    }

    func testImplicitFactorAfterParenthesisedWideLiteral() {
        XCTAssertEqual(titleWide("1e300 * (1e-400)(2)"), "2e-100")
    }

    func testCompoundPercentOfUsesOverflowAwareProduct() {
        XCTAssertEqual(titleWide("1e-323% of 1e308 + 0"), "1e-17")
    }

    func testWideMantissaCombinesExponentsFirst() {
        XCTAssertEqual(titleWide("1e300 * 10000000000e-400"), "1e-90")
    }

    func testLargestFiniteStaysFinite() {
        let row = units("1.7976931348623157e308 m to m")?.first
        XCTAssertEqual(row?.valid, true)
        XCTAssertFalse(row?.title.contains("inf") ?? true, row?.title ?? "")
        XCTAssertEqual(Double(row?.mods?.cmd?.arg ?? ""), 1.7976931348623157e308)
    }

    func testCopyOfLargestDoubleStaysFinite() {
        let items = round2Run("1.7976931348623157e308+0")
        XCTAssertEqual(items.first.flatMap { Double($0.arg) }?.isFinite, true)
        XCTAssertEqual(items.first?.mods?.cmd.flatMap { Double($0.arg) }?.isFinite, true)
    }

    func testOverflowingLiteralIsInvalidInput() {
        XCTAssertEqual(firstHuge("1e1000 + 1")?.title, "Invalid input")
        XCTAssertEqual(firstHuge("2 * 1e309")?.title, "Invalid input")
        XCTAssertEqual(firstHuge("1e-1000 + 1")?.title, "1")
    }

    func testHugeFahrenheitToCelsius() {
        XCTAssertEqual(firstHuge("1e308 f to c")?.title.hasPrefix("5.555555556e+307"), true)
        XCTAssertEqual(firstHuge("212 f to c")?.title, "100 c")
        XCTAssertEqual(firstHuge("100 c to f")?.title, "212 f")
    }

    func testInfinitePowerIntermediateIsInvalid() {
        XCTAssertEqual(firstBoundary("1 + 17/(45^256)"), "1")
        XCTAssertEqual(firstBoundary("1 + 1/(10^400)"), "1")
        XCTAssertEqual(firstBoundary("2^10"), "1,024")
        XCTAssertEqual(firstBoundary("1 + 2^-2000"), "1")
    }

    func testOverflowSaysTooLarge() {
        for query in ["1e308*10", "10^400", "-1e308*10", "2**2000", "1e1000 + 1", "exp(1000)", "171!", "(-10)^401"] {
            XCTAssertEqual(itemOverflow(query)?.title, "Invalid input", query)
            XCTAssertEqual(itemOverflow(query)?.subtitle, "Result is too large", query)
            XCTAssertEqual(itemOverflow(query)?.valid, false, query)
        }
    }

    func testDividingByAnOverflowSaysTooSmall() {
        for query in ["1/10^400", "1/1e1000", "5 / (2 * 10^400)"] {
            XCTAssertEqual(itemOverflow(query)?.title, "Invalid input", query)
            XCTAssertEqual(itemOverflow(query)?.subtitle, "Result is too small", query)
        }
        XCTAssertEqual(itemOverflow("1/(1/10^400)")?.subtitle, "Result is too large")
    }

    func testSubtitlesAreLocalised() {
        func subtitle(_ query: String, _ language: String) -> String? {
            let ctx = Context(strings: Strings.load(language), dataDir: URL(fileURLWithPath: "/tmp"))
            return MathTool().result(for: query, context: ctx)?.first?.subtitle
        }
        XCTAssertEqual(subtitle("10^400", "es_ES"), "El resultado es demasiado grande")
        XCTAssertEqual(subtitle("1/10^400", "es_ES"), "El resultado es demasiado pequeño")
        XCTAssertEqual(subtitle("10^400", "sv_SE"), "Resultatet är för stort")
        XCTAssertEqual(subtitle("1/10^400", "sv_SE"), "Resultatet är för litet")
    }

    func testUnderflowIsNotDivisionByZero() {
        for query in ["1 / 1e-1000", "1/0.1^400", "1/10^-400"] {
            XCTAssertEqual(itemDepth(query)?.title, "Invalid input", query)
            XCTAssertEqual(itemDepth(query)?.subtitle, "Result is too large", query)
        }
        for query in ["10^-400", "1/exp(1000)", "1/10^400", "exp(-1000)", "1e-200 * 1e-200", "1e-300 / 1e300"] {
            XCTAssertEqual(itemDepth(query)?.title, "Invalid input", query)
            XCTAssertEqual(itemDepth(query)?.subtitle, "Result is too small", query)
        }
        XCTAssertEqual(itemDepth("0 * 5")?.title, "0")
        XCTAssertEqual(itemDepth("0 / 5")?.title, "0")
        XCTAssertEqual(itemDepth("0^2")?.title, "0")
        XCTAssertEqual(itemDepth("1/0")?.title, "Cannot divide by zero")
    }

    func testSumOverflowIsTooLarge() {
        XCTAssertEqual(itemDepth("1 / (1e308+1e308)")?.title, "5e-309")
        XCTAssertEqual(itemDepth("1e308+1e308")?.subtitle, "Result is too large")
        XCTAssertEqual(itemDepth("-1e308-1e308")?.subtitle, "Result is too large")
        XCTAssertEqual(itemDepth("(1e308+1e308)-(1e308+1e308)")?.title, "0")
    }

    func testNonFiniteAndHugeValues() {
        let err = pct("1e300 % of 1e300")
        XCTAssertEqual(err?.count, 1)
        XCTAssertFalse(err?.first?.title.contains("inf") == true)
        XCTAssertEqual(err?.first?.valid, false)
        let big = pct("1e200 + 1e200%")?.first?.title ?? ""
        XCTAssertLessThan(big.count, 40, big)
        XCTAssertEqual(pct("50% of 1e300")?.first?.title, "5e+299")
        let tiny = pct("50% of 1e-20")?.first?.title ?? ""
        XCTAssertEqual(tiny, "5e-21")
        XCTAssertFalse((vat("vat 1e300")?.first?.title ?? "").count > 60)
        var huge = Settings(); huge.vatPercentage = 1e10
        let over = vat("vat 1e305", huge)
        XCTAssertEqual(over?.count, 1)
        XCTAssertEqual(over?.first?.valid, false)
    }
}

/// Values that cannot be computed report a range error instead of a guess.
extension MathRangeTests {
    private func top(_ query: String) -> String? { round2Run(query).first?.title }

    func testMeaninglessModulusIsAnError() {
        for query in ["5 % sin(3001!)", "5 % cos(exp(1e20))", "1e300 % sqrt(1.001^1000001)"] {
            XCTAssertEqual(top(query), "Invalid input", query)
        }
        for query in ["5 % (3001! * 1)", "5 % (1 * 3001!)", "5 % (3001! / 1)", "5 % abs(-3001!)", "5 % exp(3001!)", "5 % 3001!"] {
            XCTAssertEqual(top(query), "5", query)
        }
    }

    func testRootOfUnknownHugeValueIsNotGuessed() {
        for query in ["(10^1e400)^1e-400", "exp(1e400)^1e-400"] { XCTAssertEqual(top(query), "Invalid input", query) }
        for query in ["(-3001!)^(1e-400)", "(-exp(1e400))^1e-400"] {
            let item = round2Run(query).first
            XCTAssertEqual(item?.title, "Invalid input", query)
            XCTAssertFalse(item?.subtitle.contains("Result is") ?? true, query)
        }
    }

    func testHugeExponentialsKeepTheirDigits() {
        var precise = Settings()
        precise.decimals = 8
        for query in ["exp(1e14)/exp(1e14-1)", "exp(1e10)/exp(1e10-1)"] {
            XCTAssertEqual(round2Run(query, precise).first?.title, "2.71828183", query)
        }
        XCTAssertEqual(round2Run("exp(1e10/3)/exp(1e10/3-1)", precise).first?.title, "2.71828183")
        XCTAssertEqual(round2Run("10^(1e14+0.1) / 10^1e14", precise).first?.title, "1.25892541")
        for query in ["exp(1e17)/exp(1e17-1)", "exp(1e14*sin(1))/exp(1e14*sin(1)-1)"] {
            XCTAssertEqual(top(query), "Invalid input", query)
        }
    }

    func testTinyAndHugeSums() {
        XCTAssertEqual(top("5e-324 + 2e-324"), "7e-324")
        XCTAssertEqual(top("1e-324 + 3e-324"), "4e-324")
        XCTAssertEqual(top("(1e308+1e308) - 1e308"), "1e+308")
        XCTAssertEqual(top("1e400 - 1e400"), "0")
        XCTAssertEqual(top("5 % ((1e308+1e308)-1e308-1e308)"), "Cannot divide by zero")
    }

    func testStrandedNumberAfterParentheses() {
        XCTAssertNil(top("(2) 3"))
        XCTAssertNil(top("(2+3) 5"))
        XCTAssertEqual(top("(2)(3) 5"), "Invalid input")
    }
}

/// Steps outside the Double range keep about 37 digits and an error bound; digits past the bound are never shown.
extension MathRangeTests {
    func testLogarithmsAndRatiosPastAMillionDigits() {
        check([
            ("ln(exp(1234567.5))", "1,234,567.5"), ("log(10^2000000.5)", "2,000,000.5"), ("exp(1e6+0.5)/exp(1e6)", "1.65"),
            ("10^1000001.5/10^1000001", "3.16"), ("3001!/3000!", "3,001"), ("log(3001!)", "9,134.1"), ("100000 % log(3001!)", "8,659.05"),
        ])
    }

    func testModulusOfKnownSize() {
        check([
            ("5 % sqrt(3001!)", "5"), ("5 % sqrt(9^9^9)", "5"), ("5 % (1.0008^1000001)", "5"), ("5 % sqrt(9^9^9^9)", "5"),
            ("5.5 % exp(3001!/10^12000)", "0.5"), ("5.5 % exp(1/3001!)", "0.5"),
        ])
        for query in ["5 % (9^9^9^9 / 9^9^9^9)", "5 % exp(9^9^9^9 / 9^9^9^9)", "5 % (9^9^9^9 - 9^9^9^9)"] { XCTAssertEqual(titleEdge(query), "Invalid input", query) }
    }

    func testCancellingHugeSums() {
        check([
            ("((1e400+1.23e388)-1e400)/1e386", "123"), ("(1e400 + 1e389 - 1e400)/1e383", "1,000,000"), ("((2^1100+2^1062)-2^1100)/2^1062", "1"),
            ("1e400 - 1e400", "0"), ("exp(1000)/exp(999) - e", "0"),
        ])
        // the second term lies below the last digit kept
        for query in ["((10^40000+1)-10^40000)/1", "((exp(1000)+1)-exp(1000))/1", "((exp(1000)+1e380)-exp(1000))/1e380", "((sin(1)*1e400+1e380)-sin(1)*1e400)/1e380"] {
            XCTAssertEqual(titleEdge(query), "Invalid input", query)
        }
    }

    func testRawCopyHasOnlyReliableDigits() {
        let raw = round2Run("exp(1e4*sin(1))/exp(1e4*sin(1)-1)").first?.mods?.cmd?.arg
        XCTAssertEqual(raw.flatMap(Double.init) ?? 0, M_E, accuracy: 1e-9)
        XCTAssertLessThan(raw?.count ?? 99, 15)
    }

    func testFactorialsOfLargeNumbers() {
        check([("1e12!/(1e12-1)!", "1,000,000,000,000"), ("log(1e6!)", "5,565,708.92"), ("1001!/1000!", "1,001"), ("30! % 7", "0")])
    }

    func testDroppedTermIsNotReadAsZero() {
        for query in ["(1e300+pi)-1e300", "3^100000 % 7", "1e300 % pi", "floor((3^1000000+1000!)-3^1000000)"] { XCTAssertEqual(titleEdge(query), "Invalid input", query) }
        check([
            ("20! + 3^0.5 - 20!", "1.73"), ("1e20 % 0.5^0.5", "0.12"), ("1e20 % 9.999e-320", "1e-320"), ("2^200 % 7", "4"), ("1e300 % 7", "1"),
            ("5 + 1e-400 - 5", "0"), ("pi + 3.7 % 1e-330", "3.14"), ("1e305*pi - 1e305*pi", "0"),
        ])
    }
}
