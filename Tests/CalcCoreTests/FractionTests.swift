import XCTest
@testable import CalcCore

/// Fraction conversion and fraction arithmetic.
final class FractionTests: XCTestCase {
    private func title(_ query: String, _ env: [String: String] = [:]) -> String? {
        round2Run(query, Settings(environment: env)).first?.title
    }
    private func check(_ cases: [(String, String)], line: UInt = #line) {
        for (query, expected) in cases { XCTAssertEqual(title(query), expected, query, line: line) }
    }
    private func f(_ q: String) -> [String]? { titlesFinance(FractionTool(), q) }
    private func run(_ q: String, _ s: Settings = Settings()) -> [AlfredItem] {
        final class Box: @unchecked Sendable { var value: [AlfredItem] = [] }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let ctx = Context(settings: s, dataDir: URL(fileURLWithPath: "/tmp"))
        Task.detached { box.value = await Engine(tools: DefaultEngine.tools(settings: s)).run(q, context: ctx).items; done.signal() }
        done.wait()
        return box.value
    }
    private func firstEngine(_ q: String, _ s: Settings = Settings()) -> String? { run(q, s).first?.title }
    private func assertRange(_ cases: [(String, Bool)], line: UInt = #line) {
        for (query, large) in cases {
            let item = rows(query).first
            XCTAssertEqual(item?.title, "Invalid input", query, line: line)
            XCTAssertEqual(item?.subtitle, large ? "Result is too large" : "Result is too small", query, line: line)
        }
    }
    private let fixedNow = Date(timeIntervalSince1970: 1_795_447_845)
    private func items(_ query: String, _ settings: Settings = Settings(), language: String = "en_EN") async
        -> [AlfredItem] {
        let ctx = Context(settings: settings, strings: Strings.load(language), rates: StubRatesWorkflow(),
                          now: fixedNow, dataDir: URL(fileURLWithPath: NSTemporaryDirectory()))
        return await Engine(tools: DefaultEngine.tools(settings: settings)).run(query, context: ctx).items
    }
    private func titlesWorkflow(_ query: String, _ settings: Settings = Settings()) async -> [String] {
        await items(query, settings).map(\.title)
    }
    private func firstSignedFraction(_ query: String) -> AlfredItem? { round2Run(query).first }
    private func titlesExtreme(_ tool: Tool, _ query: String) -> [String] {
        miscBlockingEvaluate(tool, query, Settings())?.map(\.title) ?? []
    }
    private func firstRaw(_ query: String, _ settings: Settings = Settings()) -> String? {
        round2Run(query, settings).first?.title
    }
    private func fracMixed(_ query: String) -> String? { miscBlockingEvaluate(FractionTool(), query, Settings())?.first?.title }
    private func fracExponent(_ query: String) -> [AlfredItem]? { miscBlockingEvaluate(FractionTool(), query, Settings()) }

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

    func testArithmetic() {
        XCTAssertEqual(f("1/3 + 1/4")?.first, "7/12")
        XCTAssertEqual(f("1 1/2 * 3"), ["9/2", "4 1/2", "4.5"])
        XCTAssertEqual(f("frac 3/4 / 1/2")?.first, "3/2")
        XCTAssertEqual(f("1/2 / 1/4"), ["2"])
        XCTAssertNil(f("10 / 4"))   // spaced division of plain numbers stays with the math tool
        XCTAssertEqual(f("1/2 - 3/4")?.first, "-1/4")
        XCTAssertEqual(f("(1/2 + 1/3) * 6"), ["5"])
        XCTAssertEqual(f("3/4 of 80"), ["60"])
    }

    func testConversions() {
        XCTAssertEqual(f("0.75 to fraction")?.first, "3/4")
        XCTAssertEqual(f("simplify 6/8")?.first, "3/4")
        XCTAssertEqual(f("0.3333333 to fraction")?.last, "≈ 1/3")
        XCTAssertEqual(f("frac 10/4")?.first, "5/2")
    }

    func testNotMine() {
        XCTAssertNil(f("10/4"))
        XCTAssertNil(f("1/2/2026 + 1/2"))
        XCTAssertNil(f("1/2 + 1/3 cm"))
        XCTAssertNil(f("2 + 3"))
    }

    func testReviewFixes() {
        XCTAssertNil(f("fraction " + String(repeating: "-", count: 1500) + "1/2"))
        XCTAssertNil(f(String(repeating: "(", count: 100) + "1/2 + 1/3" + String(repeating: ")", count: 100)))
        XCTAssertNil(f("0x10/2 + 1/4"))
        XCTAssertNil(f("999999999999999/7 * 999999999999999/11"))
        var comma = Settings(); comma.decimalSeparator = ","
        XCTAssertNil(titlesFinance(FractionTool(), "1.000 + 1/2 + 1/2", comma))
        XCTAssertEqual(titlesFinance(FractionTool(), "0,75 to fraction", comma)?.first, "3/4")
        XCTAssertEqual(f("0.333333 to fraction")?.last, "≈ 1/3")
        XCTAssertEqual(f("2 x 3/4 + 1/4")?.first, "7/4")
    }

    func testErrors() {
        XCTAssertEqual(f("1/0 + 1/2"), ["Cannot divide by zero"])
        XCTAssertEqual(f("frac 1/2 / 0/1"), ["Cannot divide by zero"])
        XCTAssertEqual(f("frac 99999999999/3 * 99999999999/7"), ["Invalid input"])
        XCTAssertNil(f("99999999999/3 * 99999999999/7"))
    }

    func testFractionOverflowSafe() {
        XCTAssertEqual(firstEngine("frac 1/4000000000+1/4000000000"), "1/2000000000")
        XCTAssertEqual(firstEngine("1/3 + 1/6"), "1/2")
    }

    func testSpacedDivisionOfFractionLiterals() {
        XCTAssertEqual(firstEngine("1/2 / 1/4"), "2")
        XCTAssertEqual(firstEngine("10 / 4"), "2.5")
    }

    func testFractionOverflowSaysWhichWay() {
        assertRange([
            ("frac 1e20", true), ("frac 1e400", true), ("frac 1e99999", true), ("simplify 1e-20", false), ("frac 1e-400", false),
            ("frac 1e-99999", false), ("frac 10000000000 * 10000000000", true),
            ("frac 1/10000000000 * 1/10000000000", false),
            ("frac 9000000000000e6 + 9000000000000e6", true)
        ])
    }

    func testFractionNegativeApproximation() async {
        let result = await titlesWorkflow("frac -0.3333333")
        XCTAssertTrue(result.contains { $0.hasPrefix("≈ -1/3") }, "\(result)")
    }

    func testSignedFractionOperandsOfSpacedDivision() {
        XCTAssertEqual(firstSignedFraction("1/2 / -1/4")?.title, "-2")
        XCTAssertEqual(firstSignedFraction("-1/2 / 1/4")?.title, "-2")
        XCTAssertEqual(firstSignedFraction("10 / -2 1/2")?.title, "-4")
        XCTAssertEqual(firstSignedFraction("-1 1/2 / 3")?.title, "-1/2")
        XCTAssertEqual(firstSignedFraction("10 / -2")?.title, "-5")
        XCTAssertEqual(firstSignedFraction("1/2 / 1/4")?.title, "2")
    }

    func testExponentCancelsTrailingZerosBeforeScaling() {
        XCTAssertEqual(firstSignedFraction("frac 10e-19")?.title, "1/1000000000000000000")
        XCTAssertEqual(firstSignedFraction("frac 1.0e-18")?.title, "1/1000000000000000000")
        XCTAssertEqual(firstSignedFraction("frac 1000e-21")?.title, "1/1000000000000000000")
        XCTAssertEqual(firstSignedFraction("frac 120e-3")?.title, "3/25")
        XCTAssertEqual(firstSignedFraction("frac 0e-30")?.title, "0")
        XCTAssertEqual(firstSignedFraction("frac 1e-19")?.title, "Invalid input")
        XCTAssertEqual(firstSignedFraction("frac 1.5e-18")?.title, "3/2000000000000000000")
    }

    func testFractionExponentCancelsFactorsIndividually() {
        XCTAssertEqual(round2Run("frac 5e-19").first?.title, "1/2000000000000000000")
        XCTAssertEqual(round2Run("frac 2e-19").first?.title, "1/5000000000000000000")
        XCTAssertEqual(round2Run("frac 2.0e18").first?.title, "2000000000000000000")
    }

    func testSpacedMinusInFractionDivision() {
        XCTAssertEqual(round2Run("1/2 / - 1/4").first?.title, "-2")
    }

    func testFractionSumReducesBeforeOverflow() {
        let big = titlesExtreme(FractionTool(), "frac 1/4000000000000000000 + 1/6000000000000000000")
        XCTAssertEqual(big.first, "1/2400000000000000000")
        XCTAssertEqual(titlesExtreme(FractionTool(), "1/4 + 1/6").first, "5/12")
        XCTAssertEqual(titlesExtreme(FractionTool(), "1/6 - 1/4").first, "-1/12")
    }

    func testFractionOfTinyDecimalWithLeadingZero() {
        XCTAssertEqual(firstRaw("0.000000000000001 to fraction"), firstRaw(".000000000000001 to fraction"))
        XCTAssertNotNil(firstRaw("0.000000000000001 to fraction"))
    }

    func testSpacedDivisionOfMixedNumbers() {
        XCTAssertEqual(fracMixed("2 1/2 / 1 1/4"), "2")
        XCTAssertEqual(fracMixed("2 1/2 / 1/4"), "10")
        XCTAssertEqual(fracMixed("1/2 / 1 1/4"), "2/5")
        XCTAssertEqual(fracMixed("1/2 / 1/4"), "2")
        XCTAssertNil(fracMixed("10 / 4"))
        XCTAssertEqual(fracMixed("2 / 1 1/4 / 3"), "8/15")
    }

    func testScientificNotationInFractions() {
        XCTAssertEqual(fracExponent("frac 1e-5")?.first?.title, "1/100000")
        XCTAssertEqual(fracExponent("frac 2.5e3")?.first?.title, "2500")
        XCTAssertEqual(fracExponent("frac 1.5e-1")?.first?.title, "3/20")
        XCTAssertEqual(fracExponent("1e-3 to fraction")?.first?.title, "1/1000")
        for query in ["frac 1e-20", "frac 1e20", "frac 1e9999"] {
            XCTAssertEqual(fracExponent(query)?.first?.title, "Invalid input", query)
            XCTAssertEqual(fracExponent(query)?.first?.valid, false, query)
        }
        XCTAssertNil(fracExponent("1e-20 + 1/2"))
    }

    func testMixedNumberWithSpacedDivision() {
        XCTAssertEqual(firstSignedFraction("1 1/2 / 2")?.title, "3/4")
        XCTAssertEqual(firstSignedFraction("10 / 2 1/2")?.title, "4")
        XCTAssertEqual(firstSignedFraction("(1 1/2) / (1/2)")?.title, "3")
        XCTAssertEqual(firstSignedFraction("1/2 / 1/4")?.title, "2")
        XCTAssertEqual(firstSignedFraction("10 / 2")?.title, "5")
        XCTAssertEqual(firstSignedFraction("1 / 2")?.title, "0.5")
    }

    func testHugeExponentIsInvalid() {
        XCTAssertEqual(firstSignedFraction("frac 1e-99999")?.title, "Invalid input")
        XCTAssertEqual(firstSignedFraction("frac 1e99999")?.title, "Invalid input")
    }
}

extension FractionTests {
    private func top(_ query: String) -> AlfredItem? { round2Run(query).first }

    func testMixedNumberTimesThenSpacedDivision() {
        XCTAssertEqual(top("1 1/2 x 2 / 3")?.title, "1")
    }

    func testExponentLeadingZeros() {
        XCTAssertEqual(top("frac 1e00001")?.title, top("frac 1e1")?.title)
    }

    func testSpaceAfterPercentStaysModulo() {
        XCTAssertEqual(top("5% 1 1/2")?.title, top("5%1 1/2")?.title)
        XCTAssertEqual(top("5% 1/2 / 2/3")?.title, top("5%1/2 / 2/3")?.title)
    }

    func testOversizeOperandsThatCancelAreNotCalledTooLarge() {
        let item = top("frac 1e20 / 1e20")
        XCTAssertEqual(item?.title, "Invalid input")
        XCTAssertEqual(item?.subtitle, "")
        XCTAssertEqual(top("frac 1e20")?.subtitle, "Result is too large")
    }
}

extension FractionTests {
    func testDivisionInAnotherTermLeavesFractionsWhole() {
        for (query, expected) in [
            ("6 / 3 + 1 1/2 % 2/3", "2.17"), ("6/3 + 1 1/2 % 2/3", "2.17"), ("1 1/2 % 2/3 - 6 / 3", "-1.83"), ("6 ÷ 3 + 1 1/2 % 2/3", "2.17"),
            ("(6 / 3) + (1 1/2 % 2/3)", "2.17"), ("6 / 3 % 1/2 + 1 1/2 * sqrt(4)", "3"),
        ] { XCTAssertEqual(round2Run(query).first?.title, expected, query) }
    }

    func testOverflowOfDividedFractionsKeepsItsSubtitle() {
        for query in ["frac 1e19 / 1/100", "frac 1e19 / 1 1/100", "frac 1/100 * 1e25"] {
            XCTAssertEqual(round2Run(query).first?.subtitle, "Result is too large", query)
        }
        XCTAssertFalse(round2Run("frac 1e20 / 1e20").first?.subtitle.contains("Result is") ?? true)
    }
}
