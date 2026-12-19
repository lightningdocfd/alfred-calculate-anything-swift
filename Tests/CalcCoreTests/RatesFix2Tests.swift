import XCTest
@testable import CalcCore

fileprivate final class Net2: HTTPFetching, @unchecked Sendable {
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

fileprivate final class Clock2: @unchecked Sendable { var t = Date(timeIntervalSince1970: 1_800_000_000) }
fileprivate final class Count2: @unchecked Sendable { var n = 0 }

final class RatesFix2Tests: XCTestCase {
    let fx = "api.frankfurter.dev"
    let gecko = "api.coingecko.com"
    var dir: URL!
    override func setUp() { dir = FileManager.default.temporaryDirectory.appendingPathComponent("ratesfix2-\(UUID().uuidString)/d") }
    override func tearDown() { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }

    fileprivate func make(_ net: Net2, _ clock: Clock2, launcher: (@Sendable () -> Void)? = nil, deadline: Double = 6, lockWait: Double = 2) -> RatesService {
        var s = Settings(); s.fiatCacheHours = 6; s.cryptoCacheMinutes = 5
        return RatesService(dataDir: dir, settings: s, http: net, now: { clock.t }, refreshLauncher: launcher, deadline: deadline, lockWait: lockWait)
    }

    func fxData(_ rates: String, date: String = "2027-01-15") -> Data { Data(#"{"base":"USD","date":"\#(date)","rates":{\#(rates)}}"#.utf8) }
    func fawazData(_ usd: String) -> Data { Data(#"{"date":"2027-01-15","usd":{\#(usd)}}"#.utf8) }

    // MARK: 1 deadline gives partial results

    func testFiatKeepsFrankfurterWhenFawazStalls() async throws {
        let n = Net2(), c = Clock2()
        n.routes[fx] = fxData(#""EUR":0.9"#); n.delays["currency-api"] = 30
        let start = Date()
        let t = try await make(n, c, deadline: 0.6).fiatRates()
        XCTAssertEqual(t.rates["EUR"], 0.9)
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
        XCTAssertEqual(t.source, "frankfurter")
    }

    func testFawazMirrorRaceFirstSuccessWins() async throws {
        let n = Net2(), c = Clock2()
        n.delays["cdn.jsdelivr.net"] = 30; n.routes["pages.dev"] = fawazData(#""eur":0.95,"aed":3.67"#)
        let start = Date()
        let t = try await make(n, c, deadline: 1.5).fiatRates()
        XCTAssertEqual(t.rates["EUR"], 0.95)
        XCTAssertLessThan(Date().timeIntervalSince(start), 1.4)
    }

    func testCryptoKeepsGeckoWhenCoinbaseStalls() async throws {
        let n = Net2(), c = Clock2()
        n.routes[gecko] = Data(#"{"bitcoin":{"usd":50000}}"#.utf8); n.delays["coinbase"] = 30
        let t = try await make(n, c, deadline: 0.8).cryptoRates(symbols: ["BTC", "ETH"])
        XCTAssertEqual(t.rates["BTC"], 1.0 / 50000)
        XCTAssertNil(t.rates["ETH"])
    }

    // MARK: 2 sanity guard

    private func seed(_ n: Net2, _ c: Clock2, _ rates: String = #""EUR":0.9,"ARS":350"#) async throws {
        n.routes[fx] = fxData(rates)
        _ = try await make(n, c).fiatRates()
    }

    func testPersistentOutlierAcceptedOnSecondConsecutiveRefresh() async throws {
        let n = Net2(), c = Clock2()
        try await seed(n, c)
        n.routes[fx] = fxData(#""EUR":0.9,"ARS":800"#)
        c.t += 25 * 3600
        let a = try await make(n, c).fiatRates()
        XCTAssertEqual(a.rates["ARS"], 350)
        c.t += 25 * 3600
        let b = try await make(n, c).fiatRates()
        XCTAssertEqual(b.rates["ARS"], 800)
    }

    func testTwoProvidersAgreeingAcceptsImmediately() async throws {
        let n = Net2(), c = Clock2()
        try await seed(n, c)
        n.routes[fx] = fxData(#""EUR":0.9,"ARS":800"#); n.routes["currency-api"] = fawazData(#""ars":805"#)
        c.t += 25 * 3600
        let t = try await make(n, c).fiatRates()
        XCTAssertEqual(t.rates["ARS"], 800)
    }

    func testSymmetricBoundAcceptsUpToDoubling() async throws {
        let n = Net2(), c = Clock2()
        try await seed(n, c)
        n.routes[fx] = fxData(#""EUR":1.44,"ARS":350"#)
        c.t += 25 * 3600
        let t = try await make(n, c).fiatRates()
        XCTAssertEqual(t.rates["EUR"], 1.44)
    }

    func testOutlierAgedByCodeStampNotRefreshTime() async throws {
        let n = Net2(), c = Clock2()
        try await seed(n, c)
        n.routes[fx] = fxData(#""EUR":0.9"#)
        for _ in 0..<8 { c.t += 25 * 3600; _ = try await make(n, c).fiatRates() }
        n.routes[fx] = fxData(#""EUR":0.9,"ARS":800"#)
        c.t += 25 * 3600
        let t = try await make(n, c).fiatRates()
        XCTAssertEqual(t.rates["ARS"], 800, "ARS stamp is over seven days old")
    }

    // MARK: 3 per-pair staleness

    func testStaleLabelOnlyOnCarriedPair() async throws {
        let n = Net2(), c = Clock2()
        try await seed(n, c, #""EUR":0.9,"CHF":0.8"#)
        let first = c.t
        n.routes[fx] = fxData(#""EUR":0.91"#, date: "2027-01-16")
        c.t += 30 * 3600
        let svc = make(n, c)
        let s = Settings()
        let ctx = Context(settings: s, strings: Strings.load(s.language), rates: svc, dataDir: dir)
        let eng = Engine(tools: DefaultEngine.tools(settings: s))
        let eur = await eng.run("100 usd to eur", context: ctx).items
        let chf = await eng.run("100 usd to chf", context: ctx).items
        XCTAssertFalse(eur.first?.subtitle.contains("cached rates from") ?? true, "\(eur)")
        let f = ISO8601DateFormatter(); f.formatOptions = [.withFullDate]; f.timeZone = TimeZone.current
        XCTAssertTrue(chf.first?.subtitle.contains("cached rates from \(f.string(from: first))") ?? false, "\(chf)")
    }

    // MARK: 4 spawn hygiene

    private static func openPaths(endingWith suffix: String) -> [Bool] {
        var out: [Bool] = []
        for fd in Int32(0)..<256 {
            var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN))
            guard fcntl(fd, F_GETPATH, &buf) == 0, String(decoding: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self).hasSuffix(suffix) else { continue }
            out.append(fcntl(fd, F_GETFD) & FD_CLOEXEC != 0)
        }
        return out
    }

    func testLockDescriptorsAreCloseOnExec() async throws {
        let n = Net2(), c = Clock2()
        try await seed(n, c, #""EUR":0.9"#)
        c.t += 7 * 3600
        let spawnSeen = Box<[Bool]>([])
        _ = try await make(n, c, launcher: { spawnSeen.set(Self.openPaths(endingWith: ".refresh.lock")) }).fiatRates()
        XCTAssertEqual(spawnSeen.get(), [true])
        var lockSeen: [Bool] = []
        _ = make(n, c).withLock(".probe.lock") { lockSeen = Self.openPaths(endingWith: ".probe.lock") }
        XCTAssertEqual(lockSeen, [true])
    }

    func testFailedSpawnDoesNotRecordAttempt() async throws {
        let n = Net2(), c = Clock2(), l = Count2()
        try await seed(n, c, #""EUR":0.9"#)
        c.t += 7 * 3600
        let failing: @Sendable () -> Void = { l.n += 1; RatesService.noteSpawnFailure() }
        _ = try await make(n, c, launcher: failing).fiatRates()
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent(".lastattempt").path))
        _ = try await make(n, c, launcher: failing).fiatRates()
        XCTAssertEqual(l.n, 2, "no backoff after a failed spawn")
        XCTAssertFalse(RatesService.spawnDetached("/nonexistent/calc-binary"))
    }

    func testRefreshClaimIsExclusiveAndBlocksSpawnAndRefresh() async throws {
        let n = Net2(), c = Clock2(), l = Count2()
        try await seed(n, c, #""EUR":0.9"#)
        c.t += 7 * 3600
        let a = make(n, c), b = make(n, c)
        let held = a.claimRefresh()
        XCTAssertNotNil(held)
        XCTAssertNil(b.claimRefresh(), "second claim must fail while held")
        let before = n.calls.count
        _ = try await make(n, c, launcher: { l.n += 1 }).fiatRates()
        XCTAssertEqual(l.n, 0, "no spawn while a refresh runs")
        let summary = await RatesRefresh.run(b)
        XCTAssertTrue(summary.contains("already running"), summary)
        XCTAssertEqual(n.calls.count, before)
        a.releaseRefresh(held!)
        let again = b.claimRefresh()
        XCTAssertNotNil(again); b.releaseRefresh(again!)
    }

    func testLockTimeoutSkipsWriteInsteadOfWritingUnlocked() async throws {
        let n = Net2(), c = Clock2()
        n.routes[fx] = fxData(#""EUR":0.9"#)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fd = open(dir.appendingPathComponent(".rates-fiat.lock").path, O_CREAT | O_RDWR, 0o644)
        XCTAssertEqual(flock(fd, LOCK_EX), 0)
        DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { flock(fd, LOCK_UN); close(fd) }
        let start = Date()
        let t = try await make(n, c, lockWait: 0.2).fiatRates()
        XCTAssertLessThan(Date().timeIntervalSince(start), 1.0)
        XCTAssertEqual(t.rates["EUR"], 0.9)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("rates-fiat.json").path))
        try await Task.sleep(nanoseconds: 1_600_000_000)
    }
}
