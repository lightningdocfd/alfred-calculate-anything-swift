import XCTest
@testable import CalcCore

private final class Round10Rates: RatesProviding, @unchecked Sendable {
    func fiatRates() async throws -> RateTable {
        RateTable(base: "USD", rates: ["AUD": 1.5, "CAD": 1.4], fetchedAt: Date(), source: "fake")
    }
    func cryptoRates(symbols: [String]) async throws -> RateTable { throw RatesError.unavailable("none") }
}

private final class Round9Rates: RatesProviding, @unchecked Sendable {
    func fiatRates() async throws -> RateTable {
        RateTable(base: "USD", rates: ["RUB": 100, "INR": 80], fetchedAt: Date(), source: "fake")
    }
    func cryptoRates(symbols: [String]) async throws -> RateTable { throw RatesError.unavailable("none") }
}

/// Tip splitting.
final class TipTests: XCTestCase {
    private func run(_ q: String) -> [AlfredItem]? { blocking(TipTool(), q) }

    func testSuggestedRates() {
        XCTAssertEqual(run("tip 85")?.map(\.title), ["15%: total 97.75", "18%: total 100.3", "20%: total 102", "25%: total 106.25"])
        XCTAssertEqual(run("20 tip")?.first?.title, "15%: total 23")
        XCTAssertEqual(run("tip 85 split 3")?.first?.title, "15%: each pays 32.58")
    }

    func testRoundingNote() {
        XCTAssertTrue(run("tip 85 at 18% split 3")?.first?.subtitle.contains("shares add up to 100.29") == true)
        XCTAssertEqual(run("tip 100 at 20% split 4")?.first?.subtitle.contains("shares"), false)
    }

    func testGivenRate() {
        for q in ["tip 85 at 18%", "tip 18% of 85", "tip 85 18", "85 tip 18%", "tip 85@18"] {
            let r = run(q)
            XCTAssertEqual(r?.map(\.title), ["Total 100.3", "Tip 15.3"], q)
            XCTAssertEqual(r?.first?.arg, "100.3", q)
            XCTAssertEqual(r?.first?.mods?.cmd?.arg, "100.3", q)
        }
        XCTAssertEqual(run("tip 1,234.50 at 15%")?.first?.title, "Total 1,419.68")
    }

    func testSplit() {
        let r = run("tip 85 20% split 3")
        XCTAssertEqual(r?.map(\.title), ["Each pays 34", "Total 102", "Tip 17"])
        XCTAssertEqual(r?.first?.subtitle, "Total 102 split 3 ways, tip 5.67 each")
        XCTAssertEqual(run("85 tip 18% between 4")?.first?.title, "Each pays 25.08")
    }

    func testGuards() {
        for q in ["tip 85 at 5000%", "tip 85 split 0", "tip 85 split 2000"] { XCTAssertEqual(run(q)?.first?.valid, false, q) }
        for q in ["tip", "tip hello", "10 tipping point", "85 at 18%", "hello"] { XCTAssertNil(run(q), q) }
        XCTAssertEqual(run("tip 0 at 10%")?.first?.title, "Total 0")
        XCTAssertNil(run("tip 2+2"))
        XCTAssertEqual(run("tip 85+20%")?.first?.title, "Total 102")
        XCTAssertEqual(run("tip -5")?.first?.valid, false)
        XCTAssertEqual(run("tip $85 at 18%")?.first?.title, "Total 100.3")
        XCTAssertEqual(run("tip 85 eur at 18%")?.first?.title, "Total 100.3")
    }
}

/// VAT, tips, interest and margins.
final class FinanceTests: XCTestCase {
    func testStackedDiscountOnZeroPriceShowsCombinedRate() {
        let sub = miscBlockingEvaluate(DiscountTool(), "20% then 10% off 0", Settings())?.first?.subtitle
        XCTAssertEqual(sub, "20% then 10% off 0, 28% off in all")
        let halfway = miscBlockingEvaluate(DiscountTool(), "1% then 6.5% off 0", Settings())?.first?.subtitle
        XCTAssertEqual(halfway, "1% then 6.5% off 0, 7.44% off in all")
        let priced = miscBlockingEvaluate(DiscountTool(), "1% then 6.5% off 100", Settings())?.first?.subtitle
        XCTAssertEqual(priced, "1% then 6.5% off 100, 7.44% off in all")
    }

    private func i(_ q: String) -> [String]? { titlesFinance(InterestTool(), q) }
    private func runEngine(_ q: String, _ s: Settings = Settings()) -> [AlfredItem] {
        final class Box: @unchecked Sendable { var value: [AlfredItem] = [] }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let ctx = Context(settings: s, dataDir: URL(fileURLWithPath: "/tmp"))
        Task.detached { box.value = await Engine(tools: DefaultEngine.tools(settings: s)).run(q, context: ctx).items; done.signal() }
        done.wait()
        return box.value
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
    private func titlesOverflow(_ query: String) -> [String] { round2Run(query).map(\.title) }
    private func firstSymbol(_ query: String) -> String? { round2Run(query, rates: Round10Rates()).first?.title }
    private func titlesExtreme(_ tool: Tool, _ query: String) -> [String] {
        miscBlockingEvaluate(tool, query, Settings())?.map(\.title) ?? []
    }
    private func firstSpelled(_ query: String) -> String? { round2Run(query).first?.title }
    private func firstSymbol2(_ query: String) -> String? { round2Run(query, rates: Round9Rates()).first?.title }
    private func runRate(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? { miscBlockingEvaluate(VatTool(), q, s) }
    private func titlesRate(_ q: String, _ s: Settings = Settings()) -> [String] { runRate(q, s)?.map(\.title) ?? [] }
    private func runVat(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? {
        miscBlockingEvaluate(VatTool(), q, s)
    }
    private func vat(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? { miscBlockingEvaluate(VatTool(), q, s) }

    func testCompound() {
        XCTAssertEqual(i("1000 at 5% for 10 years"), ["Final balance 1,628.89", "Interest earned 628.89", "Effective annual rate 5%"])
        XCTAssertEqual(i("1000 at 5% for 10 years continuously")?.first, "Final balance 1,648.72")
        XCTAssertEqual(i("1000 at 5% for 6 months")?.first, "Final balance 1,024.7")
        XCTAssertEqual(i("1000 at 0% for 5 years")?.first, "Final balance 1,000")
    }

    func testDeposits() {
        let r = i("invest 5000 at 4.5% for 30 years monthly adding 200 per month")
        XCTAssertEqual(r?.first, "Final balance 171,115.72")
        XCTAssertEqual(r?[2], "Total paid in 77,000")
    }

    func testGuards() {
        XCTAssertEqual(i("1000 at 5% for 0 years"), ["Invalid input"])
        XCTAssertNil(i("1000 at 5%"))
        XCTAssertNil(i("tip 85"))
    }

    func testVatZero() {
        let r = runEngine("vat 0")
        XCTAssertEqual(r.count, 3)
        XCTAssertTrue(r.allSatisfy { $0.valid })
        XCTAssertEqual(r.first?.title, "VAT of 0 = 0")
    }

    // 2.4 tip rounding note
    func testTipRoundingNoteAgreesWithDisplay() async {
        let result = await items("tip 2.01 at 0% split 2")
        XCTAssertEqual(result.first?.title, "Each pays 1.01")
        XCTAssertTrue(result.first?.subtitle.contains("shares add up to 2.02") == true,
                      "\(result.first?.subtitle ?? "")")
    }

    // 2.5 vat prefix accepts exclude words with a rate
    func testVatPrefixDirection() async {
        let excl = await titlesWorkflow("vat 100 excl 21%")
        XCTAssertEqual(excl.count, 3, "\(excl)")
        XCTAssertTrue(excl.last?.contains("82.64") == true, "\(excl)")
        let minus = await titlesWorkflow("vat 100 - 21%")
        XCTAssertTrue(minus.last?.contains("82.64") == true, "\(minus)")
    }

    func testVatGluedSignRate() async {
        let result = await titlesWorkflow("vat 100 -21%")
        XCTAssertEqual(result.count, 3, "\(result)")
        XCTAssertTrue(result.first?.contains("-21") == true, "\(result)")
    }

    func testSingleRowIgnoresUnselectedOverflow() {
        XCTAssertEqual(titlesOverflow("vat 1e308 - 100%"), ["1e+308 minus VAT = 5e+307"])
        XCTAssertEqual(titlesOverflow("vat 1e308 + 100%"), ["Invalid input"])
        XCTAssertEqual(titlesOverflow("vat 1e308 at 100%"), ["Invalid input"])
    }

    func testInclusiveVatDoesNotCancel() {
        XCTAssertEqual(titlesOverflow("vat 1e15 incl 1e-15%")[1], "VAT of 1e+15 = 0.01")
        XCTAssertEqual(titlesOverflow("vat 1e15 incl 1e-13%")[1], "VAT of 1e+15 = 1")
        XCTAssertEqual(titlesOverflow("vat 121 incl 21%"), ["121 minus VAT = 100", "VAT of 121 = 21", "121 plus VAT = 146.41"])
    }

    func testSignedZeroWithoutSpace() {
        XCTAssertEqual(titlesOverflow("vat -0+vat 21%"), titlesOverflow("vat 0+vat 21%"))
        XCTAssertEqual(titlesOverflow("vat -0 + vat 21%"), titlesOverflow("vat 0 + vat 21%"))
        XCTAssertEqual(titlesOverflow("vat -0-vat"), titlesOverflow("vat 0-vat"))
        XCTAssertEqual(titlesOverflow("vat -1+vat 21%"), ["Invalid input"])
        XCTAssertEqual(titlesOverflow("vat -0"), titlesOverflow("vat 0"))
    }

    func testPrefixedDollarSymbolsInFinanceTools() {
        XCTAssertEqual(firstSymbol("a$100 plus 8% tax"), "Total 108")
        XCTAssertEqual(firstSymbol("A$100 plus 8% tax"), "Total 108")
        XCTAssertEqual(firstSymbol("tip C$100 at 15%"), "Total 115")
        XCTAssertEqual(firstSymbol("tip ca$100 at 15%"), "Total 115")
        XCTAssertEqual(firstSymbol("$100 plus 8% tax"), "Total 108")
    }

    func testInclusiveVatKeepsSubnormalRate() {
        XCTAssertEqual(round2Run("vat 1e308 incl 1e-323%").dropFirst().first?.title, "VAT of 1e+308 = 9.881312917e-18")
        XCTAssertEqual(round2Run("vat 1e307 incl 100%").dropFirst().first?.title, "VAT of 1e+307 = 5e+306")
    }

    func testTinyRateKeepsInterest() {
        let rows = titlesExtreme(InterestTool(), "1000 at 0.000000001% for 1 year adding 1000000000000 per month")
        XCTAssertTrue(rows.contains("Interest earned 55"), "\(rows)")
        XCTAssertTrue(titlesExtreme(InterestTool(), "1000 at 5% for 10 years").contains("Final balance 1,628.89"))
    }

    func testVatOfHugeFiniteAmount() {
        let titles = round2Run("vat 1e308").map(\.title)
        XCTAssertEqual(titles.count, 3)
        XCTAssertFalse(titles.contains("Invalid input"))
    }

    func testVatNegativeRate() {
        XCTAssertNotNil(round2Run("vat 100 at -10%").first(where: \.valid))
        XCTAssertEqual(round2Run("vat 100 at -10%").first?.title, round2Run("vat 100 at -10 %").first?.title)
        XCTAssertEqual(firstSpelled("vat 100 at -100%"), "Invalid input")
    }

    func testMarginRowOmittedAtZeroPrice() {
        let titles = round2Run("cost 60 price 0").map(\.title)
        XCTAssertTrue(titles.contains("Profit -60"), "\(titles)")
        XCTAssertFalse(titles.contains { $0.hasPrefix("Margin") }, "\(titles)")
    }

    func testInterestEffectiveRateCopiesShownDigits() {
        XCTAssertEqual(round2Run("1000 at 5% for 10 years monthly").last?.arg, "5.1162")
        XCTAssertEqual(round2Run("1000 at 5% for 6 months continuously").last?.arg, "5.1271")
    }

    func testMarginOfOneHundredPercentWithPrice() {
        XCTAssertEqual(firstSpelled("price 100 margin 100%"), "Cost 0")
        XCTAssertEqual(firstSpelled("cost 100 margin 100%"), "Invalid input")
    }

    func testZeroCostWithMarkup() {
        XCTAssertEqual(titlesOverflow("cost 0 markup 50%"), ["Price 0", "Profit 0"])
        XCTAssertEqual(titlesOverflow("price 0 markup 50%"), ["Cost 0", "Profit 0"])
    }

    func testVatPrefixKeepsSignAndRate() {
        XCTAssertEqual(titlesOverflow("vat 100 + vat 5%"), ["100 plus VAT = 105"])
        XCTAssertEqual(titlesOverflow("vat 100 - vat 5%"), ["100 minus VAT = 95.24"])
        XCTAssertEqual(titlesOverflow("vat 100 + vat"), ["100 plus VAT = 116"])
        XCTAssertEqual(titlesOverflow("vat 100 - vat"), ["100 minus VAT = 86.21"])
        XCTAssertEqual(titlesOverflow("vat 100").count, 3)
    }

    func testNegativeTipPercentIsInvalid() {
        XCTAssertEqual(firstSpelled("tip 85 at -10%"), "Invalid input")
        XCTAssertEqual(firstSpelled("tip 85 at 10%"), "Total 93.5")
    }

    func testVatPrefixSignBeforeRate() {
        XCTAssertEqual(titlesOverflow("vat 100 - 21%"), ["100 minus VAT = 82.64"])
        XCTAssertEqual(titlesOverflow("vat 100 + 21%"), ["100 plus VAT = 121"])
        XCTAssertEqual(titlesOverflow("vat 100 plus 21%"), ["100 plus VAT = 121"])
        XCTAssertEqual(titlesOverflow("vat 100 minus 21"), ["100 minus VAT = 82.64"])
        XCTAssertEqual(titlesOverflow("vat 100 at 21%").count, 3)
        XCTAssertEqual(titlesOverflow("vat 100 21%").count, 3)
    }

    func testHugePeopleCountIsInvalid() {
        XCTAssertEqual(firstSpelled("tip 50 at 15% for 99999999999999999999 people"), "Invalid input")
        XCTAssertEqual(firstSpelled("tip 50 at 15% for 2 people"), "Each pays 28.75")
    }

    func testInclusiveShowsMinusFirst() {
        let queries = ["vat 121 incl 21%", "vat 121 inc 21%", "vat 121 incl. 21%",
                       "121 incl vat 21%", "121 inc vat at 21%", "vat 121 incl vat 21%"]
        for query in queries {
            let rows = titlesOverflow(query)
            XCTAssertEqual(rows.count, 3, query)
            XCTAssertEqual(rows.first, "121 minus VAT = 100", query)
            XCTAssertEqual(Set(rows), ["121 minus VAT = 100", "VAT of 121 = 21", "121 plus VAT = 146.41"], query)
        }
    }

    func testExclusiveShowsPlusFirst() {
        let queries = ["vat 100 excl 21%", "vat 100 exc 21%", "vat 100 excl. 21%",
                       "vat 100 ex 21%", "100 excl vat 21%", "100 exc vat at 21%"]
        for query in queries {
            let rows = titlesOverflow(query)
            XCTAssertEqual(rows.count, 3, query)
            XCTAssertEqual(rows.first, "100 plus VAT = 121", query)
            XCTAssertEqual(Set(rows), ["100 plus VAT = 121", "VAT of 100 = 21", "100 minus VAT = 82.64"], query)
        }
    }

    func testSignFormsStillSelectOneRow() {
        XCTAssertEqual(titlesOverflow("vat 100 - 21%"), ["100 minus VAT = 82.64"])
        XCTAssertEqual(titlesOverflow("vat 100 + 21%"), ["100 plus VAT = 121"])
        XCTAssertEqual(titlesOverflow("121 with vat 21%"), ["121 plus VAT = 146.41"])
        XCTAssertEqual(titlesOverflow("100 without vat 21%"), ["100 minus VAT = 82.64"])
    }

    func testGluedSignIsNegativeRate() {
        XCTAssertEqual(titlesOverflow("vat 100 -10%"), titlesOverflow("vat 100 at -10%"))
        XCTAssertEqual(titlesOverflow("vat 100 -10%").first, "VAT of 100 = -10")
        XCTAssertEqual(titlesOverflow("vat 100 +10%").first, "VAT of 100 = 10")
    }

    func testNegativeAmountIsInvalid() {
        for query in ["vat -100", "vat -100 at 5%", "vat - 100"] {
            let items = round2Run(query)
            XCTAssertEqual(items.count, 1, query)
            XCTAssertEqual(items.first?.title, "Invalid input", query)
            XCTAssertEqual(items.first?.valid, false, query)
        }
    }

    func testIncDotIsInclusive() {
        XCTAssertEqual(titlesOverflow("vat 100 inc. 21%"), titlesOverflow("vat 100 inc 21%"))
        XCTAssertEqual(titlesOverflow("100 inc. vat 21%"), titlesOverflow("100 inc vat 21%"))
        XCTAssertEqual(titlesOverflow("vat 100 inc."), titlesOverflow("vat 100 inc"))
        XCTAssertEqual(titlesOverflow("vat 100 inc. 21%").count, 3)
    }

    func testNegativeZeroIsZero() {
        XCTAssertEqual(titlesOverflow("vat -0"), titlesOverflow("vat 0"))
        XCTAssertEqual(titlesOverflow("vat -0.0 at 5%"), titlesOverflow("vat 0 at 5%"))
        XCTAssertEqual(titlesOverflow("vat -1"), ["Invalid input"])
        XCTAssertEqual(titlesOverflow("vat -0.01"), ["Invalid input"])
    }

    func testInclusiveMiddleRowIsContainedVat() {
        for query in ["vat 121 incl 21%", "vat 121 inc 21%", "121 incl vat 21%"] {
            XCTAssertEqual(titlesOverflow(query), ["121 minus VAT = 100", "VAT of 121 = 21", "121 plus VAT = 146.41"], query)
        }
        XCTAssertEqual(titlesOverflow("vat 100 excl 21%"), ["100 plus VAT = 121", "VAT of 100 = 21", "100 minus VAT = 82.64"])
        XCTAssertEqual(titlesOverflow("vat 121 at 21%").first, "VAT of 121 = 25.41")
    }

    func testNewSymbolsInFinanceTools() {
        XCTAssertEqual(firstSymbol2("₽1000 at 5% for 10 years"), firstSymbol2("$1000 at 5% for 10 years"))
        XCTAssertEqual(firstSymbol2("1000 ₽ plus 8% tax"), firstSymbol2("1000 € plus 8% tax"))
        XCTAssertEqual(firstSymbol2("₹1000 plus 8% tax"), "Total 1,080")
        XCTAssertEqual(firstSymbol2("₽1000 at 5% for 10 years"), "Final balance 1,628.89")
    }

    func testPrefixFormRates() {
        let expected = ["VAT of 100 = 5", "100 plus VAT = 105", "100 minus VAT = 95.24"]
        for q in ["vat 100 5", "vat 100 5%", "vat 100 at 5%", "vat 100 @ 5", "vat 100 rate 5%", "vat 100 rate of 5"] {
            XCTAssertEqual(titlesRate(q), expected, q)
            XCTAssertEqual(runRate(q)?.first?.subtitle, "VAT of 5%", q)
        }
    }

    func testPostfixFormRates() {
        XCTAssertEqual(titlesRate("100 vat 5%"), ["VAT of 100 = 5", "100 plus VAT = 105", "100 minus VAT = 95.24"])
        XCTAssertEqual(titlesRate("100 vat at 21%"), ["VAT of 100 = 21", "100 plus VAT = 121", "100 minus VAT = 82.64"])
        XCTAssertEqual(titlesRate("100 + vat 5%"), ["100 plus VAT = 105"])
        XCTAssertEqual(titlesRate("100 plus vat at 20"), ["100 plus VAT = 120"])
        XCTAssertEqual(titlesRate("120 - vat 20%"), ["120 minus VAT = 100"])
        XCTAssertEqual(titlesRate("120 excl vat at 20%"), ["120 plus VAT = 144", "VAT of 120 = 24", "120 minus VAT = 100"])
    }

    func testRateOverridesSettingAndFractionsWork() {
        var s = Settings(); s.vatPercentage = 25
        XCTAssertEqual(titlesRate("vat 100", s).first, "VAT of 100 = 25")
        XCTAssertEqual(titlesRate("vat 100 7.5%", s).first, "VAT of 100 = 7.5")
        XCTAssertEqual(runRate("vat 100 7.5%", s)?.first?.subtitle, "VAT of 7.5%")
        XCTAssertEqual(titlesRate("vat 100 0%").first, "VAT of 100 = 0")
        var c = Settings(); c.decimalSeparator = ","; c.thousandsSeparator = "."
        XCTAssertEqual(titlesRate("vat 100 7,5%", c).first, "VAT of 100 = 7,5")
    }

    func testRawCopyKeepsPrecision() {
        XCTAssertEqual(runRate("vat 100 at 5%")?[2].mods?.cmd?.arg, "95.2380952381")
    }

    func testBadRatesAndUnchangedBehaviour() {
        XCTAssertNil(runRate("vat 100 abc"))
        XCTAssertEqual(titlesRate("vat 100").first, "VAT of 100 = 16")
        XCTAssertEqual(titlesRate("100 vat").first, "VAT of 100 = 16")
        XCTAssertEqual(titlesRate("100 + vat"), ["100 plus VAT = 116"])
        XCTAssertNil(runRate("100 usd"))
        XCTAssertNil(runRate("vat of 5 cats"))
    }

    func testSubtitleUsesLocaleSeparatorAndYearsAreNotRates() {
        var c = Settings(); c.decimalSeparator = ","; c.thousandsSeparator = "."
        XCTAssertEqual(runRate("100 vat 5,5%", c)?.first?.subtitle, "VAT of 5,5%")
        XCTAssertEqual(runRate("100 vat 2026")?.first?.valid, false)
        XCTAssertEqual(runRate("vat 100 5e2")?.first?.valid, true)
    }

    func testHugeRateIsRejected() {
        XCTAssertEqual(runRate("vat 100 at 999999%")?.first?.valid, false)
    }

    func testGoldenHundred() {
        for q in ["vat 100", "100 vat", "vat 100 vat"] {
            let items = runVat(q)
            XCTAssertEqual(items?.map(\.title), ["VAT of 100 = 16", "100 plus VAT = 116", "100 minus VAT = 86.21"], q)
        }
        let items = runVat("vat 100")
        XCTAssertEqual(items?.map(\.subtitle), ["VAT of 16%", "VAT of 16%", "100 minus 16% of VAT"])
        XCTAssertEqual(items?.map(\.arg), ["16", "116", "86.21"])
        XCTAssertEqual(items?[2].mods?.cmd?.arg, "86.2068965517")
    }

    func testRoundingFixed() {
        let items = runVat("121 vat")
        XCTAssertEqual(items?.map(\.title), ["VAT of 121 = 19.36", "121 plus VAT = 140.36", "121 minus VAT = 104.31"])
        XCTAssertEqual(runVat("vat 200 -vat")?.map(\.title), ["200 minus VAT = 172.41"])
        XCTAssertEqual(runVat("vat 121 with vat")?.count, 1)
    }

    func testSingleRowDirections() {
        XCTAssertEqual(runVat("100 + vat")?.map(\.title), ["100 plus VAT = 116"])
        XCTAssertEqual(runVat("100 plus vat")?.map(\.title), ["100 plus VAT = 116"])
        XCTAssertEqual(runVat("121 - vat")?.map(\.title), ["121 minus VAT = 104.31"])
        XCTAssertEqual(runVat("121 without vat")?.map(\.title), ["121 minus VAT = 104.31"])
    }

    func testOtherRateAndSeparators() {
        var s = Settings(); s.vatPercentage = 20
        XCTAssertEqual(runVat("vat 1,200", s)?.map(\.title), ["VAT of 1,200 = 240", "1,200 plus VAT = 1,440", "1,200 minus VAT = 1,000"])
        s.decimalSeparator = ","; s.thousandsSeparator = "."
        XCTAssertEqual(runVat("vat 10,5", s)?.first?.title, "VAT of 10,5 = 2,1")
    }

    func testEmptyAndNotOurs() {
        let hint = runVat("vat")
        XCTAssertEqual(hint?.first?.valid, false)
        XCTAssertEqual(runVat("vat 0")?.count, 3)
        for q in ["10 km to mi", "100", "vat abc", "hello vat", "20% of 150"] {
            let items = runVat(q)
            XCTAssertNil(items, q)
        }
    }

    func testVatSettingsValidated() {
        for bad in ["inf", "nan", "1e400", "-100", "-500", "abc", ""] {
            XCTAssertEqual(Settings(environment: ["vat_percentage": bad]).vatPercentage, 16, bad)
        }
        XCTAssertEqual(Settings(environment: ["vat_percentage": "20%"]).vatPercentage, 20)
        XCTAssertEqual(Settings(environment: ["vat_percentage": " 20 "]).vatPercentage, 20)
        XCTAssertEqual(Settings(environment: ["vat_percentage": "-50"]).vatPercentage, -50)
        var s = Settings(); s.vatPercentage = .infinity
        XCTAssertEqual(vat("vat 100", s)?.first?.title, "VAT of 100 = 16")
    }

    func testVatTinyAmountConsistent() {
        let t = vat("vat 0.005")?.map(\.title)
        XCTAssertEqual(t?.first, "VAT of 0.005 = 0.0008")
        XCTAssertEqual(t?[1], "0.005 plus VAT = 0.0058")
    }
}
