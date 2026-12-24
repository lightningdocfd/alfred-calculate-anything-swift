import XCTest
@testable import CalcCore

private final class Net2: HTTPFetching, @unchecked Sendable {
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

private final class Clock2: @unchecked Sendable { var t = Date(timeIntervalSince1970: 1_800_000_000) }

private final class Count2: @unchecked Sendable { var n = 0 }

private final class Net3: HTTPFetching, @unchecked Sendable {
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

private final class Clock3: @unchecked Sendable { var t = Date(timeIntervalSince1970: 1_800_000_000) }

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

private let fxNew = Data(#"{"base":"USD","date":"2027-01-15","rates":{"EUR":0.9}}"#.utf8)

/// Sleeps without observing task cancellation.
private func stubbornSleep(_ seconds: Double) async {
    await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { cont.resume() }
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

/// Cache file handling.
final class RatesCacheTests: XCTestCase {
    let fx = "api.frankfurter.dev"
    var dir: URL!
    fileprivate func make(_ net: Net2, _ clock: Clock2, launcher: (@Sendable () -> Void)? = nil, deadline: Double = 6, lockWait: Double = 2) -> RatesService {
        var s = Settings(); s.fiatCacheHours = 6; s.cryptoCacheMinutes = 5
        return RatesService(dataDir: dir, settings: s, http: net, now: { clock.t }, refreshLauncher: launcher, deadline: deadline, lockWait: lockWait)
    }
    func fxData(_ rates: String, date: String = "2027-01-15") -> Data { Data(#"{"base":"USD","date":"\#(date)","rates":{\#(rates)}}"#.utf8) }
    func fawazData(_ usd: String) -> Data { Data(#"{"date":"2027-01-15","usd":{\#(usd)}}"#.utf8) }
    let gecko = "api.coingecko.com"
    // MARK: 2 sanity guard

    private func seed(_ n: Net2, _ c: Clock2, _ rates: String = #""EUR":0.9,"ARS":350"#) async throws {
        n.routes[fx] = fxData(rates)
        _ = try await make(n, c).fiatRates()
    }
    override func setUp() { dir = FileManager.default.temporaryDirectory.appendingPathComponent("ratesfix2-\(UUID().uuidString)/d") }
    override func tearDown() { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }
    // MARK: 4 spawn hygiene

    private static func openPaths(endingWith suffix: String) -> [Bool] {
        var out: [Bool] = []
        for fd in Int32(0)..<256 {
            var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN))
            guard fcntl(fd, F_GETPATH, &buf) == 0, String(bytes: buf.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, encoding: .utf8)?.hasSuffix(suffix) == true else { continue }
            out.append(fcntl(fd, F_GETFD) & FD_CLOEXEC != 0)
        }
        return out
    }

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

    func testStaleCacheLaunchesBackgroundRefresh() async throws {
        let n = Net2(), c = Clock2(), l = Count2()
        try await seed(n, c, #""EUR":0.9"#)
        _ = try await make(n, c, launcher: { l.n += 1 }).fiatRates()
        XCTAssertEqual(l.n, 0, "a fresh cache needs no refresh")
        c.t += 7 * 3600
        let table = try await make(n, c, launcher: { l.n += 1 }).fiatRates()
        XCTAssertEqual(l.n, 1)
        XCTAssertEqual(table.rates["EUR"], 0.9)
    }

    func testExecutablePathNamesTheRunningProgram() throws {
        let path = try XCTUnwrap(RatesService.executablePath())
        XCTAssertEqual(URL(fileURLWithPath: path).resolvingSymlinksInPath(), Bundle.main.executableURL?.resolvingSymlinksInPath())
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

/// Cache locking.
final class RatesLockTests: XCTestCase {
    let fx = "api.frankfurter.dev"
    var dir: URL!
    fileprivate func make(_ net: Net3, _ clock: Clock3, deadline: Double = 6, lockWait: Double = 2) -> RatesService {
        var s = Settings(); s.fiatCacheHours = 6; s.cryptoCacheMinutes = 5
        return RatesService(dataDir: dir, settings: s, http: net, now: { clock.t }, refreshLauncher: nil, deadline: deadline, lockWait: lockWait)
    }
    func fxData(_ rates: String) -> Data { Data(#"{"base":"USD","date":"2027-01-15","rates":{\#(rates)}}"#.utf8) }
    func fawazData(_ usd: String) -> Data { Data(#"{"date":"2027-01-15","usd":{\#(usd)}}"#.utf8) }
    let gecko = "api.coingecko.com"
    func holdLock(_ name: String, seconds: Double) -> Int32 {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fd = open(dir.appendingPathComponent(name).path, O_CREAT | O_RDWR, 0o644)
        XCTAssertEqual(flock(fd, LOCK_EX), 0)
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { flock(fd, LOCK_UN); close(fd) }
        return fd
    }
    override func setUp() { dir = FileManager.default.temporaryDirectory.appendingPathComponent("ratesfix3-\(UUID().uuidString)/d") }
    override func tearDown() { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }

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

/// Fetch deadlines.
final class RatesDeadlineTests: XCTestCase {
    private var dir: URL = FileManager.default.temporaryDirectory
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
    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("round2-\(UUID().uuidString)/d")
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }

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
