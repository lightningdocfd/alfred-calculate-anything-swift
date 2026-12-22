import XCTest
@testable import CalcCore

/// Language packs, decimal separators and Indian number words.
final class LocaleTests: XCTestCase {
    private var indian: Settings { var s = Settings(); s.numberGrouping = .indian; return s }
    private func ctx(_ s: Settings) -> Context { var c = Context(dataDir: URL(fileURLWithPath: NSTemporaryDirectory())); c.settings = s; return c }
    private func firstIndian(_ q: String, _ s: Settings = Settings()) async -> String? {
        await UnitsTool().evaluate(q, context: ctx(s))?.first?.title
    }
    private final class ResultBox: @unchecked Sendable { var value: [AlfredItem]? }
    private func runLanguage(_ tool: Tool, _ q: String, lang: String) -> [AlfredItem]? {
        var s = Settings(); s.language = lang
        let ctx = Context(settings: s, strings: Strings.load(lang), dataDir: FileManager.default.temporaryDirectory)
        let box = ResultBox()
        let sem = DispatchSemaphore(value: 0)
        Task { box.value = await tool.evaluate(q, context: ctx); sem.signal() }
        sem.wait()
        return box.value
    }
    private func mathCased(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? { miscBlockingEvaluate(MathTool(), q, s) }
    private func runEngine(_ q: String, _ s: Settings = Settings()) -> [AlfredItem] {
        final class Box: @unchecked Sendable { var value: [AlfredItem] = [] }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let ctx = Context(settings: s, dataDir: URL(fileURLWithPath: "/tmp"))
        Task.detached { box.value = await Engine(tools: DefaultEngine.tools(settings: s)).run(q, context: ctx).items; done.signal() }
        done.wait()
        return box.value
    }
    private func firstEngine(_ q: String, _ s: Settings = Settings()) -> String? { runEngine(q, s).first?.title }
    private final class Box: @unchecked Sendable { var value: [AlfredItem]? }
    private func eval(_ tool: Tool, _ q: String, lang: String = "en_EN", now: Date = Date(timeIntervalSince1970: 1_795_447_845)) -> [AlfredItem]? {
        let ctx = Context(strings: Strings.load(lang), now: now, dataDir: URL(fileURLWithPath: "/tmp"))
        let box = Box(), done = DispatchSemaphore(value: 0)
        Task.detached { box.value = await tool.evaluate(q, context: ctx); done.signal() }
        done.wait()
        return box.value
    }
    private func radix(_ q: String, lang: String = "en_EN") -> [AlfredItem]? { eval(RadixTool(), q, lang: lang) }
    private let ny = TimeZone(identifier: "America/New_York")!
    private func time(_ q: String, lang: String = "en_EN", formats: [String]? = nil, now: Date = Date(timeIntervalSince1970: 1_795_447_845)) -> [AlfredItem]? {
        var o = TimeOptions(zone: ny)
        if let f = formats { o.formats = f }
        return eval(TimeTool(options: o), q, lang: lang, now: now)
    }
    private func runGrouped(_ q: String, _ s: Settings = Settings()) async -> [String] {
        let ctx = Context(settings: s, rates: nil, dataDir: URL(fileURLWithPath: NSTemporaryDirectory()))
        return await Engine(tools: DefaultEngine.tools()).run(q, context: ctx).items.map(\.title)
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
    private func comma() -> Settings {
        var settings = Settings(); settings.decimalSeparator = ","; settings.thousandsSeparator = "."
        return settings
    }
    private func mathSci(_ query: String, _ settings: Settings = Settings()) -> String? {
        miscBlockingEvaluate(MathTool(), query, settings)?.first?.title
    }
    private func units(_ query: String) -> [AlfredItem]? { miscBlockingEvaluate(UnitsTool(), query, Settings()) }
    // 2026-11-23 15:30:45 UTC (Monday 10:30:45 in New York)
    private let now: TimeInterval = 1_795_447_845
    private func runAmounts(_ query: String, zone: String = "America/New_York", comma: Bool = false,
                            nowAt: TimeInterval? = nil) -> [AlfredItem]? {
        var opts = TimeOptions(zone: TimeZone(identifier: zone) ?? .current)
        opts.formats = ["Y-m-d H:i:s"]
        var settings = Settings()
        if comma { settings.decimalSeparator = ","; settings.thousandsSeparator = "." }
        let ctx = Context(settings: settings, now: Date(timeIntervalSince1970: nowAt ?? now),
                          dataDir: URL(fileURLWithPath: "/tmp"))
        final class Box: @unchecked Sendable { var value: [AlfredItem]? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let tool = TimeTool(options: opts)
        Task.detached { box.value = await tool.evaluate(query, context: ctx); done.signal() }
        done.wait()
        return box.value
    }
    private func firstAmounts(_ query: String, zone: String = "America/New_York", comma: Bool = false,
                              nowAt: TimeInterval? = nil) -> String? {
        runAmounts(query, zone: zone, comma: comma, nowAt: nowAt)?.first?.title
    }
    private func titlesRewrite(_ query: String) -> [String] { round2Run(query).map(\.title) }

    func testBareLakhShowsNumber() async {
        let out = await Engine(tools: DefaultEngine.tools()).run("10 lakh", context: Context(settings: Settings(), dataDir: URL(fileURLWithPath: "/tmp")))
        XCTAssertEqual(out.items.first?.title, "1,000,000")
    }

    func testTieRoundingIsHalfAwayFromZero() {
        XCTAssertEqual(NumberFormat.plain(1.005, decimals: 2), "1.01")
        XCTAssertEqual(NumberFormat.plain(2.675, decimals: 2), "2.68")
        XCTAssertEqual(NumberFormat.plain(0.125, decimals: 2), "0.13")
        XCTAssertEqual(NumberFormat.plain(2.5, decimals: 0), "3")
        XCTAssertEqual(NumberFormat.plain(-2.5, decimals: 0), "-3")
        XCTAssertEqual(NumberFormat.plain(1e300, decimals: 2).first, "1")
    }

    func testDecimalsClamped() {
        XCTAssertEqual(Settings(environment: ["decimals": "99999999999"]).decimals, 12)
        XCTAssertEqual(Settings(environment: ["decimals": "400"]).decimals, 12)
        XCTAssertEqual(Settings(environment: ["decimals": "-3"]).decimals, 0)
        XCTAssertEqual(NumberFormat.plain(1.0 / 3.0, decimals: 400), "0.333333333333")
    }

    func testParseDetectsSeparators() {
        let dot = Settings()
        var comma = Settings(); comma.decimalSeparator = ","; comma.thousandsSeparator = "."
        XCTAssertEqual(NumberFormat.parse("1.234,56", settings: dot), 1234.56)
        XCTAssertEqual(NumberFormat.parse("1,234.56", settings: comma), 1234.56)
        XCTAssertEqual(NumberFormat.parse("1.5", settings: comma), 1.5)
        XCTAssertEqual(NumberFormat.parse("1,5", settings: dot), 1.5)
        XCTAssertEqual(NumberFormat.parse("1,234", settings: dot), 1234)
        XCTAssertEqual(NumberFormat.parse("1.234", settings: comma), 1234)
        XCTAssertEqual(NumberFormat.parse("1,234,567", settings: dot), 1234567)
        XCTAssertNil(NumberFormat.parse("abc", settings: dot))
    }

    func testGroupingFormat() {
        XCTAssertEqual(NumberFormat.display(123456789, settings: indian), "12,34,56,789")
        XCTAssertEqual(NumberFormat.display(-1000000, settings: indian), "-10,00,000")
        XCTAssertEqual(NumberFormat.display(123456.5, settings: indian), "1,23,456.5")
        XCTAssertEqual(NumberFormat.display(999, settings: indian), "999")
        XCTAssertEqual(NumberFormat.display(1000, settings: indian), "1,000")
        XCTAssertEqual(NumberFormat.display(123456789, settings: Settings()), "123,456,789")
    }

    func testSettingFromEnvironment() {
        XCTAssertEqual(Settings(environment: ["number_grouping": "indian"]).numberGrouping, .indian)
        XCTAssertEqual(Settings(environment: ["number_grouping": "western"]).numberGrouping, .western)
        XCTAssertEqual(Settings(environment: ["number_grouping": "bogus"]).numberGrouping, .western)
        XCTAssertEqual(Settings(environment: [:]).numberGrouping, .western)
    }

    func testMultiplierWords() async {
        var got = await firstIndian("10 lakh"); XCTAssertEqual(got, "1,000,000")
        got = await firstIndian("10 lakh", indian); XCTAssertEqual(got, "10,00,000")
        got = await firstIndian("2 crore"); XCTAssertEqual(got, "20,000,000")
        got = await firstIndian("1 lac"); XCTAssertEqual(got, "100,000")
        got = await firstIndian("1 crore to million"); XCTAssertEqual(got, "10 million")
        got = await firstIndian("2.5 lakh to thousand"); XCTAssertEqual(got, "250 thousand")
        got = await firstIndian("3 lakh m to km"); XCTAssertEqual(got, "300 km")
    }

    func testExpandHelper() {
        let s = Settings()
        XCTAssertEqual(ToolSupport.expandIndianMultipliers("5 lakh usd to eur", settings: s), "500000 usd to eur")
        XCTAssertEqual(ToolSupport.expandIndianMultipliers("1.5 crore eur", settings: s), "15000000 eur")
        XCTAssertEqual(ToolSupport.expandIndianMultipliers("10 lakhs", settings: s), "1000000")
        XCTAssertEqual(ToolSupport.expandIndianMultipliers("10 lakhmi", settings: s), "10 lakhmi")
        XCTAssertEqual(ToolSupport.expandIndianMultipliers("5 usd to eur", settings: s), "5 usd to eur")
    }

    func testEveryPackHasTheSameKeysAndPlaceholders() {
        let en = LanguagePacks.en
        for (code, json) in LanguagePacks.json {
            let pack = Strings.decode(json)
            XCTAssertEqual(Set(pack.keys), Set(en.keys), code)
            for (k, v) in pack {
                XCTAssertEqual(v.components(separatedBy: "%@").count, en[k]!.components(separatedBy: "%@").count, "\(code).\(k) placeholder count")
                XCTAssertFalse(v.contains("%s"), "\(code).\(k) uses %s placeholder")
            }
        }
    }

    func testLoadResolution() {
        XCTAssertEqual(Strings.load("es_ES")["vat_empty"], "Ingresa un valor para procesar")
        XCTAssertEqual(Strings.load("es-es")["vat_empty"], "Ingresa un valor para procesar")
        XCTAssertEqual(Strings.load("sv")["vat_empty"], "Fyll i ett korrekt värde")
        XCTAssertEqual(Strings.load("xx_XX")["vat_empty"], "Enter a value to process")
        XCTAssertEqual(Strings.load("")["vat_empty"], "Enter a value to process")
        XCTAssertEqual(Strings.load("_")["vat_empty"], "Enter a value to process")
    }

    func testToolsUseTranslatedStrings() {
        XCTAssertEqual(runLanguage(PercentageTool(), "50 is what % of 200", lang: "es_ES")?.first?.title, "50 es 25% de 200")
        XCTAssertEqual(runLanguage(PercentageTool(), "50 is what % of 200", lang: "es_ES")?.first?.subtitle, "Presiona enter para copiar el valor al clipboard")
        XCTAssertEqual(runLanguage(PercentageTool(), "50 is what % of 200", lang: "sv_SE")?.first?.title, "50 är 25% av 200")
        XCTAssertEqual(runLanguage(MathTool(), "1/0", lang: "sv_SE")?.first?.title, "Kan inte dividera med noll")
        XCTAssertEqual(runLanguage(MathTool(), "1/0", lang: "en_EN")?.first?.title, "Cannot divide by zero")
        XCTAssertEqual(runLanguage(VatTool(), "100 vat", lang: "es_ES")?.first?.title, "IVA de 100 = 16")
    }

    // 10
    func testMalformedThousandsGroupRejectedUnderUSDefaults() {
        XCTAssertNil(NumberFormat.parse("12,3456", settings: Settings()))
        XCTAssertNil(mathCased("12,3456 + 0"))
        XCTAssertEqual(NumberFormat.parse("12,345", settings: Settings()), 12345)
        XCTAssertEqual(NumberFormat.parse("1,5", settings: Settings()), 1.5)
        var eu = Settings(); eu.decimalSeparator = ","; eu.thousandsSeparator = "."
        XCTAssertEqual(NumberFormat.parse("1.2345", settings: eu), 1.2345)
    }

    func testCommaDecimalSettingConsistent() {
        var s = Settings(); s.decimalSeparator = ","; s.thousandsSeparator = "."
        XCTAssertEqual(firstEngine("1.5 + 1", s), "2,5")
        XCTAssertEqual(firstEngine("1.2345 + 1", s), "2,23")
        XCTAssertEqual(firstEngine("1.234 + 1", s), "1.235")
        XCTAssertEqual(firstEngine("1.234.567 + 1", s), "1.234.568")
        XCTAssertNil(NumberFormat.parse("12,3456", settings: Settings()))
    }

    // MARK: radix strings

    func testRadixKeysExistInEveryPack() {
        for (code, json) in LanguagePacks.json {
            let pack = Strings.decode(json)
            for k in ["error_radix_invalid", "radix_binary", "radix_octal", "radix_decimal", "radix_hex", "radix_copy_prefix", "radix_copy_no_prefix"] {
                XCTAssertNotNil(pack[k], "\(code).\(k)")
            }
        }
    }

    func testRadixLocalised() {
        let es = radix("255 to hex", lang: "es_ES")?.first
        XCTAssertEqual(es?.subtitle, "decimal 255 → hexadecimal")
        XCTAssertEqual(es?.mods?.cmd?.subtitle, "Copiar con prefijo 0x")
        XCTAssertEqual(radix("255 to dec", lang: "es_ES")?.first?.mods?.cmd?.subtitle, "Copiar sin prefijo")
        XCTAssertEqual(radix("0xfg to dec", lang: "es_ES")?.first?.title, "Ingresa un número entero de 0 a 18446744073709551615")
        XCTAssertEqual(radix("0xfg to dec", lang: "sv_SE")?.first?.title, "Ange ett heltal från 0 till 18446744073709551615")
        XCTAssertEqual(radix("255 to hex")?.first?.subtitle, "decimal 255 → hex")
        XCTAssertEqual(radix("255 to dec")?.first?.mods?.cmd?.subtitle, "Copy with no prefix")
    }

    // MARK: dates

    func testSpanishAndSwedishDatesHaveNoEnglishOrdinals() {
        XCTAssertEqual(time("now", lang: "es_ES")?.first?.title, "23 de noviembre de 2026, 10:30:45")
        XCTAssertEqual(time("now", lang: "sv_SE")?.first?.title, "23 november 2026, 10:30:45")
        XCTAssertEqual(time("now", lang: "es_ES", formats: ["F jS, Y"])?.first?.title, "noviembre 23, 2026")
        XCTAssertEqual(time("now", formats: ["F jS, Y"])?.first?.title, "November 23rd, 2026")
        XCTAssertEqual(time("2026-12-31", formats: ["F jS"])?.first?.title, "December 31st")
    }

    func testUntilSubtitleEchoesLocalisedDate() {
        let es = time("days until 31 december", lang: "es_ES")?.first?.subtitle ?? ""
        XCTAssertTrue(es.hasSuffix("31 de diciembre de 2026"), es)
        let sv = time("days until 31 december", lang: "sv_SE")?.first?.subtitle ?? ""
        XCTAssertTrue(sv.hasSuffix("31 december 2026"), sv)
        XCTAssertEqual(time("days until 31 december")?.first?.subtitle, "days until 31 december")
    }

    // MARK: wording

    func testSpanishWording() {
        let es = Strings.load("es_ES")
        XCTAssertTrue(es["copy_with_unit"].hasSuffix("con unidad"), es["copy_with_unit"])
        XCTAssertEqual(es["color_fail"], "no cumple")
    }

    func testIndianGroupingParses() {
        let s = Settings()
        XCTAssertEqual(NumberFormat.parse("12,34,567", settings: s), 1234567)
        XCTAssertEqual(NumberFormat.parse("1,00,000", settings: s), 100000)
        XCTAssertEqual(NumberFormat.parse("12,34,567.5", settings: s), 1234567.5)
        for bad in ["1,2,3,4", "1,,2", "12,3456", "123,45,678", "1,234,56"] { XCTAssertNil(NumberFormat.parse(bad, settings: s), bad) }
    }

    func testIndianInputInTools() async {
        var got = await runGrouped("12,34,567 + 1"); XCTAssertEqual(got.first, "1,234,568")
        got = await runGrouped("12,34,567 km to m"); XCTAssertTrue(got.first?.contains("1,234,567,000") ?? false, "\(got)")
        got = await runGrouped("1,00,000 m to km"); XCTAssertTrue(got.first?.contains("100") ?? false, "\(got)")
        got = await runGrouped("20% of 12,34,567"); XCTAssertFalse(got.isEmpty)
        got = await runGrouped("vat 12,34,567"); XCTAssertFalse(got.isEmpty)
    }

    func testRoundTrip() {
        for grouping in [NumberGrouping.indian, .western] {
            for comma in [false, true] {
                var s = Settings(); s.numberGrouping = grouping; s.decimals = 3
                if comma { s.decimalSeparator = ","; s.thousandsSeparator = "." }
                var v = 1.0
                for i in 0..<200 {
                    for x in [v, -v, v + 0.5, v / 7] {
                        let shown = NumberFormat.display(x, settings: s)
                        let want = Double(NumberFormat.plain(x, decimals: 3))!
                        XCTAssertEqual(NumberFormat.parse(shown, settings: s), want, "\(shown) \(grouping) \(comma)")
                    }
                    v = v * 1.37 + Double(i % 5)
                    if v > 1e13 { v = 3 }
                }
            }
        }
    }

    func testMultipliersExpandedCentrally() async {
        var got = await runGrouped("20% of 1 crore"); XCTAssertTrue(got.contains { $0.contains("2,000,000") }, "\(got)")
        got = await runGrouped("1 crore to hex"); XCTAssertTrue(got.contains { $0.uppercased().contains("989680") }, "\(got)")
        got = await runGrouped("1 crore vat"); XCTAssertFalse(got.isEmpty)
        got = await runGrouped("1 crore px to em"); XCTAssertFalse(got.isEmpty)
        got = await runGrouped("1 crore mb to gb"); XCTAssertTrue(got.contains { $0.contains("10,000") }, "\(got)")
        let s = Settings()
        let once = ToolSupport.expandIndianMultipliers("1 crore", settings: s)
        XCTAssertEqual(ToolSupport.expandIndianMultipliers(once, settings: s), once)
        XCTAssertEqual(ToolSupport.expandIndianMultipliers("#1 lakh 12:5 crore", settings: s), "#1 lakh 12:5 crore")
    }

    func testSpanishDefaultTimeFormatIsLocalised() async {
        var settings = Settings()
        settings.language = "es_ES"
        let out = await items("time now", settings, language: "es_ES")
        XCTAssertTrue(out.first?.title.contains(" de ") == true, "\(out.map(\.title))")
    }

    func testIndianMultiplierStillExpands() async {
        let sum = await titlesWorkflow("5 lakh + 1")
        XCTAssertEqual(sum.first, "500,001")
        let huge = ToolSupport.expandIndianMultipliers("1e305 crore", settings: Settings())
        XCTAssertFalse(huge.contains("inf"))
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

    func testUnitErrorIsLocalised() async {
        var settings = Settings()
        settings.language = "es_ES"
        let result = await items("10 kg to m", settings, language: "es_ES")
        XCTAssertTrue(result.first?.title.contains("no se puede") == true, "\(result.map(\.title))")
    }

    func testSettingsRejectsThousandsCommas() {
        XCTAssertEqual(Settings(environment: ["vat_percentage": "1,000"]).vatPercentage, 16)
        XCTAssertEqual(Settings(environment: ["vat_percentage": "7,5"]).vatPercentage, 7.5)
    }

    func testCommaFractionNeedsSeconds() {
        XCTAssertFalse(round2Run("2026-05-01 12:00,2026").contains { $0.title.contains("12:00:12") })
        XCTAssertEqual(round2Run("2026-02-29T12:00:00,5Z").first?.subtitle, "Enter a valid date")
    }

    func testScientificUsesDecimalComma() {
        XCTAssertEqual(mathSci("1,5e20 * 1", comma()), "1,5e+20")
        XCTAssertEqual(mathSci("1,5e16 + 1", comma()), "1,5e+16")
        XCTAssertEqual(mathSci("1.5e20 * 1"), "1.5e+20")
        XCTAssertEqual(ToolSupport.show(1.5e20, comma()), "1,5e+20")
    }

    func testLakhWithExponent() {
        XCTAssertEqual(mathSci("1e-8 lakh * 1"), "0.001")
        XCTAssertEqual(units("1e-8 lakh")?.first?.title, "0.001")
        XCTAssertEqual(units("5 lakh")?.first?.title, "500,000")
        XCTAssertEqual(mathSci("-5 lakh + 0"), "-500,000")
    }

    func testDecimalCommaAmounts() {
        XCTAssertEqual(firstAmounts("time 2026-12-25 + 1,5 days", comma: true), "2026-12-26 12:00:00")
        XCTAssertEqual(firstAmounts("time 2026-12-25 + 1.5 days"), "2026-12-26 12:00:00")
        XCTAssertEqual(firstAmounts("time +1,5 days", comma: true), "2026-11-24 22:30:45")
    }

    func testTinyLakhKeepsPrecision() {
        XCTAssertEqual(titlesRewrite("1e-20 lakh").first, "1e-15")
    }

    func testLakhBeforeCommaTargetList() {
        XCTAssertEqual(titlesRewrite("10 lakh to crore, lakh"), ["0.1 crore", "10 lakh"])
    }

    func testMalformedSeparatorsRejected() {
        let s = Settings()
        for t in ["0.1.2", "1..2", "1,,2", "1,2,3", "1,234.5.6", "1.2,3,4", "1,23.4"] {
            XCTAssertNil(NumberFormat.parse(t, settings: s), t)
        }
        for q in ["0.1.2+1", "1..2+1", "1,,2+1", "1,2,3+1"] { XCTAssertNil(mathCased(q), q) }
        XCTAssertEqual(NumberFormat.parse("1,234.56", settings: s), 1234.56)
        XCTAssertEqual(NumberFormat.parse("1.234,56", settings: s), 1234.56)
        XCTAssertEqual(NumberFormat.parse("1,234", settings: s), 1234)
        XCTAssertEqual(NumberFormat.parse("1.234", settings: s), 1.234)
        XCTAssertEqual(NumberFormat.parse("1,234,567.5", settings: s), 1234567.5)
        XCTAssertEqual(NumberFormat.parse("-200", settings: s), -200)
        XCTAssertEqual(NumberFormat.parse(".5", settings: s), 0.5)
    }
}
