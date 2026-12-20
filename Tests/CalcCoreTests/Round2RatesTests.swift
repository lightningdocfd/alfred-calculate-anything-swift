import XCTest
@testable import CalcCore

private final class ScriptedNet: HTTPFetching, @unchecked Sendable {
    var respond: @Sendable (String, Int) async -> Data? = { _, _ in nil }
    private let lock = NSLock()
    private var count = 0
    func get(_ url: URL) async throws -> Data {
        let call = lock.withLock { count += 1; return count }
        if let data = await respond(url.absoluteString, call) { return data }
        throw URLError(.notConnectedToInternet)
    }
}

private final class FixedRates: RatesProviding, @unchecked Sendable {
    let stamp = Date(timeIntervalSince1970: 1_800_000_000)
    func fiatRates() async throws -> RateTable {
        RateTable(base: "USD", rates: ["EUR": 0.5, "GBP": 0.4], fetchedAt: stamp, source: "fake")
    }
    func cryptoRates(symbols: [String]) async throws -> RateTable {
        RateTable(base: "USD", rates: ["BTC": 0.00002], fetchedAt: stamp, source: "fake")
    }
}

/// Sleeps without observing task cancellation.
private func stubbornSleep(_ seconds: Double) async {
    await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { cont.resume() }
    }
}

private let fxNew = Data(#"{"base":"USD","date":"2027-01-15","rates":{"EUR":0.9}}"#.utf8)

final class Round2RatesTests: XCTestCase {
    private var dir: URL = FileManager.default.temporaryDirectory
    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("round2-\(UUID().uuidString)/d")
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }

    private func service(_ net: ScriptedNet, deadline: Double = 6) -> RatesService {
        var settings = Settings(); settings.fiatCacheHours = 6; settings.cryptoCacheMinutes = 5
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        return RatesService(
            dataDir: dir, settings: settings, http: net, now: { now }, refreshLauncher: nil, deadline: deadline)
    }

    private func run(_ tool: Tool, _ query: String) async -> [String] {
        let ctx = Context(settings: Settings(), rates: FixedRates(), dataDir: URL(fileURLWithPath: "/tmp"))
        return await tool.evaluate(query, context: ctx)?.map(\.title) ?? []
    }

    func testFiatUnavailableWithCryptoSuccessFails() {
        XCTAssertTrue(RatesRefresh.failed("Fiat: unavailable. Crypto: 3 coins from coingecko"))
        XCTAssertTrue(RatesRefresh.failed("Fiat: 30 rates from frankfurter. Crypto: unavailable"))
        XCTAssertFalse(RatesRefresh.failed("Fiat: 30 rates from frankfurter. Crypto: 3 coins from coingecko"))
    }

    func testTinyCoinPriceDoesNotBlockCaching() async throws {
        let net = ScriptedNet()
        net.respond = { url, _ in
            if url.contains("BTC-USD") { return Data(#"{"data":{"amount":"1e-320"}}"#.utf8) }
            if url.contains("ETH-USD") { return Data(#"{"data":{"amount":"2000"}}"#.utf8) }
            return nil
        }
        let table = try await service(net).cryptoRates(symbols: ["BTC", "ETH"])
        XCTAssertTrue(table.rates.values.allSatisfy(\.isFinite))
        XCTAssertEqual(table.rates["ETH"], 1.0 / 2000)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("rates-crypto.json").path))
    }

    func testRefreshIntoRegularFileReportsFailure() async throws {
        try FileManager.default.createDirectory(at: dir.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: dir)
        let net = ScriptedNet()
        net.respond = { url, _ in
            if url.contains("frankfurter") { return fxNew }
            if url.contains("coingecko") { return Data(#"{"bitcoin":{"usd":50000}}"#.utf8) }
            return nil
        }
        let summary = await RatesRefresh.run(service(net))
        XCTAssertTrue(RatesRefresh.failed(summary), summary)
    }

    func testRefreshWithUnwritableCacheFileReportsFailure() async throws {
        try FileManager.default.createDirectory(
            at: dir.appendingPathComponent("rates-fiat.json"), withIntermediateDirectories: true)
        let net = ScriptedNet()
        net.respond = { url, _ in
            if url.contains("frankfurter") { return fxNew }
            if url.contains("coingecko") { return Data(#"{"bitcoin":{"usd":50000}}"#.utf8) }
            return nil
        }
        let summary = await RatesRefresh.run(service(net))
        XCTAssertTrue(summary.contains("Cache: not saved"), summary)
        XCTAssertTrue(RatesRefresh.failed(summary), summary)
    }

    func testRefreshOverReadOnlyCacheFileSucceeds() async throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("rates-fiat.json")
        try Data("{}".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file.path)
        let net = ScriptedNet()
        net.respond = { url, _ in
            if url.contains("frankfurter") { return fxNew }
            if url.contains("coingecko") { return Data(#"{"bitcoin":{"usd":50000}}"#.utf8) }
            return nil
        }
        let summary = await RatesRefresh.run(service(net))
        XCTAssertFalse(summary.contains("Cache: not saved"), summary)
        XCTAssertFalse(RatesRefresh.failed(summary), summary)
        XCTAssertNotNil(try? Data(contentsOf: file).count)
    }

    func testHugeAmountConvertsThroughRateRatio() {
        let table = RateTable(base: "USD", rates: ["EUR": 0.5, "GBP": 0.4], fetchedAt: Date(), source: "fake")
        XCTAssertEqual(table.convert(1e308, from: "EUR", to: "GBP") ?? 0, 8e307, accuracy: 1e293)
    }

    func testFiatDeadlineHoldsWhenFetcherIgnoresCancellation() async {
        let net = ScriptedNet()
        net.respond = { url, _ in
            await stubbornSleep(1.5)
            return url.contains("frankfurter") ? fxNew : nil
        }
        let start = Date()
        _ = try? await service(net, deadline: 0.2).fiatRates()
        XCTAssertLessThan(Date().timeIntervalSince(start), 1.0)
    }

    func testOlderConcurrentQuoteDoesNotOverwriteNewer() async throws {
        let net = ScriptedNet()
        net.respond = { url, call in
            guard url.contains("frankfurter") else { return nil }
            if call == 1 {
                await stubbornSleep(0.5)
                return Data(#"{"base":"USD","date":"2027-01-14","rates":{"EUR":0.85}}"#.utf8)
            }
            return fxNew
        }
        let slow = service(net), fast = service(net)
        async let first = slow.fiatRates()
        try await Task.sleep(nanoseconds: 100_000_000)
        async let second = fast.fiatRates()
        _ = try await (first, second)
        let cached = service(net).readCache("rates-fiat.json")
        XCTAssertEqual(cached?.date, "2027-01-15")
        XCTAssertEqual(cached?.rates["EUR"], 0.9)
    }

    func testUnavailableCoinTargetKeepsOtherTargets() async {
        let rows = await run(CryptoTool(), "1 BTC to USD, ETH")
        XCTAssertEqual(rows, ["50,000 USD"])
    }

    func testRepeatedTargetsAreShownOnce() async {
        let rows = await run(CurrencyTool(), "100 usd to eur, eur")
        XCTAssertEqual(rows, ["50 EUR"])
    }
}
