import XCTest
@testable import CalcCore

/// Percentages and discounts.
final class PercentageTests: XCTestCase {
    private func d(_ q: String) -> [String]? { titlesFinance(DiscountTool(), q) }
    private func run(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? {
        miscBlockingEvaluate(PercentageTool(), q, s)
    }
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
    private func firstSpelled(_ query: String) -> String? { round2Run(query).first?.title }
    private func mathVerified(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? { miscBlockingEvaluate(MathTool(), q, s) }
    private func pct(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? { miscBlockingEvaluate(PercentageTool(), q, s) }

    func testTax() {
        XCTAssertEqual(d("80 plus 8% tax"), ["Total 86.4", "Tax 6.4"])
        XCTAssertEqual(d("8% tax on 80"), ["Total 86.4", "Tax 6.4"])
        XCTAssertEqual(d("tax 8% on 80"), ["Total 86.4", "Tax 6.4"])
        XCTAssertEqual(d("tax 80 at 8%"), ["Total 86.4", "Tax 6.4"])
        XCTAssertEqual(d("108 incl 8% tax"), ["Before tax 100", "Tax 8", "Total 108"])
    }

    func testDiscounts() {
        XCTAssertEqual(d("20% + 10% off 100"), ["Sale price 72", "You save 28"])
        XCTAssertEqual(d("20% off 80 plus 8% tax"), ["Total with tax 69.12", "Sale price 64", "You save 16"])
        XCTAssertNil(d("20% off 80"))
        XCTAssertEqual(d("was 80 now 60"), ["Discount 25%", "You save 20"])
        XCTAssertEqual(d("was 60 now 80")?.first, "Increase 33.33%")
    }

    func testMargins() {
        XCTAssertEqual(d("cost 60 price 100"), ["Profit 40", "Margin 40%", "Markup 66.67%"])
        XCTAssertEqual(d("cost 60 markup 50%"), ["Price 90", "Profit 30", "Margin 33.33%"])
        XCTAssertEqual(d("cost 60 margin 40%"), ["Price 100", "Profit 40", "Markup 66.67%"])
        XCTAssertEqual(d("price 100 margin 40%"), ["Cost 60", "Profit 40", "Markup 66.67%"])
    }

    func testReviewFixes() {
        XCTAssertEqual(d("cost 0 price 80"), ["Profit 80", "Margin 100%"])
        XCTAssertEqual(d("was 1e-320 now 5"), ["Invalid input"])
        var comma = Settings(); comma.decimalSeparator = ","
        XCTAssertEqual(titlesFinance(DiscountTool(), "cost 60 markup 50%", comma)?.last, "Margin 33,33%")
        XCTAssertEqual(titlesFinance(InterestTool(), "1000 at 5,5% for 10 years", comma)?.last, "Effective annual rate 5,5%")
    }

    func testGuards() {
        XCTAssertEqual(d("cost 60 margin 100%"), ["Invalid input"])
        XCTAssertEqual(d("cost 0 markup 50%"), ["Price 0", "Profit 0"])
        XCTAssertNil(d("cost 60"))
        XCTAssertNil(d("2 + 2"))
    }

    func testFromToIsNotAPriceChange() {
        XCTAssertNil(titlesFinance(DiscountTool(), "from 10 to 20"))
        XCTAssertEqual(titlesFinance(DiscountTool(), "was 80 now 60")?.first, "Discount 25%")
    }

    func testGoldenCases() {
        let cases = [("20% of 150", "30"), ("15% of 80", "12"), ("150 + 20%", "180"),
                     ("150 - 20%", "120"), ("100 + 15%", "115")]
        for (q, expected) in cases {
            let items = run(q)
            XCTAssertEqual(items?.map(\.title), [expected], q)
            XCTAssertEqual(items?.first?.arg, expected, q)
            XCTAssertEqual(items?.first?.mods?.cmd?.arg, expected, q)
        }
    }

    func testIsWhatPercent() {
        let items = run("50 is what % of 200")
        XCTAssertEqual(items?.map(\.title), [
            "50 is 25% of 200", "The percentage increase from 50 to 200 is 300%", "The percentage decrease from 200 to 50 is 75%"])
        XCTAssertEqual(items?.map { $0.mods?.cmd?.arg }, ["25", "300", "75"])
        // reversed: larger number first reads as decrease then increase
        XCTAssertEqual(run("200 is what % of 50")?.map(\.title), [
            "200 is 400% of 50", "The percentage increase from 50 to 200 is 300%", "The percentage decrease from 200 to 50 is 75%"])
        XCTAssertNil(run("50 % 200"), "bare A % B is modulo, handled by MathTool")
        XCTAssertEqual(run("50 as a % of 200")?.first?.title, "50 is 25% of 200")
        XCTAssertEqual(run("5 is what % of 0")?.first?.valid, false)
    }

    func testNewPhrasings() {
        XCTAssertEqual(run("what is 20% of 150")?.map(\.title), ["30"])
        XCTAssertEqual(run("What's 20% of 150")?.map(\.title), ["30"])
        XCTAssertEqual(run("20 is 10% of what")?.map(\.title), ["200"])
        XCTAssertEqual(run("20% off 150")?.map(\.title), ["120"])
        XCTAssertEqual(run("150 plus 20%")?.map(\.title), ["180"])
        XCTAssertEqual(run("150 minus 20%")?.map(\.title), ["120"])
        XCTAssertEqual(run("150+20%")?.map(\.title), ["180"])
        XCTAssertEqual(run("0% of 5")?.map(\.title), ["0"])
        XCTAssertEqual(run("0.5% of 1000")?.map(\.title), ["5"])
        XCTAssertEqual(run("0.001% of 5")?.map(\.title), ["0.00005"])
        XCTAssertEqual(run("20 is 0% of what")?.first?.valid, false)
    }

    func testChange() {
        XCTAssertEqual(run("% change from 50 to 75")?.first?.title, "+50% (increase from 50 to 75)")
        XCTAssertEqual(run("10 to 30 % change")?.first?.title, "+200% (increase from 10 to 30)")
        XCTAssertEqual(run("200 to 150 % change")?.first?.title, "-25% (decrease from 200 to 150)")
        XCTAssertEqual(run("200 to 150 % change")?.first?.arg, "-25%")
        XCTAssertEqual(run("200 to 150 % change")?.first?.mods?.cmd?.arg, "-25")
        XCTAssertEqual(run("50 to 50 percent change")?.first?.title, "0% (no change from 50 to 50)")
        XCTAssertEqual(run("% change from 0 to 5")?.first?.valid, false)
    }

    func testCommaDecimal() {
        var s = Settings(); s.decimalSeparator = ","; s.thousandsSeparator = "."
        XCTAssertEqual(run("1.234,56 + 10%", s)?.map(\.title), ["1.358,02"])
        XCTAssertEqual(run("1.234,56 + 10%", s)?.first?.mods?.cmd?.arg, "1358.016")
        XCTAssertEqual(run("10,5% of 200", s)?.map(\.title), ["21"])
        XCTAssertEqual(run("1,234.56 + 10%")?.map(\.title), ["1,358.02"])
    }

    func testNotOurs() {
        for q in ["10 km to mi", "150 + 20", "10 + 5", "20 of 150", "hello", "100 vat", "10 gb to mb", "% of", "5%"] {
            let items = run(q)
            XCTAssertNil(items, q)
        }
    }

    // 2.2 percent vs signed modulo
    func testPercentAndSignedModulo() async {
        let signed = await titles("100 + 20 % -5")
        XCTAssertEqual(signed.first, "100")
        let leading = await titles("20% + 100")
        XCTAssertEqual(leading.first, "100.2")
        let added = await titles("100 + 20%")
        XCTAssertEqual(added.first, "120")
        let modulo = await titles("20 % 6")
        XCTAssertEqual(modulo.first, "2")
    }

    func testPercentOnRightOfMultiplication() async {
        let product = await titles("3 * 20%")
        XCTAssertEqual(product.first, "0.6")
        let chain = await titles("100 * 10% + 1")
        XCTAssertEqual(chain.first, "11")
        let modulo = await titles("10 * 5 % 3")
        XCTAssertEqual(modulo.first, "2")
    }

    func testTinyPercentOfHugeKeepsFiniteResult() {
        XCTAssertEqual(round2Run("1e-323% of 1e308").first?.title, "1e-17")
        XCTAssertEqual(round2Run("20% of 150").first?.title, "30")
        XCTAssertEqual(round2Run("1e308% of 10").first?.title, "1e+307")
    }

    func testPercentBeforePower() {
        XCTAssertEqual(mathSci("20%^2"), "0.04")
        XCTAssertEqual(mathSci("(20%)^2"), "0.04")
        XCTAssertEqual(mathSci("50% ** 2"), "0.25")
    }

    func testPercentBeforeProductIsPlainFraction() {
        XCTAssertEqual(firstRaw("100 + 20% * 50"), "110")
        XCTAssertEqual(firstRaw("100 + 50% * 10"), "105")
        XCTAssertEqual(firstRaw("100 + 20% / 2"), "100.1")
        XCTAssertEqual(firstRaw("100 + 20%"), "120")
        XCTAssertEqual(firstRaw("100 - 20% + 5"), "85")
    }

    func testHugePercentAddition() {
        XCTAssertEqual(firstRaw("1e308 + 10%"), "1.1e+308")
        XCTAssertEqual(firstRaw("1e308 - 10% "), "9e+307")
    }

    func testAttachedPercentBeforeParenthesisMultiplies() {
        XCTAssertEqual(firstSpelled("20% (5)"), "1")
        XCTAssertEqual(firstSpelled("20%(5)"), "1")
        XCTAssertEqual(firstSpelled("100 + 20%(2)"), "100.4")
        XCTAssertEqual(firstSpelled("100 + 20% (2)"), "100.4")
        XCTAssertEqual(firstSpelled("20 % (5)"), "0")
        XCTAssertEqual(firstSpelled("21 % (5)"), "1")
        XCTAssertEqual(firstSpelled("(100)%(7)"), "2")
        XCTAssertEqual(firstSpelled("100 + 20%"), "120")
    }

    func testModuloByPercent() {
        XCTAssertEqual(firstSpelled("100 % 20%"), "0")
        XCTAssertEqual(firstSpelled("1 % 30%"), "0.1")
        XCTAssertEqual(firstSpelled("100 % 30"), "10")
    }

    func testPercentBeforeModuloAndOf() {
        XCTAssertEqual(firstSpelled("50% % 3"), "0.5")
        XCTAssertEqual(firstSpelled("15% of 80 + 1"), "13")
        XCTAssertEqual(firstSpelled("15% of 80"), "12")
    }

    func testDiscountOverOneHundredPercentIsInvalid() {
        XCTAssertEqual(firstSpelled("200% off 50"), "Invalid input")
        XCTAssertEqual(firstSpelled("100% off 50"), "0")
        XCTAssertEqual(firstSpelled("-10% off 50"), "Invalid input")
        XCTAssertEqual(firstSpelled("20% off 150"), "120")
    }

    func testPercentInsideLongerExpression() {
        XCTAssertEqual(mathVerified("200 + 10% + 5")?.first?.title, "225")
        XCTAssertEqual(mathVerified("200 - 10% - 5")?.first?.title, "175")
        XCTAssertEqual(mathVerified("200 + 10%")?.first?.title, "220")
        XCTAssertEqual(mathVerified("150 + 20%")?.first?.title, "180")
        XCTAssertEqual(mathVerified("(200 + 10%) * 2")?.first?.title, "440")
        XCTAssertEqual(mathVerified("10 % 3")?.first?.title, "1")
        XCTAssertEqual(mathVerified("200 + 10 % 3")?.first?.title, "201")
        XCTAssertEqual(mathVerified("10 % 3 + 1")?.first?.title, "2")
    }

    func testIsWhatPercentNegativeBase() {
        let t = pct("50 is what % of -200")?.map(\.title)
        XCTAssertEqual(t?.count, 3)
        XCTAssertTrue(t?[0].contains("-25%") == true, t?[0] ?? "")
        XCTAssertTrue(t?[1].contains("is 125%") == true, t?[1] ?? "")
        XCTAssertTrue(t?[2].contains("is 500%") == true, t?[2] ?? "")
        let u = pct("-50 is what % of -200")?.map(\.title)
        XCTAssertTrue(u?[0].contains("25%") == true && u?[0].contains("-25%") == false, u?[0] ?? "")
        XCTAssertTrue(u?[1].contains("is 75%") == true, u?[1] ?? "")
    }

    func testPercentWords() {
        XCTAssertEqual(pct("20 percent of 150")?.first?.title, "30")
        XCTAssertEqual(pct("20 percent off 150")?.first?.title, "120")
        XCTAssertEqual(pct("150 plus 20 percent")?.first?.title, "180")
        XCTAssertEqual(pct("150 minus 20 percent")?.first?.title, "120")
        XCTAssertEqual(pct("-20% of 150")?.first?.title, "-30")
        XCTAssertEqual(pct("150 + -20%")?.first?.title, "120")
        XCTAssertEqual(pct("150 - -20%")?.first?.title, "180")
        XCTAssertEqual(pct("-20 percent of 150")?.first?.title, "-30")
        XCTAssertNotNil(pct("percent change from 50 to 75"))
        XCTAssertNotNil(pct("50 is what percent of 200"))
    }
}

extension PercentageTests {
    func testFullDiscountOfAnOutOfRangeAmountIsZero() {
        XCTAssertEqual(round2Run("100% off 1e-330").first?.title, "0")
    }
}

extension PercentageTests {
    func testDiscountIsComparedOnTypedDigits() {
        for query in ["100.000000000000001% off 1e-330", "100.000000000000001% off 50", "101% off 1e-330"] {
            XCTAssertEqual(round2Run(query).first?.title, "Invalid input", query)
        }
        XCTAssertEqual(round2Run("100% off 1e-330").first?.title, "0")
        XCTAssertEqual(round2Run("99.9999999999999999% off 1e-300").first?.title, "1e-318")
    }
}
