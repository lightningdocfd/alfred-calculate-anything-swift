import Foundation

/// Exchange rates relative to one base code, with where they came from.
public struct RateTable: Codable, Equatable, Sendable {
    public var base: String
    public var rates: [String: Double]
    public var fetchedAt: Date
    public var source: String
    public var stale: Bool = false
    /// Source-reported publication date (yyyy-MM-dd), when the provider gives one.
    public var date: String?
    /// When each code was last fetched; codes absent here count as fetched at `fetchedAt`.
    public var stamps: [String: Date]?
    /// When the last successful refresh ran; nil means `fetchedAt`.
    public var refreshedAt: Date?
    /// Codes served from an expired or carried-over fetch; nil while `stale` is set means every code.
    public var staleCodes: Set<String>?
    /// Out-of-range candidates the last refresh rejected, kept so a persistent move is accepted next time.
    public var pending: [String: Double]?

    public init(base: String, rates: [String: Double], fetchedAt: Date, source: String, stale: Bool = false,
                date: String? = nil, stamps: [String: Date]? = nil, refreshedAt: Date? = nil,
                staleCodes: Set<String>? = nil, pending: [String: Double]? = nil) {
        self.base = base; self.rates = rates; self.fetchedAt = fetchedAt; self.source = source; self.stale = stale
        self.date = date; self.stamps = stamps; self.refreshedAt = refreshedAt
        self.staleCodes = staleCodes; self.pending = pending
    }

    /// When `code` was last fetched; codes without their own stamp count as refreshed at `refreshedAt ?? fetchedAt`.
    public func stamp(_ code: String) -> Date { stamps?[code] ?? refreshedAt ?? fetchedAt }

    /// Converts `amount` from one code to another through the base; nil if either code is unknown.
    public func convert(_ amount: Double, from: String, to: String) -> Double? {
        let f = from.uppercased(), t = to.uppercased()
        func rate(_ c: String) -> Double? { c == base.uppercased() ? 1 : rates[c] ?? rates[c.lowercased()] }
        guard let rf = rate(f), let rt = rate(t), rf > 0, rt > 0 else { return nil }
        let direct = amount / rf * rt
        let out = direct.isFinite ? direct : amount * (rt / rf)
        return out.isFinite ? out : nil
    }
}

/// Keyless rate sources behind a cache. Implementations live in Rates/.
public protocol RatesProviding: Sendable {
    /// Fiat rates (ECB via Frankfurter, fallback fawazahmed0). Stale cache is returned flagged when offline.
    func fiatRates() async throws -> RateTable
    /// Crypto table with base USD where rates[SYMBOL] is coins per 1 USD (symbol uppercased), CoinGecko then Coinbase.
    func cryptoRates(symbols: [String]) async throws -> RateTable
}

public enum RatesError: Error, Equatable { case unavailable(String) }
