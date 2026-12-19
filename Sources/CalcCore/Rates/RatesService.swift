import Foundation

/// Keyless fiat and crypto rates with JSON disk caches, source fallback and stale-while-revalidate serving.
public final class RatesService: RatesProviding {
    let dataDir: URL
    let settings: Settings
    let http: HTTPFetching
    let now: () -> Date
    /// Starts a detached `calc --refresh`; nil means expired caches are refreshed in-process.
    let refreshLauncher: (() -> Void)?
    let deadline: Double

    static let backoff: TimeInterval = 60
    static let sanityWindow: TimeInterval = 7 * 86400
    static let fiatKeep: TimeInterval = 30 * 86400
    static let cryptoKeep: TimeInterval = 24 * 3600

    public init(dataDir: URL, settings: Settings, http: HTTPFetching = URLSessionFetcher(), now: @escaping () -> Date = Date.init,
                refreshLauncher: (() -> Void)? = RatesService.defaultLauncher(), deadline: Double = 6) {
        self.dataDir = dataDir; self.settings = settings; self.http = http; self.now = now
        self.refreshLauncher = refreshLauncher; self.deadline = deadline
    }

    // MARK: Fiat

    public func fiatRates() async throws -> RateTable {
        let file = "rates-fiat.json"
        let cached = readCache(file)
        let ttl = settings.fiatCacheHours * 3600
        if let c = cached, isFresh(c.refreshedAt ?? c.fetchedAt, ttl: ttl) {
            var t = c; t.stale = now().timeIntervalSince(oldestStamp(c)) >= ttl
            return t
        }
        if let c = cached, refreshLauncher != nil {
            spawnRefreshIfDue()
            var t = c; t.stale = true
            return t
        }
        guard let fetched = await withDeadline(deadline, { await self.fetchFiat(old: cached) }) ?? nil else {
            return try staleOrThrow(cached, "fiat")
        }
        return commitFiat(fetched)
    }

    private struct FiatFetch { var rates: [String: Double]; var date: String?; var source: String }

    private func fetchFiat(old: RateTable?) async -> FiatFetch? {
        let fx = await frankfurter(old: old)
        var rates = fx?.rates ?? [:]
        let known = old.map { Set($0.rates.keys) } ?? CurrencyLexicon.fiatCodes
        let lacking = known.contains { $0 != "USD" && rates[$0] == nil }
        var broad: (rates: [String: Double], date: String?)?
        if fx == nil || lacking { broad = await fawaz(old: old) }
        guard fx != nil || broad != nil else { return nil }
        for (code, v) in broad?.rates ?? [:] where rates[code] == nil { rates[code] = v }
        let source = [fx != nil ? "frankfurter" : nil, broad != nil ? "fawazahmed0" : nil].compactMap { $0 }.joined(separator: "+")
        return FiatFetch(rates: rates, date: fx?.date ?? broad?.date, source: source)
    }

    private func commitFiat(_ f: FiatFetch) -> RateTable {
        let t = now()
        return withLock(".rates-fiat.lock") {
            let disk = readCache("rates-fiat.json")
            var rates = f.rates; rates["USD"] = 1
            var stamps = rates.mapValues { _ in t }
            var carried = false
            if let d = disk {
                for (code, v) in d.rates where rates[code] == nil {
                    let s = stamp(d, code)
                    guard t.timeIntervalSince(s) < Self.fiatKeep else { continue }
                    rates[code] = v; stamps[code] = s; carried = true
                }
            }
            var table = RateTable(base: "USD", rates: rates, fetchedAt: stamps.values.min() ?? t, source: f.source,
                                  date: f.date, stamps: stamps, refreshedAt: t)
            writeCache(table, "rates-fiat.json")
            table.stale = carried
            return table
        }
    }

    private func frankfurter(old: RateTable?) async -> (rates: [String: Double], date: String?)? {
        guard let url = URL(string: "https://api.frankfurter.dev/v1/latest?base=USD"),
              let data = try? await http.get(url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = obj["rates"] as? [String: Any] else { return nil }
        var out: [String: Double] = [:]
        for (k, v) in raw {
            let code = k.uppercased()
            if let d = Self.positive(v), accepts(code, d, old: old) { out[code] = d }
        }
        return out.isEmpty ? nil : (out, obj["date"] as? String)
    }

    private func fawaz(old: RateTable?) async -> (rates: [String: Double], date: String?)? {
        for s in fawazURLs() {
            guard let url = URL(string: s), let data = try? await http.get(url),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let raw = obj["usd"] as? [String: Any] else { continue }
            var out: [String: Double] = [:]
            for (k, v) in raw {
                let code = k.uppercased()
                // Only ISO fiat codes the tools know; the source mixes in coin tickers.
                guard code != "USD", CurrencyLexicon.fiatCodes.contains(code), let d = Self.positive(v), accepts(code, d, old: old) else { continue }
                out[code] = d
            }
            if !out.isEmpty { return (out, obj["date"] as? String) }
        }
        return nil
    }

    /// Dated pins for today and yesterday (UTC) on both hosts, then the mutable `@latest` as a last resort.
    private func fawazURLs() -> [String] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyy-MM-dd"
        let today = now(), yesterday = today.addingTimeInterval(-86400)
        var urls: [String] = []
        for d in [today, yesterday].map(f.string(from:)) {
            urls.append("https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@\(d)/v1/currencies/usd.json")
            urls.append("https://\(d).currency-api.pages.dev/v1/currencies/usd.json")
        }
        urls.append("https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@latest/v1/currencies/usd.json")
        urls.append("https://latest.currency-api.pages.dev/v1/currencies/usd.json")
        return urls
    }

    /// A new rate is rejected when it moves more than 50% from a cache younger than seven days.
    private func accepts(_ code: String, _ value: Double, old: RateTable?) -> Bool {
        guard let old, let o = old.rates[code], o > 0,
              now().timeIntervalSince(old.refreshedAt ?? old.fetchedAt) <= Self.sanityWindow else { return true }
        return abs(value / o - 1) <= 0.5
    }
}
