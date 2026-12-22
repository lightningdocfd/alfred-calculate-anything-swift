import XCTest
@testable import CalcCore

private final class StubRatesFeature: RatesProviding, @unchecked Sendable {
    var stale = false, fail = false
    func fiatRates() async throws -> RateTable {
        if fail { throw RatesError.unavailable("No fiat rates: nothing cached") }
        return RateTable(base: "USD", rates: ["EUR": 0.9, "GBP": 0.8], fetchedAt: Date(timeIntervalSince1970: 1_795_000_000), source: "frankfurter", stale: stale)
    }
    func cryptoRates(symbols: [String]) async throws -> RateTable {
        RateTable(base: "USD", rates: ["BTC": 0.00002], fetchedAt: Date(timeIntervalSince1970: 1_795_000_000), source: "coingecko", stale: stale)
    }
}

private final class Net: HTTPFetching, @unchecked Sendable {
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

private final class Tick: @unchecked Sendable { var t = Date(timeIntervalSince1970: 1_800_000_000) }

private final class Launches: @unchecked Sendable { var n = 0 }

private final class FixRates: RatesProviding, @unchecked Sendable {
    var fiatFails = false
    func fiatRates() async throws -> RateTable {
        if fiatFails { throw RatesError.unavailable("offline") }
        return RateTable(base: "USD", rates: ["EUR": 0.9, "GBP": 0.8, "JPY": 150, "SEK": 10, "NOK": 11, "DKK": 7], fetchedAt: Date(), source: "t")
    }
    func cryptoRates(symbols: [String]) async throws -> RateTable {
        RateTable(base: "USD", rates: ["BTC": 1.0 / 50000], fetchedAt: Date(), source: "t")
    }
}

private final class Clock: @unchecked Sendable { var t = Date(timeIntervalSince1970: 1_800_000_000) }

private final class FakeHTTP: HTTPFetching, @unchecked Sendable {
    var routes: [String: Data] = [:]
    private let lock = NSLock()
    private var log: [String] = []
    var calls: [String] { lock.withLock { log } }
    private func record(_ url: URL) { lock.withLock { log.append(url.absoluteString) } }
    func get(_ url: URL) async throws -> Data {
        record(url)
        for (prefix, data) in routes where url.absoluteString.hasPrefix(prefix) { return data }
        throw URLError(.notConnectedToInternet)
    }
}

/// The explicit refresh command.
final class RatesRefreshTests: XCTestCase {
    func testFailedDetection() async {
        let good = await RatesRefresh.run(StubRatesFeature())
        XCTAssertFalse(RatesRefresh.failed(good))
        let bad = StubRatesFeature(); bad.fail = true
        let summary = await RatesRefresh.run(bad)
        XCTAssertTrue(RatesRefresh.failed(summary), summary)
    }

    func testForcingExpiresCaches() {
        let s = RatesRefresh.forcing(Settings())
        XCTAssertEqual(s.fiatCacheHours, 0)
        XCTAssertEqual(s.cryptoCacheMinutes, 0)
    }

    func testSummaries() async {
        let ok = await RatesRefresh.run(StubRatesFeature())
        XCTAssertEqual(ok, "Fiat: 2 rates from frankfurter. Crypto: 1 coins from coingecko")
        let stub = StubRatesFeature(); stub.stale = true
        let stale = await RatesRefresh.run(stub)
        XCTAssertTrue(stale.hasPrefix("Fiat: offline, kept 2 rates from 20"), stale)
        let bad = StubRatesFeature(); bad.fail = true
        let failed = await RatesRefresh.run(bad)
        XCTAssertTrue(failed.hasPrefix("Fiat: No fiat rates: nothing cached. Crypto:"), failed)
    }
}

/// Extreme rate values and deadlines.
final class RatesLimitTests: XCTestCase {
    func testRateTableRejectsBadRates() {
        let t = RateTable(base: "USD", rates: ["EUR": 0, "GBP": -1, "JPY": 1e308, "CAD": 2], fetchedAt: Date(), source: "t")
        XCTAssertNil(t.convert(100, from: "USD", to: "EUR"))
        XCTAssertNil(t.convert(100, from: "USD", to: "GBP"))
        XCTAssertNil(t.convert(1e308, from: "USD", to: "JPY"))
        XCTAssertEqual(t.convert(10, from: "USD", to: "CAD"), 20)
    }

    func testFutureDatedAndCorruptCacheNotTrusted() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("hard-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let future = #"{"base":"USD","rates":{"EUR":0.5,"USD":1,"BAD":-2},"fetchedAt":"2099-01-01T00:00:00Z","source":"x","stale":false}"#
        try future.write(to: dir.appendingPathComponent("rates-fiat.json"), atomically: true, encoding: .utf8)
        struct Dead: HTTPFetching { func get(_ url: URL) async throws -> Data { throw URLError(.notConnectedToInternet) } }
        let svc = RatesService(dataDir: dir, settings: Settings(), http: Dead())
        let t = try await svc.fiatRates()
        XCTAssertTrue(t.stale, "future-dated cache must not count as fresh")
        XCTAssertNil(t.rates["BAD"])
        XCTAssertEqual(t.rates["EUR"], 0.5)
    }

    func testPartialCryptoRefreshStaysStale() async throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("hard-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let old = #"{"base":"USD","rates":{"BTC":0.00002,"ETH":0.0005},"fetchedAt":"2020-01-01T00:00:00Z","source":"x","stale":false}"#
        try old.write(to: dir.appendingPathComponent("rates-crypto.json"), atomically: true, encoding: .utf8)
        struct OnlyBTC: HTTPFetching {
            func get(_ url: URL) async throws -> Data {
                if url.absoluteString.contains("coingecko") { return Data(#"{"bitcoin":{"usd":50000}}"#.utf8) }
                throw URLError(.notConnectedToInternet)
            }
        }
        let svc = RatesService(dataDir: dir, settings: Settings(), http: OnlyBTC())
        let t = try await svc.cryptoRates(symbols: ["BTC"])
        XCTAssertEqual(t.rates["BTC"] ?? 0, 1.0 / 50000, accuracy: 1e-12)
        XCTAssertNil(t.rates["ETH"], "a coin that fails refresh long after expiry is dropped")
        XCTAssertFalse(t.stale)
    }

    // MARK: network cache

    func testFetcherUsesEphemeralSession() {
        let cfg = URLSessionFetcher.configuration
        XCTAssertNil(cfg.urlCache)
        XCTAssertNil(cfg.httpCookieStorage)
        XCTAssertFalse(cfg.httpShouldSetCookies)
        XCTAssertEqual(cfg.timeoutIntervalForRequest, 10)
    }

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

/// Rate fetch failures and background refresh.
final class RatesFailureTests: XCTestCase {
    let fx = "https://api.frankfurter.dev/v1/latest"
    var dir: URL!
    fileprivate func make(_ net: Net, _ clock: Tick, launches: Launches? = nil, deadline: Double = 6) -> RatesService {
        var s = Settings(); s.fiatCacheHours = 6; s.cryptoCacheMinutes = 5
        var launcher: (@Sendable () -> Void)?
        if let launches { launcher = { launches.n += 1 } }
        return RatesService(dataDir: dir, settings: s, http: net, now: { clock.t }, refreshLauncher: launcher, deadline: deadline)
    }
    func fxData(_ rates: String, date: String = "2026-12-18") -> Data { Data(#"{"base":"USD","date":"\#(date)","rates":{\#(rates)}}"#.utf8) }
    let gecko = "https://api.coingecko.com/api/v3/simple/price"
    fileprivate func run(_ q: String, _ rates: FixRates, settings: Settings = Settings()) async -> [AlfredItem] {
        let ctx = Context(settings: settings, strings: Strings.load(settings.language), rates: rates, dataDir: dir)
        return await Engine(tools: DefaultEngine.tools(settings: settings)).run(q, context: ctx).items
    }
    override func setUp() { dir = FileManager.default.temporaryDirectory.appendingPathComponent("ratesfix-\(UUID().uuidString)/d") }
    override func tearDown() { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }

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
}

/// Fetching and caching exchange rates.
final class RatesTests: XCTestCase {
    var dir: URL!
    fileprivate func make(_ http: FakeHTTP, _ clock: Clock, hours: Double = 6, minutes: Double = 5) -> RatesService {
        var s = Settings(); s.fiatCacheHours = hours; s.cryptoCacheMinutes = minutes
        return RatesService(dataDir: dir, settings: s, http: http, now: { clock.t })
    }
    let fxURL = "https://api.frankfurter.dev/v1/latest"
    let fawazURL = "https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/usd.json"
    func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")))
    }
    fileprivate func fiatHTTP() throws -> FakeHTTP {
        let h = FakeHTTP()
        h.routes[fxURL] = try fixture("rates-frankfurter")
        h.routes[fawazURL] = try fixture("rates-fawaz")
        return h
    }
    let fawazMirror = "https://latest.currency-api.pages.dev/v1/currencies/usd.json"
    let geckoURL = "https://api.coingecko.com/api/v3/simple/price"
    let cbBTC = "https://api.coinbase.com/v2/prices/BTC-USD/spot"
    let cbETH = "https://api.coinbase.com/v2/prices/ETH-USD/spot"
    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("rates-\(UUID().uuidString)/nested")
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }

    func testMergeFrankfurterWinsAndFawazFillsGaps() async throws {
        let t = try await make(fiatHTTP(), Clock()).fiatRates()
        XCTAssertEqual(t.base, "USD")
        XCTAssertEqual(t.rates["EUR"], 0.9)          // Frankfurter wins
        XCTAssertEqual(t.rates["AED"], 3.6725)       // only in fawaz
        XCTAssertEqual(t.rates["USD"], 1)
        XCTAssertNil(t.rates["BTC"])                 // crypto tickers excluded
        XCTAssertNil(t.rates["ZZZZ9"]); XCTAssertNil(t.rates["AB"])
        XCTAssertNil(t.rates["XAUU"])                // 4 letters excluded
        XCTAssertEqual(try XCTUnwrap(t.convert(10, from: "AED", to: "EUR")), 10 / 3.6725 * 0.9, accuracy: 1e-9)
        XCTAssertFalse(t.stale)
    }

    func testFreshCacheMakesNoHTTPCalls() async throws {
        let h = try fiatHTTP(), c = Clock()
        _ = try await make(h, c).fiatRates()
        let n = h.calls.count
        c.t += 5 * 3600
        let t = try await make(h, c).fiatRates()
        XCTAssertEqual(h.calls.count, n)
        XCTAssertEqual(t.rates["EUR"], 0.9)
    }

    func testExpiredCacheRefetches() async throws {
        let h = try fiatHTTP(), c = Clock()
        _ = try await make(h, c).fiatRates()
        let n = h.calls.count
        h.routes[fxURL] = Data(#"{"base":"USD","date":"x","rates":{"EUR":0.5}}"#.utf8)
        c.t += 7 * 3600
        let t = try await make(h, c).fiatRates()
        XCTAssertGreaterThan(h.calls.count, n)
        XCTAssertEqual(t.rates["EUR"], 0.5)
    }

    func testFrankfurterFailureUsesFawazAndMirror() async throws {
        let h = FakeHTTP()
        h.routes[fawazMirror] = try fixture("rates-fawaz")   // CDN down, mirror up
        let t = try await make(h, Clock()).fiatRates()
        XCTAssertEqual(t.rates["EUR"], 0.95)
        XCTAssertEqual(t.source, "fawazahmed0")
        XCTAssertTrue(h.calls.contains { $0.hasPrefix(fawazMirror) })
    }

    func testAllFailReturnsStaleCache() async throws {
        let h = try fiatHTTP(), c = Clock()
        _ = try await make(h, c).fiatRates()
        h.routes = [:]
        c.t += 100 * 3600
        let t = try await make(h, c).fiatRates()
        XCTAssertTrue(t.stale)
        XCTAssertEqual(t.rates["EUR"], 0.9)
    }

    func testAllFailWithoutCacheThrows() async {
        do { _ = try await make(FakeHTTP(), Clock()).fiatRates(); XCTFail("expected throw") }
        catch { guard case RatesError.unavailable = error else { return XCTFail("\(error)") } }
        do { _ = try await make(FakeHTTP(), Clock()).cryptoRates(symbols: ["BTC"]); XCTFail("expected throw") }
        catch { guard case RatesError.unavailable = error else { return XCTFail("\(error)") } }
    }

    func testCacheFileWrittenAtomicallyAndDecodable() async throws {
        _ = try await make(fiatHTTP(), Clock()).fiatRates()
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { !$0.hasPrefix(".") }
        XCTAssertEqual(files, ["rates-fiat.json"])   // no temp leftovers
        let obj = try JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("rates-fiat.json"))) as? [String: Any]
        XCTAssertEqual(obj?["base"] as? String, "USD")
    }

    func testCryptoCoinGeckoInvertsPrice() async throws {
        let h = FakeHTTP(); h.routes[geckoURL] = try fixture("rates-coingecko")
        let t = try await make(h, Clock()).cryptoRates(symbols: ["btc", "ETH"])
        XCTAssertEqual(try XCTUnwrap(t.rates["BTC"]), 1.0 / 50000, accuracy: 1e-15)
        XCTAssertEqual(try XCTUnwrap(t.convert(1, from: "BTC", to: "USD")), 50000, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(t.convert(1, from: "ETH", to: "BTC")), 0.05, accuracy: 1e-12)
        XCTAssertEqual(h.calls.count, 1)
        XCTAssertTrue(h.calls[0].contains("ids=bitcoin,ethereum"))
    }

    func testCryptoCoinbaseFallback() async throws {
        let h = FakeHTTP()
        h.routes[cbBTC] = try fixture("rates-coinbase-btc"); h.routes[cbETH] = try fixture("rates-coinbase-eth")
        let t = try await make(h, Clock()).cryptoRates(symbols: ["BTC", "ETH"])
        XCTAssertEqual(t.source, "coinbase")
        XCTAssertEqual(try XCTUnwrap(t.convert(1, from: "BTC", to: "USD")), 40000, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(t.convert(1, from: "ETH", to: "USD")), 2000.5, accuracy: 1e-6)
    }

    func testCryptoCacheMergesSymbolsAndHonoursTTL() async throws {
        let h = FakeHTTP(), c = Clock()
        h.routes[geckoURL] = Data(#"{"bitcoin":{"usd":50000}}"#.utf8)
        _ = try await make(h, c).cryptoRates(symbols: ["BTC"])
        _ = try await make(h, c).cryptoRates(symbols: ["BTC"])
        XCTAssertEqual(h.calls.count, 1)                 // fresh hit
        h.routes[geckoURL] = Data(#"{"ethereum":{"usd":2500}}"#.utf8)
        let t = try await make(h, c).cryptoRates(symbols: ["ETH"])
        XCTAssertEqual(h.calls.count, 2)                 // missing symbol fetched
        XCTAssertNotNil(t.rates["BTC"]); XCTAssertNotNil(t.rates["ETH"])
        h.routes[geckoURL] = Data(#"{"bitcoin":{"usd":100000},"ethereum":{"usd":5000}}"#.utf8)
        c.t += 6 * 60
        let t2 = try await make(h, c).cryptoRates(symbols: ["ETH"])
        XCTAssertEqual(try XCTUnwrap(t2.convert(1, from: "BTC", to: "USD")), 100000, accuracy: 1e-6)
        h.routes = [:]
        c.t += 3600
        let t3 = try await make(h, c).cryptoRates(symbols: ["ETH"])
        XCTAssertTrue(t3.stale)
    }

    func testCryptoOfflineMissingCoinThrows() async throws {
        let h = FakeHTTP(), c = Clock()
        h.routes[geckoURL] = Data(#"{"bitcoin":{"usd":50000}}"#.utf8)
        _ = try await make(h, c).cryptoRates(symbols: ["BTC"])
        h.routes = [:]
        do { _ = try await make(h, c).cryptoRates(symbols: ["ETH"]); XCTFail("expected unavailable") } catch is RatesError {}
        c.t += 3600
        do { _ = try await make(h, c).cryptoRates(symbols: ["ETH"]); XCTFail("expected unavailable") } catch is RatesError {}
        let ok = try await make(h, c).cryptoRates(symbols: ["BTC"])
        XCTAssertTrue(ok.stale)
    }

    func testLiveSmoke() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["RUN_LIVE"] == "1", "set RUN_LIVE=1")
        let s = RatesService(dataDir: dir, settings: Settings())
        let fiat = try await s.fiatRates()
        let eur = try XCTUnwrap(fiat.rates["EUR"])
        let crypto = try await s.cryptoRates(symbols: ["BTC", "ETH"])
        let btc = try XCTUnwrap(crypto.convert(1, from: "BTC", to: "USD"))
        print("LIVE USD->EUR=\(eur) source=\(fiat.source) codes=\(fiat.rates.count) BTC=\(btc) src=\(crypto.source)")
        XCTAssertTrue(eur > 0.3 && eur < 3)
        XCTAssertTrue(btc > 1000)
    }
}
