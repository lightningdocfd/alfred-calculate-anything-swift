import XCTest
@testable import CalcCore

private final class StubRates: RatesProviding, @unchecked Sendable {
    func fiatRates() async throws -> RateTable {
        RateTable(base: "USD", rates: ["EUR": 0.9, "GBP": 0.8], fetchedAt: Date(), source: "test")
    }
    func cryptoRates(symbols: [String]) async throws -> RateTable {
        RateTable(base: "USD", rates: ["PEPE": 1_000_000, "BTC": 0.00002], fetchedAt: Date(), source: "test")
    }
}

/// Regression tests for the workflow review findings.
final class ReviewFixTests: XCTestCase {
    private let fixedNow = Date(timeIntervalSince1970: 1_795_447_845)

    private func items(_ query: String, _ settings: Settings = Settings(), language: String = "en_EN") async
        -> [AlfredItem] {
        let ctx = Context(settings: settings, strings: Strings.load(language), rates: StubRates(),
                          now: fixedNow, dataDir: URL(fileURLWithPath: NSTemporaryDirectory()))
        return await Engine(tools: DefaultEngine.tools(settings: settings)).run(query, context: ctx).items
    }

    private func titles(_ query: String, _ settings: Settings = Settings()) async -> [String] {
        await items(query, settings).map(\.title)
    }

    // 1.1 business days
    func testBusinessDaysMidWeekBoundaries() async {
        let thuFri = await titles("time business days between 2026-11-26 and 2026-11-27")
        XCTAssertEqual(thuFri.first, "1 day")
        let satSun = await titles("time business days between 2026-11-28 and 2026-11-29")
        XCTAssertEqual(satSun.first, "0 days")
        let friMon = await titles("time business days between 2026-11-27 and 2026-11-30")
        XCTAssertEqual(friMon.first, "1 day")
        let sunMon = await titles("time business days between 2026-11-29 and 2026-11-30")
        XCTAssertEqual(sunMon.first, "1 day")
        let monFri = await titles("time business days between 2026-11-23 and 2026-11-27")
        XCTAssertEqual(monFri.first, "4 days")
    }

    // 1.2 localized date format default
    func testPlistTimeFormatDefaultIsEmpty() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("info.plist"), encoding: .utf8)
        let marker = try XCTUnwrap(text.range(of: "<string>time_format</string>"))
        let before = String(text[..<marker.lowerBound])
        let configStart = try XCTUnwrap(before.range(of: "<key>config</key>", options: .backwards))
        let block = String(before[configStart.lowerBound...])
        XCTAssertTrue(block.contains("<key>default</key>\n\t\t\t\t<string></string>"),
                      "time_format default must be empty so the language pack long format applies")
    }

    func testSpanishDefaultTimeFormatIsLocalised() async {
        var settings = Settings()
        settings.language = "es_ES"
        let out = await items("time now", settings, language: "es_ES")
        XCTAssertTrue(out.first?.title.contains(" de ") == true, "\(out.map(\.title))")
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
        let result = await titles("1 pepe to usd")
        XCTAssertFalse(result.isEmpty)
    }

    // 1.5 lakh and crore conversions
    func testLakhCroreUnitConversions() async {
        let lakhToCrore = await titles("10 lakh to crore")
        XCTAssertEqual(lakhToCrore.first?.hasPrefix("0.1"), true, "\(lakhToCrore)")
        let croreToLakh = await titles("1 crore to lakh")
        XCTAssertEqual(croreToLakh.first?.hasPrefix("100"), true, "\(croreToLakh)")
        let lakhToMillion = await titles("5 lakh to million")
        XCTAssertEqual(lakhToMillion.first?.hasPrefix("0.5"), true, "\(lakhToMillion)")
    }

    func testIndianMultiplierStillExpands() async {
        let sum = await titles("5 lakh + 1")
        XCTAssertEqual(sum.first, "500,001")
        let huge = ToolSupport.expandIndianMultipliers("1e305 crore", settings: Settings())
        XCTAssertFalse(huge.contains("inf"))
    }

    // 1.6 compound units
    func testCompoundUnitsNoDuplicates() async {
        let result = await titles("1 m 50 cm")
        XCTAssertEqual(result.count, Set(result).count, "\(result)")
        XCTAssertEqual(result.count, 2)
    }

    // 1.7 leading zero is never a thousands group
    func testLeadingZeroDecimalUnderCommaSeparator() {
        var comma = Settings()
        comma.decimalSeparator = ","
        comma.thousandsSeparator = "."
        XCTAssertEqual(NumberFormat.parse("0.123", settings: comma), 0.123)
        XCTAssertEqual(NumberFormat.parse("1.123", settings: comma), 1123)
        let dot = Settings()
        XCTAssertEqual(NumberFormat.parse("0,123", settings: dot), 0.123)
        XCTAssertEqual(NumberFormat.parse("1,123", settings: dot), 1123)
    }

    // 2.1 raw copy of huge values
    func testFactorialRawCopyIsScientific() async {
        let result = await items("100!")
        XCTAssertLessThan(result.first?.mods?.cmd?.arg.count ?? 999, 40)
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

    // 2.4 tip rounding note
    func testTipRoundingNoteAgreesWithDisplay() async {
        let result = await items("tip 2.01 at 0% split 2")
        XCTAssertEqual(result.first?.title, "Each pays 1.01")
        XCTAssertTrue(result.first?.subtitle.contains("shares add up to 2.02") == true,
                      "\(result.first?.subtitle ?? "")")
    }

    // 2.5 vat prefix accepts exclude words with a rate
    func testVatPrefixDirection() async {
        let excl = await titles("vat 100 excl 21%")
        XCTAssertEqual(excl.count, 3, "\(excl)")
        XCTAssertTrue(excl.last?.contains("82.64") == true, "\(excl)")
        let minus = await titles("vat 100 - 21%")
        XCTAssertTrue(minus.last?.contains("82.64") == true, "\(minus)")
    }

    // 2.7 minor
    func testKelvinDefaultTargets() async {
        let result = await titles("100 kelvin")
        XCTAssertEqual(result.count, 2, "\(result)")
    }

    func testNegativePrefixedRadixIsError() async {
        let result = await items("-0xff to dec")
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.valid, false)
    }

    func testFractionNegativeApproximation() async {
        let result = await titles("frac -0.3333333")
        XCTAssertTrue(result.contains { $0.hasPrefix("≈ -1/3") }, "\(result)")
    }

    func testLeadingDotCurrencyAmount() async {
        let result = await titles(".5 usd to eur")
        XCTAssertEqual(result.count, 1, "\(result)")
        let explicit = await titles("0.5 usd to eur")
        XCTAssertEqual(result, explicit)
    }

    func testColorEqualsWithoutSpaces() async {
        let result = await titles("#ff8800=rgb")
        XCTAssertEqual(result.count, 1, "\(result)")
    }

    func testDataStorageRawUsesConfiguredDecimals() async {
        var settings = Settings()
        settings.decimals = 12
        let result = await items("123456.78901 byte to gb", settings)
        let raw = result.first?.mods?.cmd?.arg ?? ""
        XCTAssertFalse(raw.contains("e"), raw)
        XCTAssertGreaterThanOrEqual(raw.count, 14, raw)
    }

    func testSettingsValidatesAndAcceptsCommaDecimals() {
        let bad = Settings(environment: ["currency_cache_hours": "inf"])
        XCTAssertEqual(bad.fiatCacheHours, 6)
        let negative = Settings(environment: ["currency_cache_hours": "-3"])
        XCTAssertEqual(negative.fiatCacheHours, 6)
        let comma = Settings(environment: ["vat_percentage": "21,5", "currency_cache_hours": "1,5",
                                           "crypto_cache_minutes": "2"])
        XCTAssertEqual(comma.vatPercentage, 21.5)
        XCTAssertEqual(comma.fiatCacheHours, 1.5)
        XCTAssertEqual(comma.cryptoCacheMinutes, 2)
    }

    func testPlistOptionalArgumentsAndMinusGuard() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("info.plist"), encoding: .utf8)
        for word in ["vat", "time"] {
            let key = try XCTUnwrap(text.range(of: "<string>\(word)</string>"))
            let head = String(text[..<key.lowerBound])
            let type = try XCTUnwrap(head.range(of: "<key>argumenttype</key>", options: .backwards))
            XCTAssertTrue(head[type.upperBound...].contains("<integer>1</integer>"), word)
        }
        XCTAssertTrue(text.contains("case \"$1\" in [0-9.(a-zA-Z]*) ./calc -- \"-$1\""))
    }

    func testMinusFunctionQueriesEvaluate() async {
        let result = await titles("-sqrt(16)")
        XCTAssertEqual(result.first, "-4")
    }

    func testPercentOnRightOfMultiplication() async {
        let product = await titles("3 * 20%")
        XCTAssertEqual(product.first, "0.6")
        let chain = await titles("100 * 10% + 1")
        XCTAssertEqual(chain.first, "11")
        let modulo = await titles("10 * 5 % 3")
        XCTAssertEqual(modulo.first, "2")
    }

    func testTinyCryptoAmountKeepsPrecision() async {
        let result = await titles("1 pepe to usd")
        XCTAssertNotEqual(result.first, "0 USD", "\(result)")
    }

    func testVatGluedSignRate() async {
        let result = await titles("vat 100 -21%")
        XCTAssertEqual(result.count, 3, "\(result)")
        XCTAssertTrue(result.first?.contains("-21") == true, "\(result)")
    }

    func testUnitErrorIsLocalised() async {
        var settings = Settings()
        settings.language = "es_ES"
        let result = await items("10 kg to m", settings, language: "es_ES")
        XCTAssertTrue(result.first?.title.contains("no se puede") == true, "\(result.map(\.title))")
    }

    func testUntilTodayWithoutYearDoesNotRollOver() async {
        let today = TimeCal.civil(fixedNow, TimeZone.current)
        let text = String(format: "%04d-%02d-%02d", today.y, today.m, today.d)
        let result = await titles("days until \(text)")
        XCTAssertFalse(result.first?.contains("365") == true, "\(result)")
        let implicit = await titles("days until \(today.d) \(["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"][today.m - 1])")
        XCTAssertNotEqual(implicit.first, "365 days", "\(implicit)")
    }

    func testSettingsRejectsThousandsCommas() {
        XCTAssertEqual(Settings(environment: ["vat_percentage": "1,000"]).vatPercentage, 16)
        XCTAssertEqual(Settings(environment: ["vat_percentage": "7,5"]).vatPercentage, 7.5)
    }
}
