import XCTest
@testable import CalcCore

/// Round-nine review reproducers.
final class Round9MathTests: XCTestCase {
    private func item(_ query: String) -> AlfredItem? { round2Run(query).first }

    func testModuloOfExactIntegersBeyondFifteenDigits() {
        XCTAssertEqual(item("2^64 % 10")?.title, "6")
        XCTAssertEqual(item("2^60 % 7")?.title, "1")
        XCTAssertEqual(item("2^63 % 1000")?.title, "808")
        XCTAssertEqual(item("1e23 % 3")?.title, "1")
        XCTAssertEqual(item("-1e23 % 7")?.title, "-5")
    }

    func testUnderflowIsNotDivisionByZero() {
        for query in ["1 / 1e-1000", "1/0.1^400", "1/10^-400"] {
            XCTAssertEqual(item(query)?.title, "Invalid input", query)
            XCTAssertEqual(item(query)?.subtitle, "Result is too large", query)
        }
        for query in ["10^-400", "1/exp(1000)", "1/10^400", "exp(-1000)", "1e-200 * 1e-200", "1e-300 / 1e300"] {
            XCTAssertEqual(item(query)?.title, "Invalid input", query)
            XCTAssertEqual(item(query)?.subtitle, "Result is too small", query)
        }
        XCTAssertEqual(item("0 * 5")?.title, "0")
        XCTAssertEqual(item("0 / 5")?.title, "0")
        XCTAssertEqual(item("0^2")?.title, "0")
        XCTAssertEqual(item("1/0")?.title, "Cannot divide by zero")
    }

    func testSumOverflowIsTooLarge() {
        XCTAssertEqual(item("1 / (1e308+1e308)")?.subtitle, "Result is too small")
        XCTAssertEqual(item("1e308+1e308")?.subtitle, "Result is too large")
        XCTAssertEqual(item("-1e308-1e308")?.subtitle, "Result is too large")
        XCTAssertEqual(item("(1e308+1e308)-(1e308+1e308)")?.title, "Invalid input")
    }

    func testNaNIsPlainDomainError() {
        let strings = Strings.load("en_US")
        let nan = MathTool.nonFinite(.nan, strings)
        XCTAssertEqual(nan.title, "Invalid input")
        XCTAssertEqual(nan.subtitle, "")
        XCTAssertEqual(MathTool.nonFinite(.infinity, strings).subtitle, "Result is too large")
    }

    func testCentsFinerThanPrecisionAreDropped() {
        XCTAssertEqual(item("1e15/7")?.title, "142,857,142,857,142.8")
        XCTAssertEqual(item("2^47 + 0.5")?.title, "140,737,488,355,328.5")
        XCTAssertEqual(item("2^48 + 0.25")?.title, "281,474,976,710,656.25")
        XCTAssertEqual(item("1e13/7")?.title, "1,428,571,428,571.43")
        XCTAssertEqual(item("10/3")?.title, "3.33")
    }
}

final class Round9FractionTests: XCTestCase {
    private func first(_ query: String) -> AlfredItem? { round2Run(query).first }

    func testMixedNumberWithSpacedDivision() {
        XCTAssertEqual(first("1 1/2 / 2")?.title, "3/4")
        XCTAssertEqual(first("10 / 2 1/2")?.title, "4")
        XCTAssertEqual(first("(1 1/2) / (1/2)")?.title, "3")
        XCTAssertEqual(first("1/2 / 1/4")?.title, "2")
        XCTAssertEqual(first("10 / 2")?.title, "5")
        XCTAssertEqual(first("1 / 2")?.title, "0.5")
    }

    func testHugeExponentIsInvalid() {
        XCTAssertEqual(first("frac 1e-99999")?.title, "Invalid input")
        XCTAssertEqual(first("frac 1e99999")?.title, "Invalid input")
    }
}

final class Round9VatTests: XCTestCase {
    private func titles(_ query: String) -> [String] { round2Run(query).map(\.title) }

    func testIncDotIsInclusive() {
        XCTAssertEqual(titles("vat 100 inc. 21%"), titles("vat 100 inc 21%"))
        XCTAssertEqual(titles("100 inc. vat 21%"), titles("100 inc vat 21%"))
        XCTAssertEqual(titles("vat 100 inc."), titles("vat 100 inc"))
        XCTAssertEqual(titles("vat 100 inc. 21%").count, 3)
    }

    func testNegativeZeroIsZero() {
        XCTAssertEqual(titles("vat -0"), titles("vat 0"))
        XCTAssertEqual(titles("vat -0.0 at 5%"), titles("vat 0 at 5%"))
        XCTAssertEqual(titles("vat -1"), ["Invalid input"])
        XCTAssertEqual(titles("vat -0.01"), ["Invalid input"])
    }

    func testInclusiveMiddleRowIsContainedVat() {
        for query in ["vat 121 incl 21%", "vat 121 inc 21%", "121 incl vat 21%"] {
            XCTAssertEqual(titles(query), ["121 minus VAT = 100", "VAT of 121 = 21", "121 plus VAT = 146.41"], query)
        }
        XCTAssertEqual(titles("vat 100 excl 21%"), ["100 plus VAT = 121", "VAT of 100 = 21", "100 minus VAT = 82.64"])
        XCTAssertEqual(titles("vat 121 at 21%").first, "VAT of 121 = 25.41")
    }
}

private final class Round9Rates: RatesProviding, @unchecked Sendable {
    func fiatRates() async throws -> RateTable {
        RateTable(base: "USD", rates: ["RUB": 100, "INR": 80], fetchedAt: Date(), source: "fake")
    }
    func cryptoRates(symbols: [String]) async throws -> RateTable { throw RatesError.unavailable("none") }
}

final class Round9CurrencySymbolTests: XCTestCase {
    private func first(_ query: String) -> String? { round2Run(query, rates: Round9Rates()).first?.title }

    func testNewSymbolsInFinanceTools() {
        XCTAssertEqual(first("₽1000 at 5% for 10 years"), first("$1000 at 5% for 10 years"))
        XCTAssertEqual(first("1000 ₽ plus 8% tax"), first("1000 € plus 8% tax"))
        XCTAssertEqual(first("₹1000 plus 8% tax"), "Total 1,080")
        XCTAssertEqual(first("₽1000 at 5% for 10 years"), "Final balance 1,628.89")
    }
}

final class Round9RatesTests: XCTestCase {
    func testDeadlineAcceptsNonFiniteSeconds() async {
        struct Dead: HTTPFetching {
            func get(_ url: URL) async throws -> Data { throw URLError(.notConnectedToInternet) }
        }
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
        let svc = RatesService(dataDir: dir, settings: Settings(), http: Dead())
        let inf = await svc.withDeadline(.infinity) { 5 }
        XCTAssertEqual(inf, 5)
        let nan = await svc.withDeadline(.nan) { 6 }
        XCTAssertTrue(nan == nil || nan == 6)
        let huge = await svc.withDeadline(1e300) { 7 }
        XCTAssertEqual(huge, 7)
    }
}

final class Round9TimeTests: XCTestCase {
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

    func testImpossibleIsoDateWithFractionOrOffset() {
        for query in ["2026-02-29T12:00:00Z", "2026-02-29T12:00:00.5+02:00", "2026-02-30T12:00:00.123Z",
                      "2026-04-31T08:00:00-05:00", "2026-02-29 12:00:00+0100"] {
            XCTAssertTrue(isInvalidDate(time(query)), "\(query): \(String(describing: time(query)))")
        }
        XCTAssertEqual(time("2026-02-28T12:00:00Z")?.first?.valid, true)
        XCTAssertEqual(time("2026-02-28T12:00:00.5+02:00")?.first?.valid, true)
    }

    func testRelativeDayInZone() {
        XCTAssertEqual(time("tomorrow in tokyo")?.first?.title, "00:22 JST (Mon 21 Dec)")
        XCTAssertEqual(time("monday in tokyo")?.first?.title, "14:00 JST (Mon 21 Dec)")
        XCTAssertEqual(time("today to utc")?.first?.title, "05:00 UTC (Sat 19 Dec)")
        XCTAssertNil(time("cat in tokyo"))
        XCTAssertNil(time("5 days in tokyo"))
        XCTAssertTrue(isInvalidDate(time("feb 30 in tokyo")))
    }
}
