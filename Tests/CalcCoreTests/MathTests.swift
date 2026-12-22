import XCTest
@testable import CalcCore

/// Arithmetic, functions, constants and result formatting.
final class MathTests: XCTestCase {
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
    private func runSci(_ q: String) -> [AlfredItem]? { miscBlockingEvaluate(MathTool(), q, Settings()) }
    private func titleSci(_ q: String) -> String? { runSci(q)?.first?.title }
    private func runPlain(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? {
        miscBlockingEvaluate(MathTool(), q, s)
    }
    private func titlePlain(_ q: String, _ s: Settings = Settings()) -> String? { runPlain(q, s)?.first?.title }
    private let fixedNow = Date(timeIntervalSince1970: 1_795_447_845)
    private func items(_ query: String, _ settings: Settings = Settings(), language: String = "en_EN") async
        -> [AlfredItem] {
        let ctx = Context(settings: settings, strings: Strings.load(language), rates: StubRatesWorkflow(),
                          now: fixedNow, dataDir: URL(fileURLWithPath: NSTemporaryDirectory()))
        return await Engine(tools: DefaultEngine.tools(settings: settings)).run(query, context: ctx).items
    }
    private func titles(_ query: String, _ settings: Settings = Settings()) async -> [String] {
        await items(query, settings).map(\.title)
    }
    private func mathSci(_ query: String, _ settings: Settings = Settings()) -> String? {
        miscBlockingEvaluate(MathTool(), query, settings)?.first?.title
    }
    private func firstRaw(_ query: String, _ settings: Settings = Settings()) -> String? {
        round2Run(query, settings).first?.title
    }
    private func raw(_ query: String, _ settings: Settings = Settings()) -> String? {
        round2Run(query, settings).first?.mods?.cmd?.arg
    }
    private func firstHuge(_ query: String) -> AlfredItem? { round2Run(query).first }
    private func firstLandmark(_ query: String) -> String? { round2Run(query).first?.title }
    private func item(_ query: String, _ settings: Settings = Settings()) -> AlfredItem? {
        round2Run(query, settings).first
    }
    private func vat(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? { miscBlockingEvaluate(VatTool(), q, s) }

    // 9
    func testGluedImplicitMultiplicationBindsTight() {
        XCTAssertEqual(mathTitle("1/2pi"), "0.16")
        XCTAssertEqual(mathTitle("2pi / 2pi"), "1")
        XCTAssertEqual(mathTitle("2pi"), "6.28")
        XCTAssertEqual(mathTitle("6/2(1+2)"), "9")
        XCTAssertEqual(mathTitle("10 / 2(5)"), "25")
        XCTAssertEqual(mathTitle("6 / 2 pi"), "9.42")
        XCTAssertEqual(mathTitle("1/2sin(0)"), "Cannot divide by zero")
    }

    func testGluedConstantStaysOutOfExponent() {
        XCTAssertEqual(mathBinary("2^3pi"), "25.13")
        XCTAssertEqual(mathBinary("2**3pi"), "25.13")
        XCTAssertEqual(mathBinary("2pi^2"), "19.74")
        XCTAssertEqual(mathBinary("2pi / 2pi"), "1")
        XCTAssertEqual(mathBinary("6/2(1+2)"), "9")
        XCTAssertEqual(mathBinary("4/2sqrt(4)"), "1")
    }

    func testImplicitMultiplication() {
        XCTAssertEqual(firstEngine("2pi"), "6.28")
        XCTAssertEqual(firstEngine("2(3+4)"), "14")
        XCTAssertEqual(firstEngine("3 sin(0)"), "0")
        XCTAssertEqual(firstEngine("2 sqrt(16)"), "8")
        XCTAssertEqual(firstEngine("(1+1)(2+2)"), "8")
        XCTAssertEqual(firstEngine("2 e"), "5.44")
        XCTAssertNil(runEngine("2e").first)
    }

    func testScientificLiterals() {
        XCTAssertEqual(titleSci("1.5e3"), "1,500")
        XCTAssertEqual(titleSci("2e-3"), "0.002")
        XCTAssertEqual(titleSci("1E5"), "100,000")
        XCTAssertEqual(titleSci("1.5e+3 + 1"), "1,501")
        XCTAssertEqual(titleSci("6.02e23 * 2"), "1.204e+24")
    }

    func testConstantAndExpStillWork() {
        XCTAssertEqual(titleSci("2 * e"), "5.44")
        XCTAssertEqual(titleSci("2e"), nil)
        XCTAssertEqual(titleSci("2 * exp(0)"), "2")
        XCTAssertEqual(titleSci("ln(e)"), "1")
        XCTAssertEqual(titleSci("2e + 1"), nil)
    }

    func testLargeAndSmallDisplay() {
        XCTAssertEqual(titleSci("10^15 + 0"), "1e+15")
        XCTAssertEqual(titleSci("10^14 + 0"), "100,000,000,000,000")
        XCTAssertEqual(titleSci("1 / 10^10"), "1e-10")
        XCTAssertEqual(titleSci("1 / 10^8"), "0.00000001")
        let item = runSci("6.02e23 * 2")?.first
        XCTAssertEqual(item?.arg, "1.204e+24")
        XCTAssertEqual(item?.mods?.cmd?.arg, "1.204e+24")
        XCTAssertEqual(runSci("1 / 10^10")?.first?.mods?.cmd?.arg, "1e-10")
    }

    func testFactorial() {
        XCTAssertEqual(titleSci("5!"), "120")
        XCTAssertEqual(titleSci("(3+2)!"), "120")
        XCTAssertEqual(titleSci("0! + 0"), "1")
        XCTAssertEqual(titleSci("3! + 4!"), "30")
        XCTAssertEqual(titleSci("2 * 3!"), "12")
        XCTAssertEqual(titleSci("20!"), "2.432902008e+18")
        XCTAssertTrue(titleSci("170!")?.contains("e+306") == true)
        XCTAssertEqual(titleSci("171!"), "Invalid input")
        XCTAssertEqual(titleSci("(-1)!"), "Invalid input")
        XCTAssertEqual(titleSci("2.5!"), "Invalid input")
        XCTAssertNil(titleSci("5 != 3"))
        XCTAssertNil(titleSci("hello!"))
        XCTAssertNil(titleSci("5"))
    }

    func testGoldenCases() {
        let t1 = titlePlain("10 + 5"), t2 = titlePlain("2 * 3"), t3 = titlePlain("10 / 4")
        let t4 = titlePlain("2 ^ 3"), t5 = titlePlain("sqrt(16)")
        XCTAssertEqual([t1, t2, t3, t4, t5], ["15", "6", "2.5", "8", "4"])
    }

    func testPrecedenceAndAssociativity() {
        let r = [titlePlain("2 + 3 * 4"), titlePlain("(2 + 3) * 4"), titlePlain("2 ^ 3 ^ 2"), titlePlain("-2 ^ 2"),
                 titlePlain("2 ^ -1"), titlePlain("10 - 4 - 3"), titlePlain("100 / 10 / 5"), titlePlain("--3 + 1"),
                 titlePlain("10 % 4"), titlePlain("2 * -3"), titlePlain("2 ** 3")]
        XCTAssertEqual(r, ["14", "20", "512", "-4", "0.5", "3", "2", "4", "2", "-6", "8"])
    }

    func testFunctionsAndConstants() {
        let r = [titlePlain("abs(-5) + 1"), titlePlain("round(2.6) + 0"), titlePlain("floor(2.9) + 0"), titlePlain("ceil(2.1) + 0"),
                 titlePlain("ln(e)"), titlePlain("log(1000)"), titlePlain("sin(0) + 1"), titlePlain("cos(0) * 2"),
                 titlePlain("pi * 2"), titlePlain("tan(0) + 5"), titlePlain("sqrt(2)")]
        XCTAssertEqual(r, ["6", "3", "2", "3", "1", "3", "1", "2", "6.28", "5", "1.41"])
        XCTAssertEqual(runPlain("pi * 2")?.first?.mods?.cmd?.arg, "6.2831853072")
    }

    func testSuffixes() {
        let r = [titlePlain("2k * 3"), titlePlain("1.5M + 0"), titlePlain("2B / 4"), titlePlain("1T / 1M"), titlePlain("3K"), titlePlain("2k")]
        XCTAssertEqual(r, ["6,000", "1,500,000", "500,000,000", "1,000,000", "3,000", "2,000"])
    }

    func testSeparators() {
        XCTAssertEqual(titlePlain("1,000 + 234.5"), "1,234.5")
        var s = Settings(); s.decimalSeparator = ","; s.thousandsSeparator = "."
        XCTAssertEqual(titlePlain("1.234,5 * 2", s), "2.469")
        XCTAssertEqual(titlePlain("0,5 + 0,25", s), "0,75")
    }

    func testErrors() {
        for q in ["1 / 0", "5 % 0", "1 / (2 - 2)", "sqrt(-1)", "ln(0)", "0 ^ -1"] {
            let items = runPlain(q)
            XCTAssertEqual(items?.count, 1, q)
            XCTAssertEqual(items?.first?.valid, false, q)
        }
        XCTAssertEqual(titlePlain("1/0"), "Cannot divide by zero")
    }

    func testNil() {
        for q in ["10", "-5", "(5)", "pi", "e", "", "hello", "10 km to mi", "2 +", "(1 + 2", "1 + 2)", "20% of 150",
                  "100 vat", "5 m", "2e", "foo(3)", "sqrt 4", "1 2", "10 gb to mb", "..", "5m"] {
            let items = runPlain(q)
            XCTAssertNil(items, q)
        }
    }

    func testStrandedNumberIsInvalid() {
        for query in ["1e-200 (1e-200) 0", "(2) (3) 0", "2 (3) 0", "1/2 (1/4) 0", "sqrt(4) 2"] {
            XCTAssertEqual(rows(query).first?.title, "Invalid input", query)
            XCTAssertEqual(rows(query).first?.valid, false, query)
        }
        XCTAssertTrue(rows("(555) 1234").isEmpty)
        XCTAssertTrue(rows("(2) (3) 0 usd").isEmpty)
    }

    // 2.1 raw copy of huge values
    func testFactorialRawCopyIsScientific() async {
        let result = await items("100!")
        XCTAssertLessThan(result.first?.mods?.cmd?.arg.count ?? 999, 40)
    }

    func testMinusFunctionQueriesEvaluate() async {
        let result = await titles("-sqrt(16)")
        XCTAssertEqual(result.first, "-4")
    }

    func testSubnormalValuesFormatWithoutCrashing() {
        XCTAssertEqual(NumberFormat.plain(.leastNonzeroMagnitude, decimals: 2), "0")
        XCTAssertEqual(NumberFormat.plain(-.leastNonzeroMagnitude, decimals: 12), "0")
        XCTAssertEqual(NumberFormat.plain(1e-320, decimals: 2), "0")
        XCTAssertEqual(round2Run("1e-320 m to m").first?.title, "9.999888672e-321 m")
        var tiny = Settings(); tiny.vatPercentage = 1e-323
        XCTAssertEqual(round2Run("vat 100", tiny).first?.title, "VAT of 100 = 9.881312917e-324")
    }

    func testTrigNoiseSnapsToZero() {
        XCTAssertEqual(mathSci("sin(pi)"), "0")
        XCTAssertEqual(mathSci("cos(pi/2)"), "0")
        XCTAssertEqual(mathSci("tan(pi)"), "0")
        XCTAssertEqual(mathSci("sin(1e-20) * 1e20"), "1")
        XCTAssertEqual(mathSci("sin(pi/2)"), "1")
    }

    func testTrigOfHugeArgumentIsNotZeroed() {
        XCTAssertEqual(raw("sin(1e15)"), "0.8582727932")
        XCTAssertEqual(raw("sin(1e16)"), "0.7796880066")
        XCTAssertNotEqual(firstRaw("cos(1e16)"), "0")
        XCTAssertEqual(firstRaw("sin(pi)"), "0")
        XCTAssertEqual(firstRaw("sin(1000 * pi)"), "0")
    }

    func testRawCopyKeepsTwelveDecimals() {
        var twelve = Settings(); twelve.decimals = 12
        XCTAssertEqual(firstRaw("2^0.5", twelve), "1.414213562373")
        XCTAssertEqual(raw("2^0.5", twelve), "1.414213562373")
    }

    func testSmallResultCopyKeepsTenSignificantDigits() {
        XCTAssertEqual(firstHuge("1/7*1e-5")?.mods?.cmd?.arg, "0.000001428571429")
        XCTAssertEqual(firstHuge("1/3")?.mods?.cmd?.arg, "0.3333333333")
        XCTAssertEqual(firstHuge("0.05 * 1")?.mods?.cmd?.arg, "0.05")
    }

    func testUnicodeMinusSubtracts() {
        XCTAssertEqual(firstLandmark("10 − 3"), "7")
        XCTAssertEqual(firstLandmark("−5 + 2"), "-3")
    }

    func testTangentAtPoleIsDomainError() {
        XCTAssertEqual(firstLandmark("tan(pi/2)"), "Invalid input")
        XCTAssertEqual(firstLandmark("tan(3pi/2)"), "Invalid input")
        XCTAssertEqual(firstLandmark("tan(pi/4)"), "1")
        XCTAssertEqual(firstLandmark("tan(pi)"), "0")
    }

    func testOtherDomainErrorsKeepPlainSubtitle() {
        XCTAssertEqual(item("sqrt(-1)")?.subtitle, "")
        XCTAssertEqual(item("2.5!")?.subtitle, "")
    }

    func testNaNIsPlainDomainError() {
        let strings = Strings.load("en_US")
        let nan = MathTool.nonFinite(.nan, strings)
        XCTAssertEqual(nan.title, "Invalid input")
        XCTAssertEqual(nan.subtitle, "")
        XCTAssertEqual(MathTool.nonFinite(.infinity, strings).subtitle, "Result is too large")
    }

    func testTinyValuesGoScientific() {
        XCTAssertEqual(mathCased("3 / 10^9")?.first?.title, "3e-09")
        XCTAssertEqual(mathCased("1 / 10^9")?.first?.title, "1e-09")
        XCTAssertEqual(mathCased("1 / 10^8")?.first?.title, "0.00000001")
    }

    func testDecimalsZeroIsConsistent() {
        var s = Settings(); s.decimals = 0
        XCTAssertEqual(mathCased("2/3", s)?.first?.title, "1")
        XCTAssertEqual(mathCased("1/3", s)?.first?.title, "0")
        XCTAssertEqual(vat("vat 0.4", s)?.first?.title, "VAT of 0 = 0")
        XCTAssertEqual(mathCased("1/300").flatMap { $0.first?.title }, "0.00333333")
    }

    func testExponentCorrectlyRounded() {
        XCTAssertEqual(mathCased("3e-4 - 0.0003")?.first?.title, "0")
        XCTAssertEqual(mathCased("30 % 3e-4")?.first?.title, "0")
        XCTAssertEqual(NumberFormat.parse("3e-4", settings: Settings()), 0.0003)
    }

    func testFloatNoiseAtTwelveDecimals() {
        XCTAssertEqual(NumberFormat.plain(-6995.039999999999, decimals: 12), "-6995.04")
        var s = Settings(); s.decimals = 12
        XCTAssertEqual(mathCased("-6995.039999999999 + 0", s)?.first?.title, "-6,995.04")
    }
}
