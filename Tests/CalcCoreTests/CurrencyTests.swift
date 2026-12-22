import XCTest
@testable import CalcCore

private final class FakeRates: RatesProviding, @unchecked Sendable {
    var fiat: RateTable
    var crypto: RateTable
    var fail = false
    var fiatCalls = 0
    var cryptoCalls = 0
    init(stale: Bool = false) {
        let t = Date(timeIntervalSince1970: 1_763_600_000) // 2025-11-20 UTC
        let f: [String: Double] = ["EUR": 0.9234, "GBP": 0.8, "JPY": 150.0, "CNY": 7.2]
        let c: [String: Double] = ["BTC": 0.00002, "ETH": 0.0004, "DOGE": 10.0]
        fiat = RateTable(base: "USD", rates: f, fetchedAt: t, source: "fake", stale: stale)
        crypto = RateTable(base: "USD", rates: c, fetchedAt: t, source: "fake", stale: stale)
    }
    func fiatRates() async throws -> RateTable {
        fiatCalls += 1
        if fail { throw RatesError.unavailable("offline") }
        return fiat
    }
    func cryptoRates(symbols: [String]) async throws -> RateTable {
        cryptoCalls += 1
        if fail { throw RatesError.unavailable("offline") }
        return crypto
    }
}

private final class TinyRatesSci: RatesProviding, @unchecked Sendable {
    var fail = false
    var fiatCalls = 0
    let stamp = Date(timeIntervalSince1970: 1_763_600_000)
    func fiatRates() async throws -> RateTable {
        fiatCalls += 1
        if fail { throw RatesError.unavailable("offline") }
        let rates: [String: Double] = ["EUR": 0.9, "SEK": 10.5, "NOK": 10.0, "DKK": 7.0]
        return RateTable(base: "USD", rates: rates, fetchedAt: stamp, source: "fake", stale: false)
    }
    func cryptoRates(symbols: [String]) async throws -> RateTable {
        if fail { throw RatesError.unavailable("offline") }
        return RateTable(base: "USD", rates: ["BTC": 0.00001], fetchedAt: stamp, source: "fake", stale: false)
    }
}

private final class TinyRatesCased: RatesProviding, @unchecked Sendable {
    let stamp = Date()
    func fiatRates() async throws -> RateTable {
        RateTable(base: "USD", rates: ["VND": 25_000], fetchedAt: stamp, source: "fake")
    }
    func cryptoRates(symbols: [String]) async throws -> RateTable {
        RateTable(base: "USD", rates: ["BTC": 0.00001], fetchedAt: stamp, source: "fake")
    }
}

private final class Round8Rates: RatesProviding, @unchecked Sendable {
    func fiatRates() async throws -> RateTable {
        RateTable(base: "USD", rates: ["CAD": 2, "AUD": 4, "RUB": 100, "NIO": 40], fetchedAt: Date(), source: "fake")
    }
    func cryptoRates(symbols: [String]) async throws -> RateTable { throw RatesError.unavailable("none") }
}

/// Currency and crypto conversion.
final class CurrencyTests: XCTestCase {
    private func itemsCurrency(_ tool: Tool, _ q: String, _ rates: FakeRates, _ s: Settings) async -> [AlfredItem]? {
        await tool.evaluate(q, context: Context(settings: s, rates: rates, dataDir: URL(fileURLWithPath: "/tmp")))
    }
    private func fiat(_ q: String, rates: FakeRates = FakeRates(), s: Settings = Settings()) async -> [AlfredItem]? {
        await itemsCurrency(CurrencyTool(), q, rates, s)
    }
    private func titlesCurrency(_ r: [AlfredItem]?) -> [String] { (r ?? []).map { $0.title } }
    private func settings(comma: Bool = false, base: String = "USD") -> Settings {
        var s = Settings()
        s.baseCurrency = base
        if comma { s.decimalSeparator = ","; s.thousandsSeparator = "." }
        return s
    }
    private func crypto(_ q: String, rates: FakeRates = FakeRates(), s: Settings = Settings()) async -> [AlfredItem]? {
        await itemsCurrency(CryptoTool(), q, rates, s)
    }
    private func itemsDefault(_ q: String) async -> [AlfredItem] {
        let ctx = Context(rates: Rates(), dataDir: URL(fileURLWithPath: NSTemporaryDirectory()))
        return await Engine(tools: DefaultEngine.tools()).run(q, context: ctx).items
    }
    private func runDefault(_ q: String) async -> [String] { await itemsDefault(q).map(\.title) }
    private let fixedNow = Date(timeIntervalSince1970: 1_795_447_845)
    private func itemsWorkflow(_ query: String, _ settings: Settings = Settings(), language: String = "en_EN") async
        -> [AlfredItem] {
        let ctx = Context(settings: settings, strings: Strings.load(language), rates: StubRatesWorkflow(),
                          now: fixedNow, dataDir: URL(fileURLWithPath: NSTemporaryDirectory()))
        return await Engine(tools: DefaultEngine.tools(settings: settings)).run(query, context: ctx).items
    }
    private func titlesWorkflow(_ query: String, _ settings: Settings = Settings()) async -> [String] {
        await itemsWorkflow(query, settings).map(\.title)
    }
    private func runSci(_ tool: Tool, _ query: String, _ rates: TinyRatesSci) async -> [AlfredItem]? {
        let ctx = Context(settings: Settings(), rates: rates, dataDir: URL(fileURLWithPath: "/tmp"))
        return await tool.evaluate(query, context: ctx)
    }
    private func first(_ query: String) -> AlfredItem? { round2Run(query, rates: Round8Rates()).first }

    func testRateConvert() {
        let t = RateTable(base: "EUR", rates: ["USD": 2, "GBP": 0.5], fetchedAt: Date(), source: "test")
        XCTAssertEqual(t.convert(10, from: "usd", to: "gbp"), 2.5)
        XCTAssertEqual(t.convert(10, from: "EUR", to: "USD"), 20)
        XCTAssertNil(t.convert(1, from: "XXX", to: "USD"))
    }

    func testSingleConversionFormat() async {
        let r = await fiat("100 usd to eur")
        XCTAssertEqual(titlesCurrency(r), ["92.34 EUR"])
        XCTAssertEqual(r?[0].subtitle, "1 USD = 0.9234 EUR")
        XCTAssertEqual(r?[0].arg, "92.34")
        XCTAssertEqual(r?[0].mods?.cmd?.arg, "92.34")
        XCTAssertEqual(r?[0].mods?.alt?.arg, "92.34 EUR")
    }

    func testQueryShapes() async {
        let qs = ["100usd eur", "usd 100 to eur", "100 USD in EUR", "100 us dollars to euro", "100 bucks to eur", "$100 to €", "100$ = eur"]
        for q in qs {
            let r = await fiat(q)
            XCTAssertEqual(titlesCurrency(r), ["92.34 EUR"], q)
        }
        let rmb = await fiat("72 rmb to usd")
        XCTAssertEqual(titlesCurrency(rmb), ["10 USD"])
    }

    func testMultipleTargets() async {
        let r = await fiat("100 usd in eur, gbp, jpy")
        XCTAssertEqual(titlesCurrency(r), ["92.34 EUR", "80 GBP", "15,000 JPY"])
    }

    func testSymbols() async {
        let a = await fiat("€100 to $")
        XCTAssertEqual(titlesCurrency(a), ["108.3 USD"])
        let b = await fiat("£80 to usd")
        XCTAssertEqual(titlesCurrency(b), ["100 USD"])
        let c = await fiat("¥1500 to usd")
        XCTAssertEqual(titlesCurrency(c), ["10 USD"])
    }

    func testSuffixes() async {
        let a = await fiat("10M eur in usd")
        XCTAssertEqual(titlesCurrency(a), ["10,829,542.99 USD"])
        let b = await fiat("2.5k usd to eur")
        XCTAssertEqual(titlesCurrency(b), ["2,308.5 EUR"])
        let c = await fiat("1b jpy to usd")
        XCTAssertEqual(titlesCurrency(c), ["6,666,666.67 USD"])
    }

    func testEuropeanNumberFormat() async {
        let r = await fiat("1.234,56 eur to usd", s: settings(comma: true))
        XCTAssertEqual(titlesCurrency(r), ["1.336,97 USD"])
    }

    func testBareAmountUsesBaseCurrencies() async {
        let one = await fiat("100 eur")
        XCTAssertEqual(titlesCurrency(one), ["108.3 USD"])
        let two = await fiat("100 eur", s: settings(base: "USD,GBP"))
        XCTAssertEqual(titlesCurrency(two), ["108.3 USD", "86.64 GBP"])
        let fallback = await fiat("100 usd")
        XCTAssertEqual(titlesCurrency(fallback), ["92.34 EUR", "80 GBP", "15,000 JPY"])
    }

    func testUnknownReturnsNil() async {
        let qs = ["10 m to ft", "100 xyz to eur", "100 usd to ft", "100 aud to eur", "10 min to sec", "usd to eur", "hello", "5 cup", "100 usd to"]
        for q in qs {
            let r = await fiat(q)
            XCTAssertNil(r, q)
        }
    }

    func testNoProviderReturnsNil() async {
        let r = await CurrencyTool().evaluate("100 usd to eur", context: Context(dataDir: URL(fileURLWithPath: "/tmp")))
        XCTAssertNil(r)
    }

    func testStaleSubtitle() async {
        let r = await fiat("100 usd to eur", rates: FakeRates(stale: true))
        XCTAssertEqual(titlesCurrency(r), ["92.34 EUR"])
        let day = DatePattern.format("Y-m-d", Date(timeIntervalSince1970: 1_763_600_000), TimeZone.current)
        XCTAssertEqual(r?[0].subtitle, "1 USD = 0.9234 EUR (cached rates from \(day))")
    }

    func testProviderErrorRow() async {
        let rates = FakeRates()
        rates.fail = true
        let r = await fiat("100 usd to eur", rates: rates)
        XCTAssertEqual(r?.count, 1)
        XCTAssertEqual(r?[0].valid, false)
        XCTAssertEqual(r?[0].title, "Exchange rates unavailable")
        let other = await fiat("10 min to sec", rates: rates)
        XCTAssertNil(other)
    }

    func testCryptoToFiat() async {
        let a = await crypto("1 btc to usd")
        XCTAssertEqual(titlesCurrency(a), ["50,000 USD"])
        XCTAssertEqual(a?[0].subtitle, "1 BTC = 50,000 USD")
        let b = await crypto("0.5 eth in eur")
        XCTAssertEqual(titlesCurrency(b), ["1,154.25 EUR"])
        let c = await crypto("1 bitcoin to gbp")
        XCTAssertEqual(titlesCurrency(c), ["40,000 GBP"])
    }

    func testFiatToCryptoAndProviderCalls() async {
        let a = await crypto("100 usd to btc")
        XCTAssertEqual(titlesCurrency(a), ["0.002 BTC"])
        let rates = FakeRates()
        _ = await crypto("0.5 eth in eur", rates: rates)
        XCTAssertEqual(rates.cryptoCalls, 1)
        XCTAssertEqual(rates.fiatCalls, 1)
    }

    func testCryptoToCrypto() async {
        let a = await crypto("1000 doge btc")
        XCTAssertEqual(titlesCurrency(a), ["0.002 BTC"])
        let rates = FakeRates()
        let b = await crypto("1 btc to eth, doge", rates: rates)
        XCTAssertEqual(titlesCurrency(b), ["20 ETH", "500,000 DOGE"])
        XCTAssertEqual(rates.fiatCalls, 0)
    }

    func testBareCoinShowsBasePrice() async {
        let a = await crypto("btc")
        XCTAssertEqual(titlesCurrency(a), ["50,000 USD"])
        let b = await crypto("eth", s: settings(base: "EUR"))
        XCTAssertEqual(titlesCurrency(b), ["2,308.5 EUR"])
    }

    func testCryptoLeavesFiatAlone() async {
        for q in ["100 usd to eur", "100 eur", "10 m to ft", "100 usd in eur, gbp", "hello"] {
            let r = await crypto(q)
            XCTAssertNil(r, q)
        }
    }

    func testCryptoErrorRow() async {
        let rates = FakeRates()
        rates.fail = true
        let r = await crypto("1 btc to usd", rates: rates)
        XCTAssertEqual(r?.first?.valid, false)
    }

    func testBaseCurrencyUnknownFallsBack() {
        var s = Settings(); s.baseCurrency = "ZZZ"
        XCTAssertEqual(ConversionRows.defaultTargets(excluding: "USD", settings: s).map(\.code), ["EUR"])
        XCTAssertEqual(ConversionRows.defaultTargets(excluding: "EUR", settings: s).map(\.code), ["USD"])
    }

    func testErrorRowMessageIsClean() {
        let items = ConversionRows.errorRow(RatesError.unavailable("No fiat rates"), context: Context(dataDir: FileManager.default.temporaryDirectory))
        XCTAssertEqual(items.first?.subtitle, "No fiat rates")
    }

    func testPoundIsWeightUnlessAMoneyTargetIsGiven() async {
        let bare = await runDefault("100 pounds")
        XCTAssertTrue(bare[0].hasSuffix("kg"), "\(bare)")
        let toKg = await runDefault("100 pounds to kg")
        XCTAssertEqual(toKg, ["45.359237 kg"])
        let money = await itemsDefault("100 pounds to usd")
        XCTAssertEqual(money.first?.title, "125 USD")
        let back = await runDefault("100 usd to pounds")
        XCTAssertEqual(back, ["80 GBP"])
        let sterling = await runDefault("100 pounds sterling to eur")
        XCTAssertEqual(sterling, ["112.5 EUR"])
        let sign = await runDefault("£100 to usd")
        XCTAssertEqual(sign, ["125 USD"])
    }

    func testNewCurrencyNames() async {
        let a = await runDefault("350 nis to usd"), b = await runDefault("100 shekels to usd"), c = await runDefault("1200 taka to usd")
        XCTAssertEqual(a, ["100 USD"])
        XCTAssertEqual(b, ["28.57 USD"])
        XCTAssertEqual(c, ["10 USD"])
    }

    func testScientificCurrency() {
        let s = Settings()
        let r: (String) -> CurrencyUnit? = { CurrencyLexicon.resolve($0, coins: false) }
        XCTAssertEqual(ConversionParser.parse("1e3 usd to eur", settings: s, resolve: r)?.amount, 1000)
        XCTAssertEqual(ConversionParser.parse("2.5E2 usd to eur", settings: s, resolve: r)?.amount, 250)
        XCTAssertEqual(ConversionParser.parse("1e3 eur", settings: s, resolve: r)?.amount, 1000)
        XCTAssertEqual(ConversionParser.parse("5 eur", settings: s, resolve: r)?.amount, 5)
        XCTAssertNotEqual(ConversionParser.parse("2e to usd", settings: s, resolve: r)?.amount, 2)
    }

    // 1.3 duplicate base currencies produce one target row each
    func testDefaultTargetsDeduplicated() {
        var settings = Settings()
        settings.baseCurrency = "USD, EUR, USD, EUR"
        let codes = ConversionRows.defaultTargets(excluding: "GBP", settings: settings).map(\.code)
        XCTAssertEqual(codes, ["USD", "EUR"])
    }

    // 1.4 coin tables agree
    func testCryptoSymbolsMatchCoinMap() {
        XCTAssertEqual(CryptoSymbols.known, Set(CoinMap.ids.keys))
    }

    func testPepeConverts() async {
        let result = await titlesWorkflow("1 pepe to usd")
        XCTAssertFalse(result.isEmpty)
    }

    func testLeadingDotCurrencyAmount() async {
        let result = await titlesWorkflow(".5 usd to eur")
        XCTAssertEqual(result.count, 1, "\(result)")
        let explicit = await titlesWorkflow("0.5 usd to eur")
        XCTAssertEqual(result, explicit)
    }

    func testTinyCryptoAmountKeepsPrecision() async {
        let result = await titlesWorkflow("1 pepe to usd")
        XCTAssertNotEqual(result.first, "0 USD", "\(result)")
    }

    func testTinyCryptoAmountIsNotZero() async {
        let rows = await runSci(CryptoTool(), "0.000001 usd to btc", TinyRatesSci())
        let title = rows?.first?.title ?? ""
        XCTAssertTrue(title.hasPrefix("1e-11"), title)
        XCTAssertEqual(Double(rows?.first?.mods?.cmd?.arg ?? ""), 1e-11)
    }

    func testCryptoKronaAndSingleOfflineError() async {
        let good = await runSci(CryptoTool(), "1 btc to kr", TinyRatesSci())
        XCTAssertEqual(good?.filter(\.valid).count, 3, "\(good?.map(\.title) ?? [])")
        let rates = TinyRatesSci(); rates.fail = true
        let failed = await runSci(CurrencyTool(), "100 kr to usd", rates)
        XCTAssertEqual(failed?.count, 1, "\(failed?.map(\.title) ?? [])")
        XCTAssertEqual(rates.fiatCalls, 1)
    }

    func testTinyRateSubtitleIsNotZero() {
        let row = round2Run("1 VND to BTC", rates: TinyRatesCased()).first
        XCTAssertEqual(row?.title, "4e-10 BTC")
        XCTAssertEqual(row?.subtitle, "1 VND = 4e-10 BTC")
    }

    func testDollarPrefixesAndRuble() {
        XCTAssertEqual(first("2 c$ to usd")?.title, "1 USD")
        XCTAssertEqual(first("2 ca$ to usd")?.title, "1 USD")
        XCTAssertEqual(first("4 a$ to usd")?.title, "1 USD")
        XCTAssertEqual(first("100 ₽ to usd")?.title, "1 USD")
        XCTAssertEqual(first("40 nio to usd")?.title, "1 USD")
        XCTAssertEqual(first("1 usd to c$")?.title, "2 CAD")
    }
}
