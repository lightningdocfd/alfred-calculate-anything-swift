import XCTest
@testable import CalcCore

fileprivate final class Net3: HTTPFetching, @unchecked Sendable {
    var routes: [String: Data] = [:]
    var delays: [String: Double] = [:]
    private let lock = NSLock()
    private var log: [String] = []
    var calls: [String] { lock.withLock { log } }
    func get(_ url: URL) async throws -> Data {
        let u = url.absoluteString
        lock.withLock { log.append(u) }
        for (needle, d) in delays where u.contains(needle) { try await Task.sleep(nanoseconds: UInt64(d * 1e9)) }
        for (needle, data) in routes where u.contains(needle) { return data }
        throw URLError(.notConnectedToInternet)
    }
}

fileprivate final class Clock3: @unchecked Sendable { var t = Date(timeIntervalSince1970: 1_800_000_000) }

final class RatesFix3Tests: XCTestCase {
    let fx = "api.frankfurter.dev"
    let gecko = "api.coingecko.com"
    var dir: URL!
    override func setUp() { dir = FileManager.default.temporaryDirectory.appendingPathComponent("ratesfix3-\(UUID().uuidString)/d") }
    override func tearDown() { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }

    fileprivate func make(_ net: Net3, _ clock: Clock3, deadline: Double = 6, lockWait: Double = 2) -> RatesService {
        var s = Settings(); s.fiatCacheHours = 6; s.cryptoCacheMinutes = 5
        return RatesService(dataDir: dir, settings: s, http: net, now: { clock.t }, refreshLauncher: nil, deadline: deadline, lockWait: lockWait)
    }

    func fxData(_ rates: String) -> Data { Data(#"{"base":"USD","date":"2027-01-15","rates":{\#(rates)}}"#.utf8) }
    func fawazData(_ usd: String) -> Data { Data(#"{"date":"2027-01-15","usd":{\#(usd)}}"#.utf8) }

    func holdLock(_ name: String, seconds: Double) -> Int32 {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fd = open(dir.appendingPathComponent(name).path, O_CREAT | O_RDWR, 0o644)
        XCTAssertEqual(flock(fd, LOCK_EX), 0)
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { flock(fd, LOCK_UN); close(fd) }
        return fd
    }

    // MARK: 1 foreground refresh does not wait for Fawaz when Frankfurter is complete

    func testForegroundDoesNotWaitForFawazWhenFrankfurterComplete() async throws {
        let n = Net3(), c = Clock3()
        n.routes[fx] = fxData(#""EUR":0.9"#)
        _ = try await make(n, c).fiatRates()
        c.t += 25 * 3600
        n.delays[fx] = 1.2; n.delays["currency-api"] = 30
        n.routes["currency-api"] = fawazData(#""eur":0.9"#)
        let start = Date()
        let t = try await make(n, c).fiatRates()
        XCTAssertEqual(t.rates["EUR"], 0.9)
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
    }

    // MARK: 2 a suspect Fawaz tier falls through to the next tier

    func testSuspectFawazTierAdvancesToYesterday() async throws {
        let n = Net3(), c = Clock3()
        n.routes[fx] = fxData(#""EUR":0.9,"AED":3.67"#)
        _ = try await make(n, c).fiatRates()
        c.t += 25 * 3600
        n.routes.removeValue(forKey: fx)
        n.routes["2027-01-16"] = fawazData(#""eur":0.9,"aed":367"#)
        n.routes["2027-01-15"] = fawazData(#""eur":0.9,"aed":3.68"#)
        let t = try await make(n, c).fiatRates()
        XCTAssertEqual(t.rates["AED"], 3.68)
        XCTAssertNil(t.pending?["AED"])
        XCTAssertTrue(n.calls.contains { $0.contains("2027-01-15") })
    }

    // MARK: 3 lock timeout keeps cached rates and pending

    func testCryptoLockTimeoutFallbackKeepsCachedLegs() async throws {
        let n = Net3(), c = Clock3()
        n.routes[gecko] = Data(#"{"ethereum":{"usd":2000}}"#.utf8)
        _ = try await make(n, c).cryptoRates(symbols: ["ETH"])
        n.routes[gecko] = Data(#"{"bitcoin":{"usd":50000}}"#.utf8)
        _ = holdLock(".rates-crypto.lock", seconds: 1.5)
        let t = try await make(n, c, lockWait: 0.2).cryptoRates(symbols: ["BTC", "ETH"])
        XCTAssertEqual(t.rates["BTC"], 1.0 / 50000)
        XCTAssertEqual(t.rates["ETH"], 1.0 / 2000)
    }

    func testFiatLockTimeoutFallbackKeepsCachedRatesAndPending() async throws {
        let n = Net3(), c = Clock3()
        n.routes[fx] = fxData(#""EUR":0.9,"ARS":350"#)
        _ = try await make(n, c).fiatRates()
        c.t += 25 * 3600
        n.routes[fx] = fxData(#""EUR":0.9,"ARS":900"#)
        _ = holdLock(".rates-fiat.lock", seconds: 1.5)
        let t = try await make(n, c, lockWait: 0.2).fiatRates()
        XCTAssertEqual(t.rates["ARS"], 350)
        XCTAssertEqual(t.pending?["ARS"], 900)
        XCTAssertEqual(t.rates["EUR"], 0.9)
    }
}
