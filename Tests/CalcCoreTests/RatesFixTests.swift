import XCTest
@testable import CalcCore

fileprivate final class Net: HTTPFetching, @unchecked Sendable {
    var routes: [String: Data] = [:]
    var delay: Double = 0
    private let lock = NSLock()
    private var log: [String] = []
    var calls: [String] { lock.withLock { log } }
    func get(_ url: URL) async throws -> Data {
        lock.withLock { log.append(url.absoluteString) }
        if delay > 0 { try await Task.sleep(nanoseconds: UInt64(delay * 1e9)) }
        for (prefix, data) in routes where url.absoluteString.hasPrefix(prefix) { return data }
        throw URLError(.notConnectedToInternet)
    }
}

fileprivate final class Tick: @unchecked Sendable { var t = Date(timeIntervalSince1970: 1_800_000_000) }
fileprivate final class Launches: @unchecked Sendable { var n = 0 }

final class RatesFixTests: XCTestCase {
    let fx = "https://api.frankfurter.dev/v1/latest"
    let gecko = "https://api.coingecko.com/api/v3/simple/price"
    var dir: URL!
    override func setUp() { dir = FileManager.default.temporaryDirectory.appendingPathComponent("ratesfix-\(UUID().uuidString)/d") }
    override func tearDown() { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }

    fileprivate func make(_ net: Net, _ clock: Tick, launches: Launches? = nil, deadline: Double = 6) -> RatesService {
        var s = Settings(); s.fiatCacheHours = 6; s.cryptoCacheMinutes = 5
        var launcher: (@Sendable () -> Void)?
        if let launches { launcher = { launches.n += 1 } }
        return RatesService(dataDir: dir, settings: s, http: net, now: { clock.t }, refreshLauncher: launcher, deadline: deadline)
    }

    func fxData(_ rates: String, date: String = "2026-12-18") -> Data { Data(#"{"base":"USD","date":"\#(date)","rates":{\#(rates)}}"#.utf8) }

    // 1: stale-while-revalidate
    func testExpiredFiatCacheServedStaleWithBackgroundRefreshAndBackoff() async throws {
        let n = Net(), c = Tick(), l = Launches()
        n.routes[fx] = fxData(#""EUR":0.9"#)
        _ = try await make(n, c).fiatRates()
        n.routes = [:]; let before = n.calls.count
        c.t += 7 * 3600
        let t = try await make(n, c, launches: l).fiatRates()
        XCTAssertTrue(t.stale); XCTAssertEqual(t.rates["EUR"], 0.9)
        XCTAssertEqual(n.calls.count, before, "must not block on the network")
        XCTAssertEqual(l.n, 1)
        _ = try await make(n, c, launches: l).fiatRates()
        XCTAssertEqual(l.n, 1, "backoff suppresses a second launch")
        c.t += 61
        _ = try await make(n, c, launches: l).fiatRates()
        XCTAssertEqual(l.n, 2)
    }

    func testNoCacheBlocksButHonoursDeadline() async throws {
        let n = Net(); n.delay = 3; n.routes[fx] = fxData(#""EUR":0.9"#)
        let start = Date()
        do { _ = try await make(n, Tick(), launches: Launches(), deadline: 0.3).fiatRates(); XCTFail("expected throw") }
        catch is RatesError {}
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
    }

    func testExpiredCryptoServedStaleAndSpawns() async throws {
        let n = Net(), c = Tick(), l = Launches()
        n.routes[gecko] = Data(#"{"bitcoin":{"usd":50000}}"#.utf8)
        _ = try await make(n, c).cryptoRates(symbols: ["BTC"])
        n.routes = [:]; let before = n.calls.count
        c.t += 600
        let t = try await make(n, c, launches: l).cryptoRates(symbols: ["BTC"])
        XCTAssertTrue(t.stale); XCTAssertEqual(n.calls.count, before); XCTAssertEqual(l.n, 1)
    }

    // 2: concurrent writers lose nothing; per-symbol stamps
    func testParallelCryptoWritersKeepAllCoins() async throws {
        let n = Net(), c = Tick()
        n.routes[gecko] = Data(#"{"bitcoin":{"usd":50000},"ethereum":{"usd":2500},"solana":{"usd":100},"dogecoin":{"usd":0.1}}"#.utf8)
        await withTaskGroup(of: Void.self) { g in
            for s in ["BTC", "ETH", "SOL", "DOGE"] {
                let svc = make(n, c)
                g.addTask { _ = try? await svc.cryptoRates(symbols: [s]) }
            }
        }
        let t = try await make(Net(), c).cryptoRates(symbols: [])
        XCTAssertEqual(Set(t.rates.keys), ["BTC", "ETH", "SOL", "DOGE"])
    }

    func testPerSymbolStampsAndDelistedCoinDropped() async throws {
        let n = Net(), c = Tick()
        n.routes[gecko] = Data(#"{"bitcoin":{"usd":50000},"ethereum":{"usd":2500}}"#.utf8)
        _ = try await make(n, c).cryptoRates(symbols: ["BTC", "ETH"])
        c.t += 3600
        n.routes[gecko] = Data(#"{"bitcoin":{"usd":60000}}"#.utf8)
        _ = try await make(n, c).cryptoRates(symbols: ["BTC"])
        c.t += 25 * 3600
        n.routes[gecko] = Data(#"{"bitcoin":{"usd":61000}}"#.utf8)
        let t = try await make(n, c).cryptoRates(symbols: ["BTC"])
        XCTAssertNil(t.rates["ETH"], "coin that fails refresh after expiry is dropped")
        XCTAssertFalse(t.stale)
        XCTAssertEqual(t.fetchedAt, c.t)
    }

    // 3: partial fiat success keeps stale currencies
    func testPartialFiatKeepsOldCurrenciesLabelledStale() async throws {
        let n = Net(), c = Tick()
        n.routes[fx] = fxData(#""EUR":0.9,"CHF":0.8"#)
        _ = try await make(n, c).fiatRates()
        let first = c.t
        c.t += 7 * 3600
        n.routes[fx] = fxData(#""EUR":0.91"#)
        let t = try await make(n, c).fiatRates()
        XCTAssertEqual(t.rates["EUR"], 0.91); XCTAssertEqual(t.rates["CHF"], 0.8)
        XCTAssertTrue(t.stale); XCTAssertEqual(t.fetchedAt, first)
    }

    // 4: validation
    func testBooleanAndBadNumbersRejected() async throws {
        let n = Net()
        n.routes[fx] = Data(#"{"base":"USD","date":"2026-12-18","rates":{"EUR":0.9,"GBP":true,"JPY":-3,"CHF":0}}"#.utf8)
        let t = try await make(n, Tick()).fiatRates()
        XCTAssertEqual(t.rates["EUR"], 0.9)
        XCTAssertNil(t.rates["GBP"]); XCTAssertNil(t.rates["JPY"]); XCTAssertNil(t.rates["CHF"])
        n.routes = [gecko: Data(#"{"bitcoin":{"usd":true}}"#.utf8)]
        do { _ = try await make(n, Tick()).cryptoRates(symbols: ["BTC"]); XCTFail("expected throw") } catch is RatesError {}
    }

    func testWildSwingRejectedUnlessCacheOld() async throws {
        let n = Net(), c = Tick()
        n.routes[fx] = fxData(#""EUR":0.9"#)
        _ = try await make(n, c).fiatRates()
        c.t += 7 * 3600
        n.routes[fx] = fxData(#""EUR":0.2"#)
        let t = try await make(n, c).fiatRates()
        XCTAssertEqual(t.rates["EUR"], 0.9)
        c.t += 8 * 86400
        let t2 = try await make(n, c).fiatRates()
        XCTAssertEqual(t2.rates["EUR"], 0.2)
    }

    func testFawazUsesDatedPinBeforeLatestAndOnlyWhenNeeded() async throws {
        let n = Net(), c = Tick()
        n.routes["https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@2027-01-15/"] = Data(#"{"date":"2027-01-15","usd":{"usd":1,"eur":0.95,"aed":3.6725,"btc":0.00001}}"#.utf8)
        let t = try await make(n, c).fiatRates()
        XCTAssertEqual(t.rates["AED"], 3.6725); XCTAssertNil(t.rates["BTC"])
        XCTAssertEqual(t.date, "2027-01-15")
        XCTAssertFalse(n.calls.contains { $0.contains("@latest") })
        // Frankfurter covering every known currency means fawaz is not called.
        let n2 = Net(); n2.routes[fx] = fxData(CurrencyLexicon.fiatCodes.sorted().map { "\"\($0)\":2" }.joined(separator: ","))
        dir = dir.deletingLastPathComponent().appendingPathComponent("two")
        _ = try await make(n2, c).fiatRates()
        XCTAssertFalse(n2.calls.contains { $0.contains("currency-api") })
    }

    func testSourceDateStored() async throws {
        let n = Net(); n.routes[fx] = fxData(#""EUR":0.9"#, date: "2026-12-17")
        let t = try await make(n, Tick()).fiatRates()
        XCTAssertEqual(t.date, "2026-12-17")
    }

    // 5-8: tools
    func testOverflowGivesInvalidRow() async {
        let rates = FixRates()
        for q in ["1e308 btc to usd", "1e308M usd to btc", "1e300 gbp to eur"] {
            let items = await run(q, rates)
            XCTAssertEqual(items.count, 1, q)
            if q.hasSuffix("eur") { XCTAssertTrue(items[0].valid || items[0].title.contains("e+"), "\(items)") }
            else { XCTAssertFalse(items[0].valid, "\(q) \(items)") }
            XCTAssertFalse(items[0].title.contains("inf"), q)
            XCTAssertLessThan(items[0].title.count, 40, q)
        }
    }

    func testBaseEqualsSourceFallsBackToEur() async {
        let items = await run("100 usd", FixRates())
        XCTAssertTrue(items.first?.title.hasSuffix("EUR") ?? false, "\(items)")
    }

    func testUsdOnlyCryptoNeedsNoFiat() async {
        let r = FixRates(); r.fiatFails = true
        let items = await run("1 btc to usd", r)
        XCTAssertEqual(items.first?.title, "50,000 USD")
        let eur = await run("1 btc to eur", r)
        XCTAssertFalse(eur.first?.valid ?? true)
    }

    func testSpacedGroupsAndSuffix() async {
        let a = await run("1 000 usd to eur", FixRates()); XCTAssertEqual(a.first?.title, "900 EUR")
        let b = await run("1 k usd to eur", FixRates()); XCTAssertEqual(b.first?.title, "900 EUR")
        let c = await run("1k usd to eur", FixRates()); XCTAssertEqual(c.first?.title, "900 EUR")
    }

    func testKrAlias() async {
        var s = Settings(); s.language = "sv_SE"
        let sv = await run("100 kr to usd", FixRates(), settings: s)
        XCTAssertEqual(sv.count, 1)
        let other = await run("100 usd to kr", FixRates())
        XCTAssertEqual(other.map { String($0.title.suffix(3)) }, ["SEK", "NOK", "DKK"])
    }

    fileprivate func run(_ q: String, _ rates: FixRates, settings: Settings = Settings()) async -> [AlfredItem] {
        let ctx = Context(settings: settings, strings: Strings.load(settings.language), rates: rates, dataDir: dir)
        return await Engine(tools: DefaultEngine.tools(settings: settings)).run(q, context: ctx).items
    }
}

fileprivate final class FixRates: RatesProviding, @unchecked Sendable {
    var fiatFails = false
    func fiatRates() async throws -> RateTable {
        if fiatFails { throw RatesError.unavailable("offline") }
        return RateTable(base: "USD", rates: ["EUR": 0.9, "GBP": 0.8, "JPY": 150, "SEK": 10, "NOK": 11, "DKK": 7], fetchedAt: Date(), source: "t")
    }
    func cryptoRates(symbols: [String]) async throws -> RateTable {
        RateTable(base: "USD", rates: ["BTC": 1.0 / 50000], fetchedAt: Date(), source: "t")
    }
}
