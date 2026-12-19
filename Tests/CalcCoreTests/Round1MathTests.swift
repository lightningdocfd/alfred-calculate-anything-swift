import XCTest
@testable import CalcCore

private final class TinyRates: RatesProviding, @unchecked Sendable {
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

/// Scientific output, float noise, modulo, hex, percent powers, lakh exponents and tiny crypto amounts.
final class Round1MathTests: XCTestCase {
    private func comma() -> Settings {
        var settings = Settings(); settings.decimalSeparator = ","; settings.thousandsSeparator = "."
        return settings
    }
    private func math(_ query: String, _ settings: Settings = Settings()) -> String? {
        miscBlockingEvaluate(MathTool(), query, settings)?.first?.title
    }
    private func units(_ query: String) -> [AlfredItem]? { miscBlockingEvaluate(UnitsTool(), query, Settings()) }
    private func run(_ tool: Tool, _ query: String, _ rates: TinyRates) async -> [AlfredItem]? {
        let ctx = Context(settings: Settings(), rates: rates, dataDir: URL(fileURLWithPath: "/tmp"))
        return await tool.evaluate(query, context: ctx)
    }

    func testScientificUsesDecimalComma() {
        XCTAssertEqual(math("1,5e20 * 1", comma()), "1,5e+20")
        XCTAssertEqual(math("1,5e16 + 1", comma()), "1,5e+16")
        XCTAssertEqual(math("1.5e20 * 1"), "1.5e+20")
        XCTAssertEqual(ToolSupport.show(1.5e20, comma()), "1,5e+20")
    }

    func testTrigNoiseSnapsToZero() {
        XCTAssertEqual(math("sin(pi)"), "0")
        XCTAssertEqual(math("cos(pi/2)"), "0")
        XCTAssertEqual(math("tan(pi)"), "0")
        XCTAssertEqual(math("sin(1e-20) * 1e20"), "1")
        XCTAssertEqual(math("sin(pi/2)"), "1")
    }

    func testModuloWithHugeQuotient() {
        XCTAssertEqual(math("1e30 % 0.1"), "0")
        XCTAssertEqual(math("1e200 % 3e-150"), "1e-150")
        XCTAssertEqual(math("1e30 % 0.7"), "0.3")
        XCTAssertEqual(math("-1e30 % 0.7"), "-0.3")
        XCTAssertEqual(math("0.3 % 0.1"), "0")
    }

    func testHexSumsStayExactThroughOverflow() {
        XCTAssertEqual(math("0x7FFFFFFFFFFFFFFF+0x1-0x7FFFFFFFFFFFFFFF"), "1")
        XCTAssertEqual(math("0x1 + 0x2"), "3")
    }

    func testPercentBeforePower() {
        XCTAssertEqual(math("20%^2"), "0.04")
        XCTAssertEqual(math("(20%)^2"), "0.04")
        XCTAssertEqual(math("50% ** 2"), "0.25")
    }

    func testLakhWithExponent() {
        XCTAssertEqual(math("1e-8 lakh * 1"), "0.001")
        XCTAssertEqual(units("1e-8 lakh")?.first?.title, "0.001")
        XCTAssertEqual(units("5 lakh")?.first?.title, "500,000")
        XCTAssertEqual(math("-5 lakh + 0"), "-500,000")
    }

    func testLargestFiniteStaysFinite() {
        let row = units("1.7976931348623157e308 m to m")?.first
        XCTAssertEqual(row?.valid, true)
        XCTAssertFalse(row?.title.contains("inf") ?? true, row?.title ?? "")
        XCTAssertEqual(Double(row?.mods?.cmd?.arg ?? ""), 1.7976931348623157e308)
    }

    func testTinyCryptoAmountIsNotZero() async {
        let rows = await run(CryptoTool(), "0.000001 usd to btc", TinyRates())
        let title = rows?.first?.title ?? ""
        XCTAssertTrue(title.hasPrefix("1e-11"), title)
        XCTAssertEqual(Double(rows?.first?.mods?.cmd?.arg ?? ""), 1e-11)
    }

    func testCryptoKronaAndSingleOfflineError() async {
        let good = await run(CryptoTool(), "1 btc to kr", TinyRates())
        XCTAssertEqual(good?.filter(\.valid).count, 3, "\(good?.map(\.title) ?? [])")
        let rates = TinyRates(); rates.fail = true
        let failed = await run(CurrencyTool(), "100 kr to usd", rates)
        XCTAssertEqual(failed?.count, 1, "\(failed?.map(\.title) ?? [])")
        XCTAssertEqual(rates.fiatCalls, 1)
    }
}
