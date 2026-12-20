import Foundation

/// Keyless fiat and crypto rates with JSON disk caches, source fallback and stale-while-revalidate serving.
public final class RatesService: RatesProviding {
    let dataDir: URL
    let settings: Settings
    let http: HTTPFetching
    let now: @Sendable () -> Date
    /// Starts a detached `calc --refresh`; nil means expired caches are refreshed in-process.
    let refreshLauncher: (@Sendable () -> Void)?
    let deadline: Double
    let lockWait: Double
    /// Set when a cache file write fails.
    let cacheWriteFailed = Box(false)

    static let backoff: TimeInterval = 60
    static let sanityWindow: TimeInterval = 7 * 86400
    static let fiatKeep: TimeInterval = 30 * 86400
    static let cryptoKeep: TimeInterval = 24 * 3600
    /// Two providers within this relative gap confirm a rate that moved past the sanity bound.
    static let agreement = 0.02

    public init(dataDir: URL, settings: Settings, http: HTTPFetching = URLSessionFetcher(), now: @escaping @Sendable () -> Date = Date.init,
                refreshLauncher: (@Sendable () -> Void)? = RatesService.defaultLauncher(), deadline: Double = 6, lockWait: Double = 2) {
        self.dataDir = dataDir; self.settings = settings; self.http = http; self.now = now
        self.refreshLauncher = refreshLauncher; self.deadline = deadline; self.lockWait = lockWait
    }

    // MARK: Fiat

    public func fiatRates() async throws -> RateTable {
        let file = "rates-fiat.json"
        let cached = readCache(file)
        let ttl = settings.fiatCacheHours * 3600
        if let c = cached, isFresh(c.refreshedAt ?? c.fetchedAt, ttl: ttl) {
            var t = c
            let old = c.rates.keys.filter { now().timeIntervalSince(c.stamp($0)) >= ttl }
            t.stale = !old.isEmpty
            t.staleCodes = old.isEmpty ? nil : Set(old)
            return t
        }
        if let c = cached, refreshLauncher != nil {
            spawnRefreshIfDue()
            var t = c; t.stale = true; t.staleCodes = nil
            return t
        }
        let fetched = await withHardDeadline(deadline + 0.25) { await self.fetchFiat(old: cached) }
        guard let fetched else { return try staleOrThrow(cached, "fiat") }
        return commitFiat(fetched, old: cached)
    }

    private struct FiatFetch { var rates: [String: Double]; var date: String?; var source: String; var pending: [String: Double] }
    private typealias Quote = (rates: [String: Double], date: String?)

    /// Runs Frankfurter and, when it is missing or doubtful, Fawaz at once and keeps whatever arrived by the deadline.
    private func fetchFiat(old: RateTable?) async -> FiatFetch? {
        let fxBox = Box<Quote?>(nil), broadBox = Box<Quote?>(nil)
        let known = old.map { Set($0.rates.keys) } ?? CurrencyLexicon.fiatCodes
        let hedge = min(1.0, deadline / 4)
        await withTaskGroup(of: Int.self) { g in
            g.addTask { fxBox.set(await self.frankfurter()); return 0 }
            g.addTask { try? await Task.sleep(nanoseconds: Self.nanos(hedge)); return 1 }
            g.addTask { try? await Task.sleep(nanoseconds: Self.nanos(self.deadline)); return 3 }
            var fawazStarted = false, fxDone = false, fawazDone = false
            while let tag = await g.next() {
                var launch = false
                switch tag {
                case 0:
                    fxDone = true
                    let q = fxBox.get()
                    let lacking = q.map { r in known.contains { $0 != "USD" && r.rates[$0] == nil } } ?? true
                    launch = q == nil || lacking || self.hasSuspect(q?.rates ?? [:], old: old)
                case 1: launch = true
                case 2: fawazDone = true
                default: break
                }
                if launch && !fawazStarted { fawazStarted = true; g.addTask { broadBox.set(await self.fawaz(old: old)); return 2 } }
                if tag == 3 || (fxDone && (fawazDone || !launch)) { break }
            }
            g.cancelAll()
        }
        let fx = fxBox.get(), broad = broadBox.get()
        guard fx != nil || broad != nil else { return nil }
        var rates: [String: Double] = [:], pending: [String: Double] = [:]
        let codes = Set(fx?.rates.keys.map { $0 } ?? []).union(broad?.rates.keys.map { $0 } ?? [])
        for code in codes {
            let candidates = [fx?.rates[code], broad?.rates[code]].compactMap { $0 }
            if let v = choose(code, candidates, old: old) { rates[code] = v } else { pending[code] = candidates[0] }
        }
        let source = [fx != nil ? "frankfurter" : nil, broad != nil ? "fawazahmed0" : nil].compactMap { $0 }.joined(separator: "+")
        return FiatFetch(rates: rates, date: fx?.date ?? broad?.date, source: source, pending: pending)
    }

    private func commitFiat(_ f: FiatFetch, old: RateTable?) -> RateTable {
        let t = now()
        let merged: RateTable? = withLock(".rates-fiat.lock") {
            let disk = readCache("rates-fiat.json")
            // another request committed a newer quote while this one was fetching: keep it
            if let d = disk, let dd = d.date, let fd = f.date, dd > fd, d.refreshedAt ?? d.fetchedAt != old.map({ $0.refreshedAt ?? $0.fetchedAt }) {
                return d
            }
            let table = mergeFiat(f, disk: disk, at: t)
            writeCache(table, "rates-fiat.json")
            return table
        }
        if let merged { return merged }
        // The cache lock stayed busy: serve the fetch merged with an unlocked read of the cache, without writing.
        cacheWriteFailed.set(true)
        return mergeFiat(f, disk: readCache("rates-fiat.json"), at: t)
    }

    /// The fetch plus any cached rate it lacks that is under 30 days old, marked stale.
    private func mergeFiat(_ f: FiatFetch, disk: RateTable?, at t: Date) -> RateTable {
        var rates = f.rates; rates["USD"] = 1
        var stamps = rates.mapValues { _ in t }
        var carried = Set<String>()
        if let d = disk {
            for (code, v) in d.rates where rates[code] == nil {
                let s = d.stamp(code)
                guard t.timeIntervalSince(s) < Self.fiatKeep else { continue }
                rates[code] = v; stamps[code] = s; carried.insert(code)
            }
        }
        var table = RateTable(base: "USD", rates: rates, fetchedAt: stamps.values.min() ?? t, source: f.source,
                              date: f.date, stamps: stamps, refreshedAt: t, pending: f.pending.isEmpty ? nil : f.pending)
        table.stale = !carried.isEmpty
        table.staleCodes = carried.isEmpty ? nil : carried
        return table
    }

    private func frankfurter() async -> Quote? {
        guard let url = URL(string: "https://api.frankfurter.dev/v1/latest?base=USD"),
              let data = try? await http.get(url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = obj["rates"] as? [String: Any] else { return nil }
        var out: [String: Double] = [:]
        for (k, v) in raw { if let d = Self.positive(v) { out[k.uppercased()] = d } }
        return out.isEmpty ? nil : (out, obj["date"] as? String)
    }

    /// Tries today's pins, then yesterday's, then `@latest`; the two mirrors of a tier race and each tier is capped.
    /// A tier with a rate far from the cached one is kept only as a last resort while later tiers are tried.
    private func fawaz(old: RateTable?) async -> Quote? {
        let cap = min(2.0, deadline / 2)
        var suspect: Quote?
        for tier in fawazTiers() {
            guard !Task.isCancelled else { return nil }
            guard let q = await withDeadline(cap, { await self.raceFawaz(tier) }) ?? nil else { continue }
            if !hasSuspect(q.rates, old: old) { return q }
            suspect = suspect ?? q
        }
        return suspect
    }

    private func raceFawaz(_ urls: [String]) async -> Quote? {
        await withTaskGroup(of: Quote?.self) { g in
            for u in urls { g.addTask { await self.fetchFawaz(u) } }
            for await q in g { if let q { g.cancelAll(); return q } }
            return nil
        }
    }

    private func fetchFawaz(_ s: String) async -> Quote? {
        guard let url = URL(string: s), let data = try? await http.get(url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = obj["usd"] as? [String: Any] else { return nil }
        var out: [String: Double] = [:]
        for (k, v) in raw {
            let code = k.uppercased()
            // Only ISO fiat codes the tools know; the source mixes in coin tickers.
            guard code != "USD", CurrencyLexicon.fiatCodes.contains(code), let d = Self.positive(v) else { continue }
            out[code] = d
        }
        return out.isEmpty ? nil : (out, obj["date"] as? String)
    }

    /// Dated pins for today and yesterday (UTC) on both hosts, then the mutable `@latest`, as racing pairs.
    private func fawazTiers() -> [[String]] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd"
        let today = now(), yesterday = today.addingTimeInterval(-86400)
        var tiers: [[String]] = [today, yesterday].map(f.string(from:)).map { d in
            ["https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@\(d)/v1/currencies/usd.json",
             "https://\(d).currency-api.pages.dev/v1/currencies/usd.json"]
        }
        tiers.append(["https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/usd.json",
                      "https://latest.currency-api.pages.dev/v1/currencies/usd.json"])
        return tiers
    }

    // MARK: Sanity guard

    /// True when `value` moved by more than a factor of two from a rate whose own stamp is under seven days old.
    private func outOfRange(_ code: String, _ value: Double, old: RateTable?) -> Bool {
        guard let old, let o = old.rates[code], o > 0,
              now().timeIntervalSince(old.stamp(code)) <= Self.sanityWindow else { return false }
        return abs(log(value / o)) > log(2)
    }

    private func hasSuspect(_ rates: [String: Double], old: RateTable?) -> Bool {
        rates.contains { outOfRange($0.key, $0.value, old: old) }
    }

    /// First candidate inside the bound, else one both providers agree on, else one repeated from the previous refresh.
    private func choose(_ code: String, _ candidates: [Double], old: RateTable?) -> Double? {
        if let ok = candidates.first(where: { !outOfRange(code, $0, old: old) }) { return ok }
        if candidates.count == 2, abs(candidates[0] / candidates[1] - 1) <= Self.agreement { return candidates[0] }
        if let p = old?.pending?[code], p > 0, let ok = candidates.first(where: { abs($0 / p - 1) <= Self.agreement }) { return ok }
        return nil
    }
}
