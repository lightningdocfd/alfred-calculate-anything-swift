import Foundation

/// Forces a rates update (the _carefresh keyword) and describes what happened in one line.
public enum RatesRefresh {
    /// Settings that treat every cached table as expired, so the provider refetches.
    public static func forcing(_ settings: Settings) -> Settings {
        var s = settings
        s.fiatCacheHours = 0
        s.cryptoCacheMinutes = 0
        return s
    }

    public static func run(_ rates: RatesProviding) async -> String {
        // The claim is held for the whole run so two refreshes never overlap and commit older data over newer.
        var claim: Int32 = -1
        if let service = rates as? RatesService {
            guard let fd = service.claimRefresh() else { return "Rates: refresh already running" }
            claim = fd
        }
        defer { (rates as? RatesService)?.releaseRefresh(claim) }
        (rates as? RatesService)?.cacheWriteFailed.set(false)
        async let fiat = describe("Fiat", { try await rates.fiatRates() }, unit: "rates")
        async let crypto = describe("Crypto", { try await rates.cryptoRates(symbols: []) }, unit: "coins")
        var parts = await [fiat, crypto]
        if let service = rates as? RatesService, service.cacheWriteFailed.get() { parts.append("Cache: not saved") }
        return parts.joined(separator: ". ")
    }

    /// True when either source reported no usable rates or the cache could not be written (offline with a stale cache still counts as refreshed).
    public static func failed(_ summary: String) -> Bool {
        summary.contains(": No ") || summary.contains(": unavailable") || summary.contains("Cache: not saved")
    }

    private static func describe(_ label: String, _ fetch: () async throws -> RateTable, unit: String) async -> String {
        do {
            let t = try await fetch()
            if t.stale {
                let day = DatePattern.format("Y-m-d", t.fetchedAt, TimeZone.current)
                return "\(label): offline, kept \(t.rates.count) \(unit) from \(day)"
            }
            return "\(label): \(t.rates.count) \(unit) from \(t.source)"
        } catch {
            if case RatesError.unavailable(let message) = error { return "\(label): \(message)" }
            return "\(label): unavailable"
        }
    }
}
