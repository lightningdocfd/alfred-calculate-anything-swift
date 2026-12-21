import XCTest
@testable import CalcCore

/// Round-ten review reproducers.
final class Round10NumberTests: XCTestCase {
    func testSubnormalValuesFormatWithoutCrashing() {
        XCTAssertEqual(NumberFormat.plain(.leastNonzeroMagnitude, decimals: 2), "0")
        XCTAssertEqual(NumberFormat.plain(-.leastNonzeroMagnitude, decimals: 12), "0")
        XCTAssertEqual(NumberFormat.plain(1e-320, decimals: 2), "0")
        XCTAssertEqual(round2Run("1e-320 m to m").first?.title, "9.999888672e-321 m")
        var tiny = Settings(); tiny.vatPercentage = 1e-323
        XCTAssertEqual(round2Run("vat 100", tiny).first?.title, "VAT of 100 = 9.881312917e-324")
    }
}

final class Round10MathTests: XCTestCase {
    private func item(_ query: String) -> AlfredItem? { round2Run(query).first }

    func testDepthCapHoldsOnCooperativeThread() {
        func nested(_ count: Int, _ open: String = "(", _ inner: String = "1+2") -> String {
            String(repeating: open, count: count) + inner + String(repeating: ")", count: count)
        }
        XCTAssertEqual(item(nested(62))?.title, "3")
        XCTAssertTrue(round2Run(nested(63)).isEmpty)
        XCTAssertTrue(round2Run(nested(95)).isEmpty)
        XCTAssertEqual(item(nested(62, "abs(", "4"))?.title, "4")
        XCTAssertEqual(item(nested(31, "-(", "1+2"))?.title, "-3")
        XCTAssertEqual(item(nested(62, "1*(", "2"))?.title, "2")
        XCTAssertTrue(round2Run(nested(95, "sqrt(", "4")).isEmpty)
        XCTAssertTrue(round2Run(nested(95, "2^(", "1")).isEmpty)
    }

    func testModuloKeepsTypedOperandDigits() {
        XCTAssertEqual(item("1e23 % 1000000000000001")?.title, "999,999,900,000,001")
        XCTAssertEqual(item("2^64 % 0.7")?.title, "0.6")
        XCTAssertEqual(item("2^64 % 10")?.title, "6")
        XCTAssertEqual(item("1e23 % 3")?.title, "1")
        XCTAssertEqual(item("0.3 % 0.1")?.title, "0")
        XCTAssertEqual(item("1e15 % 0.3")?.title, "0.1")
    }

    func testImplicitProductUnderflowIsTooSmall() {
        for query in ["1e-200(1e-200)", "(1e-200)(1e-200)", "1e-200 (1e-200)"] {
            XCTAssertEqual(item(query)?.subtitle, "Result is too small", query)
        }
        XCTAssertEqual(item("(1e200)(1e200)")?.subtitle, "Result is too large")
        XCTAssertEqual(item("2(3)")?.title, "6")
        XCTAssertEqual(item("0(5)")?.title, "0")
    }

    func testOutOfRangeLiteralOperandUsesTheQuotientRange() {
        XCTAssertEqual(item("1e-300 / 1e-400")?.title, "1e+100")
        XCTAssertEqual(item("1e300 / 1e400")?.title, "1e-100")
        XCTAssertEqual(item("1e300 * 1e-400")?.title, "1e-100")
        XCTAssertEqual(item("-2e-300 / 1e-400")?.title, "-2e+100")
        XCTAssertEqual(item("0 / 1e-400")?.title, "0")
        XCTAssertEqual(item("1 / 1e-1000")?.subtitle, "Result is too large")
        XCTAssertEqual(item("1/1e400")?.subtitle, "Result is too small")
        XCTAssertEqual(item("1e-300 / 1e-400 * 1e300")?.subtitle, "Result is too large")
        XCTAssertEqual(item("1e300 / 1e-400^2")?.subtitle, "Result is too large")
    }
}

final class Round10FractionTests: XCTestCase {
    private func first(_ query: String) -> AlfredItem? { round2Run(query).first }

    func testSignedFractionOperandsOfSpacedDivision() {
        XCTAssertEqual(first("1/2 / -1/4")?.title, "-2")
        XCTAssertEqual(first("-1/2 / 1/4")?.title, "-2")
        XCTAssertEqual(first("10 / -2 1/2")?.title, "-4")
        XCTAssertEqual(first("-1 1/2 / 3")?.title, "-1/2")
        XCTAssertEqual(first("10 / -2")?.title, "-5")
        XCTAssertEqual(first("1/2 / 1/4")?.title, "2")
    }

    func testExponentCancelsTrailingZerosBeforeScaling() {
        XCTAssertEqual(first("frac 10e-19")?.title, "1/1000000000000000000")
        XCTAssertEqual(first("frac 1.0e-18")?.title, "1/1000000000000000000")
        XCTAssertEqual(first("frac 1000e-21")?.title, "1/1000000000000000000")
        XCTAssertEqual(first("frac 120e-3")?.title, "3/25")
        XCTAssertEqual(first("frac 0e-30")?.title, "0")
        XCTAssertEqual(first("frac 1e-19")?.title, "Invalid input")
        XCTAssertEqual(first("frac 1.5e-18")?.title, "3/2000000000000000000")
    }
}

final class Round10PercentTests: XCTestCase {
    func testTinyPercentOfHugeKeepsFiniteResult() {
        XCTAssertEqual(round2Run("1e-323% of 1e308").first?.title, "9.881312917e-18")
        XCTAssertEqual(round2Run("20% of 150").first?.title, "30")
        XCTAssertEqual(round2Run("1e308% of 10").first?.title, "1e+307")
    }
}

final class Round10VatTests: XCTestCase {
    private func titles(_ query: String) -> [String] { round2Run(query).map(\.title) }

    func testSingleRowIgnoresUnselectedOverflow() {
        XCTAssertEqual(titles("vat 1e308 - 100%"), ["1e+308 minus VAT = 5e+307"])
        XCTAssertEqual(titles("vat 1e308 + 100%"), ["Invalid input"])
        XCTAssertEqual(titles("vat 1e308 at 100%"), ["Invalid input"])
    }

    func testInclusiveVatDoesNotCancel() {
        XCTAssertEqual(titles("vat 1e15 incl 1e-15%")[1], "VAT of 1e+15 = 0.01")
        XCTAssertEqual(titles("vat 1e15 incl 1e-13%")[1], "VAT of 1e+15 = 1")
        XCTAssertEqual(titles("vat 121 incl 21%"), ["121 minus VAT = 100", "VAT of 121 = 21", "121 plus VAT = 146.41"])
    }

    func testSignedZeroWithoutSpace() {
        XCTAssertEqual(titles("vat -0+vat 21%"), titles("vat 0+vat 21%"))
        XCTAssertEqual(titles("vat -0 + vat 21%"), titles("vat 0 + vat 21%"))
        XCTAssertEqual(titles("vat -0-vat"), titles("vat 0-vat"))
        XCTAssertEqual(titles("vat -1+vat 21%"), ["Invalid input"])
        XCTAssertEqual(titles("vat -0"), titles("vat 0"))
    }
}

private final class Round10Rates: RatesProviding, @unchecked Sendable {
    func fiatRates() async throws -> RateTable {
        RateTable(base: "USD", rates: ["AUD": 1.5, "CAD": 1.4], fetchedAt: Date(), source: "fake")
    }
    func cryptoRates(symbols: [String]) async throws -> RateTable { throw RatesError.unavailable("none") }
}

final class Round10CurrencySymbolTests: XCTestCase {
    private func first(_ query: String) -> String? { round2Run(query, rates: Round10Rates()).first?.title }

    func testPrefixedDollarSymbolsInFinanceTools() {
        XCTAssertEqual(first("a$100 plus 8% tax"), "Total 108")
        XCTAssertEqual(first("A$100 plus 8% tax"), "Total 108")
        XCTAssertEqual(first("tip C$100 at 15%"), "Total 115")
        XCTAssertEqual(first("tip ca$100 at 15%"), "Total 115")
        XCTAssertEqual(first("$100 plus 8% tax"), "Total 108")
    }
}

final class Round10TimeTests: XCTestCase {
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

    func testIsoConversionKeepsSkippedTimeNote() {
        let iso = time("2026-03-08T02:30:00 in tokyo")?.first?.subtitle ?? ""
        let spaced = time("2026-03-08 02:30 in tokyo")?.first?.subtitle ?? ""
        XCTAssertTrue(spaced.contains("does not exist"), spaced)
        XCTAssertEqual(iso, spaced)
    }

    func testImpossibleIsoDateWithFractionalMinutes() {
        XCTAssertTrue(isInvalidDate(time("2026-02-29T12:00.5Z")), String(describing: time("2026-02-29T12:00.5Z")))
        XCTAssertEqual(time("2026-02-28T12:00.5Z")?.first?.valid, true)
    }

    func testRelativeDateWithUnknownZone() {
        XCTAssertEqual(time("time tomorrow in bogussville")?.first?.title, "Unknown time zone")
        XCTAssertEqual(time("time 2026-05-01 in bogussville")?.first?.title, "Unknown time zone")
        XCTAssertEqual(time("time halloween to christmas")?.first?.valid, true)
        XCTAssertEqual(time("tomorrow in tokyo")?.first?.title, "00:22 JST (Mon 21 Dec)")
        XCTAssertNil(time("cat in tokyo"))
    }
}
