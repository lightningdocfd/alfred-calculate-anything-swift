import XCTest
@testable import CalcCore

/// Round-eight decisions and low-severity defect reproducers.
final class Round8VatTests: XCTestCase {
    private func titles(_ query: String) -> [String] { round2Run(query).map(\.title) }

    func testInclusiveShowsMinusFirst() {
        let queries = ["vat 121 incl 21%", "vat 121 inc 21%", "vat 121 incl. 21%",
                       "121 incl vat 21%", "121 inc vat at 21%", "vat 121 incl vat 21%"]
        for query in queries {
            let rows = titles(query)
            XCTAssertEqual(rows.count, 3, query)
            XCTAssertEqual(rows.first, "121 minus VAT = 100", query)
            XCTAssertEqual(Set(rows), ["121 minus VAT = 100", "VAT of 121 = 25.41", "121 plus VAT = 146.41"], query)
        }
    }

    func testExclusiveShowsPlusFirst() {
        let queries = ["vat 100 excl 21%", "vat 100 exc 21%", "vat 100 excl. 21%",
                       "vat 100 ex 21%", "100 excl vat 21%", "100 exc vat at 21%"]
        for query in queries {
            let rows = titles(query)
            XCTAssertEqual(rows.count, 3, query)
            XCTAssertEqual(rows.first, "100 plus VAT = 121", query)
            XCTAssertEqual(Set(rows), ["100 plus VAT = 121", "VAT of 100 = 21", "100 minus VAT = 82.64"], query)
        }
    }

    func testSignFormsStillSelectOneRow() {
        XCTAssertEqual(titles("vat 100 - 21%"), ["100 minus VAT = 82.64"])
        XCTAssertEqual(titles("vat 100 + 21%"), ["100 plus VAT = 121"])
        XCTAssertEqual(titles("121 with vat 21%"), ["121 plus VAT = 146.41"])
        XCTAssertEqual(titles("100 without vat 21%"), ["100 minus VAT = 82.64"])
    }

    func testGluedSignIsNegativeRate() {
        XCTAssertEqual(titles("vat 100 -10%"), titles("vat 100 at -10%"))
        XCTAssertEqual(titles("vat 100 -10%").first, "VAT of 100 = -10")
        XCTAssertEqual(titles("vat 100 +10%").first, "VAT of 100 = 10")
    }

    func testNegativeAmountIsInvalid() {
        for query in ["vat -100", "vat -100 at 5%", "vat - 100"] {
            let items = round2Run(query)
            XCTAssertEqual(items.count, 1, query)
            XCTAssertEqual(items.first?.title, "Invalid input", query)
            XCTAssertEqual(items.first?.valid, false, query)
        }
    }
}

final class Round8MathTests: XCTestCase {
    private func math(_ query: String) -> String? { miscBlockingEvaluate(MathTool(), query, Settings())?.first?.title }

    func testModuloAboveTwoToFiftyThreeUsesDecimalDigits() {
        XCTAssertEqual(math("1e23 % 3"), "1")
        XCTAssertEqual(math("1e23 % 7"), "5")
        XCTAssertEqual(math("1e16 % 7"), "4")
        XCTAssertEqual(math("2^53 % 3"), "2")
        XCTAssertEqual(math("-1e23 % 7"), "-5")
    }
}

final class Round8OverflowTests: XCTestCase {
    private func item(_ query: String, _ settings: Settings = Settings()) -> AlfredItem? {
        round2Run(query, settings).first
    }

    func testOverflowSaysTooLarge() {
        for query in ["1e308*10", "10^400", "-1e308*10", "2**2000", "1e1000 + 1", "exp(1000)", "171!", "(-10)^401"] {
            XCTAssertEqual(item(query)?.title, "Invalid input", query)
            XCTAssertEqual(item(query)?.subtitle, "Result is too large", query)
            XCTAssertEqual(item(query)?.valid, false, query)
        }
    }

    func testDividingByAnOverflowSaysTooSmall() {
        for query in ["1/10^400", "1 + 1/(10^400)", "1 + 17/(45^256)", "1/1e1000", "5 / (2 * 10^400)"] {
            XCTAssertEqual(item(query)?.title, "Invalid input", query)
            XCTAssertEqual(item(query)?.subtitle, "Result is too small", query)
        }
        XCTAssertEqual(item("1/(1/10^400)")?.subtitle, "Result is too large")
    }

    func testOtherDomainErrorsKeepPlainSubtitle() {
        XCTAssertEqual(item("sqrt(-1)")?.subtitle, "")
        XCTAssertEqual(item("2.5!")?.subtitle, "")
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
}

private final class Round8Rates: RatesProviding, @unchecked Sendable {
    func fiatRates() async throws -> RateTable {
        RateTable(base: "USD", rates: ["CAD": 2, "AUD": 4, "RUB": 100, "NIO": 40], fetchedAt: Date(), source: "fake")
    }
    func cryptoRates(symbols: [String]) async throws -> RateTable { throw RatesError.unavailable("none") }
}

final class Round8CurrencyTests: XCTestCase {
    private func first(_ query: String) -> AlfredItem? { round2Run(query, rates: Round8Rates()).first }

    func testDollarPrefixesAndRuble() {
        XCTAssertEqual(first("2 c$ to usd")?.title, "1 USD")
        XCTAssertEqual(first("2 ca$ to usd")?.title, "1 USD")
        XCTAssertEqual(first("4 a$ to usd")?.title, "1 USD")
        XCTAssertEqual(first("100 ₽ to usd")?.title, "1 USD")
        XCTAssertEqual(first("40 nio to usd")?.title, "1 USD")
        XCTAssertEqual(first("1 usd to c$")?.title, "2 CAD")
    }
}

final class Round8SettingsTests: XCTestCase {
    private func data(_ query: String, _ settings: Settings = Settings()) -> String? {
        miscBlockingEvaluate(DataStorageTool(), query, settings)?.first?.title
    }
    private func first(_ query: String, _ settings: Settings = Settings()) -> String? {
        round2Run(query, settings).first?.title
    }
    private let bits = Settings(environment: ["size_b_unit": "bits"])
    private let small = Settings(environment: ["calorie_unit": "small"])

    func testSizeSettingParsing() {
        XCTAssertEqual(Settings().sizeBUnit, .bytes)
        XCTAssertEqual(bits.sizeBUnit, .bits)
        XCTAssertEqual(Settings(environment: ["size_b_unit": " Bits "]).sizeBUnit, .bits)
        XCTAssertEqual(Settings(environment: ["size_b_unit": "bytes"]).sizeBUnit, .bytes)
        XCTAssertEqual(Settings(environment: ["size_b_unit": "nibbles"]).sizeBUnit, .bytes)
        XCTAssertEqual(Settings(environment: ["size_b_unit": ""]).sizeBUnit, .bytes)
    }

    func testBareBIsBytesByDefault() {
        XCTAssertEqual(data("8 b to B"), "8 B")
        XCTAssertEqual(data("8 kb to kB"), "8 kB")
        XCTAssertEqual(data("8 Mb to MB"), "8 MB")
        XCTAssertEqual(data("1 Gb to mb"), "1,000 MB")
        XCTAssertEqual(data("1 Mib to B"), "1,048,576 B")
        XCTAssertEqual(data("8 mbit to MB"), "1 MB")
        XCTAssertEqual(data("10 gb to mb"), "10,000 MB")
    }

    func testTrueBitsWhenSelected() {
        XCTAssertEqual(data("8 b to B", bits), "1 B")
        XCTAssertEqual(data("8 kb to kB", bits), "1 kB")
        XCTAssertEqual(data("8 Mb to MB", bits), "1 MB")
        XCTAssertEqual(data("100 Mb to kb", bits), "100,000 kbit")
        XCTAssertEqual(data("1 Kb to b", bits), "1,000 bit")
        XCTAssertEqual(data("1 Mib to B", bits), "131,072 B")
        XCTAssertEqual(data("1 MB to kB", bits), "1,000 kB")
        XCTAssertEqual(data("1 KB to B", bits), "1,000 B")
        XCTAssertEqual(data("1 MiB to KiB", bits), "1,024 KiB")
    }

    func testRatesKeepBitsInBothModes() {
        for settings in [Settings(), bits] {
            XCTAssertEqual(first("5 Mb/s to MB/s", settings), "0.625 MBps")
            XCTAssertEqual(first("8 kb/s to kB/s", settings), "1 kBps")
        }
    }

    func testCalorieSettingParsing() {
        XCTAssertEqual(Settings().calorieUnit, .kcal)
        XCTAssertEqual(small.calorieUnit, .small)
        XCTAssertEqual(Settings(environment: ["calorie_unit": "KCAL"]).calorieUnit, .kcal)
        XCTAssertEqual(Settings(environment: ["calorie_unit": "joules"]).calorieUnit, .kcal)
    }

    func testCalorieIsKilocalorieByDefault() {
        XCTAssertEqual(first("1 calorie to joules"), "4,184 J")
        XCTAssertEqual(first("1 cal to J"), "4,184 J")
        XCTAssertEqual(first("2 calories to kJ"), "8.368 kJ")
        XCTAssertEqual(first("1 Cal to J"), "4,184 J")
        XCTAssertEqual(first("1 kcal to J"), "4,184 J")
        XCTAssertEqual(first("1 food calorie to J"), "4,184 J")
        XCTAssertEqual(first("4184 J to cal"), "1 kcal")
    }

    func testSmallCalorieWhenSelected() {
        XCTAssertEqual(first("1 calorie to joules", small), "4.184 J")
        XCTAssertEqual(first("1 cal to J", small), "4.184 J")
        XCTAssertEqual(first("1 Cal to J", small), "4,184 J")
        XCTAssertEqual(first("1 kcal to cal", small), "1,000 cal")
        XCTAssertEqual(first("1 food calorie to J", small), "4,184 J")
    }
}

final class Round8TimeTests: XCTestCase {
    private func time(_ query: String) -> [AlfredItem]? {
        var opts = TimeOptions(zone: TimeZone(identifier: "America/New_York")!)
        opts.formats = ["Y-m-d H:i:s P"]
        let now = ISO8601DateFormatter().date(from: "2026-12-19T10:22:00-05:00")!
        let ctx = Context(now: now, dataDir: URL(fileURLWithPath: "/tmp"))
        final class Box: @unchecked Sendable { var value: [AlfredItem]? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let tool = TimeTool(options: opts)
        Task.detached { box.value = await tool.evaluate(query, context: ctx); done.signal() }
        done.wait()
        return box.value
    }

    private func isInvalidDate(_ items: [AlfredItem]?) -> Bool {
        items?.count == 1 && items?.first?.title == "..." && items?.first?.valid == false
    }

    func testImpossibleDateInArithmeticAndZones() {
        let queries = ["2026-02-30 + 1 day", "2026-02-29 + 1 day", "feb 30 + 1 day", "time 2026-02-30 + 1 day",
                       "2026-02-30 02:30 to utc", "3pm on 2026-02-30 est to tokyo", "what day is 2026-02-29 3pm",
                       "2026-04-31 - 2 weeks", "3pm on feb 30 to utc"]
        for query in queries { XCTAssertTrue(isInvalidDate(time(query)), "\(query): \(String(describing: time(query)))") }
        for query in ["2026-02-28 + 1 day", "feb 28 + 1 day", "2026-03-01 02:30 to utc", "3pm on 2026-03-01 est to tokyo"] {
            XCTAssertEqual(time(query)?.first?.valid, true, query)
        }
    }

    func testOutOfRangeDayWithMonthWordIsNotClaimed() {
        for query in ["40 oct", "32 dec", "0 dec", "99 may", "may 0", "oct 40"] {
            XCTAssertNil(time(query), query)
        }
        XCTAssertTrue(isInvalidDate(time("31 nov")))
        XCTAssertTrue(isInvalidDate(time("feb 30")))
    }

    func testBareTomorrowAndYesterdayAsTargetsAreWholeDays() {
        XCTAssertEqual(time("hours until tomorrow")?.first?.title, time("hours until 2026-12-20")?.first?.title)
        XCTAssertEqual(time("hours until tomorrow")?.first?.title, "13 hours")
        XCTAssertEqual(time("until tomorrow")?.first?.title, time("until 2026-12-20")?.first?.title)
        XCTAssertEqual(time("hours since yesterday")?.first?.title, time("hours since 2026-12-18")?.first?.title)
        XCTAssertEqual(time("since yesterday")?.first?.title, time("since 2026-12-18")?.first?.title)
        XCTAssertEqual(time("hours until tomorrow 3pm")?.first?.title, "28 hours")
    }

    func testDateInZoneConvertsMidnight() {
        XCTAssertEqual(time("time 2026-03-01 in tokyo")?.first?.title, "14:00 JST (Sun 1 Mar)")
        XCTAssertEqual(time("2026-03-01 to utc")?.first?.title, "05:00 UTC (Sun 1 Mar)")
        XCTAssertTrue(isInvalidDate(time("time 2026-02-30 in tokyo")))
    }
}

final class Round8RatesTests: XCTestCase {
    func testRateTooSmallToInvertIsRejected() {
        XCTAssertNil(RatesService.positive(NSNumber(value: 1e-320)))
        XCTAssertEqual(RatesService.positive(NSNumber(value: 1e-300)), 1e-300)
        XCTAssertEqual(RatesService.positive(NSNumber(value: 0.5)), 0.5)
    }

    func testCachedRateTooSmallToInvertIsDropped() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("round8-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let json = #"{"base":"USD","fetchedAt":"2026-12-20T00:00:00Z","rates":{"JPY":1e-320,"EUR":0.9},"source":"x","stale":false}"#
        try Data(json.utf8).write(to: dir.appendingPathComponent("rates-fiat.json"))
        let table = RatesService(dataDir: dir, settings: Settings()).readCache("rates-fiat.json")
        XCTAssertEqual(table?.rates, ["EUR": 0.9])
    }

    func testNanosClampsHugeAndInvalidDeadlines() {
        XCTAssertEqual(RatesService.nanos(1.5), 1_500_000_000)
        XCTAssertEqual(RatesService.nanos(-3), 0)
        XCTAssertEqual(RatesService.nanos(.nan), 0)
        XCTAssertEqual(RatesService.nanos(.infinity), UInt64.max)
        XCTAssertEqual(RatesService.nanos(1e20), UInt64.max)
    }
}

final class Round8FormatTests: XCTestCase {
    private func math(_ query: String) -> String? { miscBlockingEvaluate(MathTool(), query, Settings())?.first?.title }

    func testLargeAmountsKeepCents() {
        XCTAssertEqual(math("123456789012345.67 + 0"), "123,456,789,012,345.67")
        XCTAssertEqual(math("99999999999999.99 + 0"), "99,999,999,999,999.98")
        XCTAssertEqual(math("12345678901234.56 + 0.01"), "12,345,678,901,234.57")
        XCTAssertEqual(NumberFormat.plain(-6995.039999999999, decimals: 12), "-6995.04")
        XCTAssertEqual(math("0.1 + 0.2"), "0.3")
        XCTAssertEqual(math("999999999999999 + 1"), "1e+15")
    }
}

final class Round8FractionTests: XCTestCase {
    private func frac(_ query: String) -> String? { miscBlockingEvaluate(FractionTool(), query, Settings())?.first?.title }

    func testSpacedDivisionOfMixedNumbers() {
        XCTAssertEqual(frac("2 1/2 / 1 1/4"), "2")
        XCTAssertEqual(frac("2 1/2 / 1/4"), "10")
        XCTAssertEqual(frac("1/2 / 1 1/4"), "2/5")
        XCTAssertEqual(frac("1/2 / 1/4"), "2")
        XCTAssertNil(frac("10 / 4"))
        XCTAssertEqual(frac("2 / 1 1/4 / 3"), "8/15")
    }
}

final class Round8FractionExponentTests: XCTestCase {
    private func frac(_ query: String) -> [AlfredItem]? { miscBlockingEvaluate(FractionTool(), query, Settings()) }

    func testScientificNotationInFractions() {
        XCTAssertEqual(frac("frac 1e-5")?.first?.title, "1/100000")
        XCTAssertEqual(frac("frac 2.5e3")?.first?.title, "2500")
        XCTAssertEqual(frac("frac 1.5e-1")?.first?.title, "3/20")
        XCTAssertEqual(frac("1e-3 to fraction")?.first?.title, "1/1000")
        for query in ["frac 1e-20", "frac 1e20", "frac 1e9999"] {
            XCTAssertEqual(frac(query)?.first?.title, "Invalid input", query)
            XCTAssertEqual(frac(query)?.first?.valid, false, query)
        }
        XCTAssertNil(frac("1e-20 + 1/2"))
    }
}

final class Round8FormatNoiseTests: XCTestCase {
    func testLargeAmountNoiseBelowACentIsSnapped() {
        XCTAssertEqual(NumberFormat.plain(11_000_000_000_000.002, decimals: 12), "11000000000000")
        XCTAssertEqual(NumberFormat.plain(123_456_789_012_345.67, decimals: 2), "123456789012345.67")
    }
}
