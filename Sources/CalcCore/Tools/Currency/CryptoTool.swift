import Foundation

/// The outcome of an async throwing call; the standard `Result` initializer for this is missing before Swift 6.4.
private func captured<T: Sendable>(_ operation: @Sendable () async throws -> T) async -> Result<T, Error> {
    do { return .success(try await operation()) } catch { return .failure(error) }
}

/// Coin conversions such as "1 btc to usd", "1000 doge btc" or a bare "btc".
public struct CryptoTool: Tool {
    public let name = "crypto"
    public init() {}

    public func evaluate(_ query: String, context: Context) async -> [AlfredItem]? {
        guard query.mayNameUnit else { return nil }
        if let variants = ConversionRows.kronaVariants(query, settings: context.settings) {
            return await ConversionRows.eachKrona(variants) { await evaluateResolved($0, context: context) }
        }
        return await evaluateResolved(query, context: context)
    }

    private func evaluateResolved(_ query: String, context: Context) async -> [AlfredItem]? {
        guard let provider = context.rates,
              let parsed = ConversionParser.parse(ToolSupport.expandIndianMultipliers(query, settings: context.settings), settings: context.settings, resolve: { CurrencyLexicon.resolve($0, coins: true) })
        else { return nil }
        // Unit words that are also tickers need an explicit target ("ton" alone is a unit).
        if parsed.targets.isEmpty, ["TON"].contains(parsed.from.code) { return nil }
        let targets = parsed.targets.isEmpty ? ConversionRows.defaultTargets(excluding: parsed.from.code, settings: context.settings) : parsed.targets
        let units = [parsed.from] + targets
        guard units.contains(where: { $0.isCrypto }), !targets.isEmpty else { return nil }
        guard units.allSatisfy({ $0.isCrypto || CurrencyLexicon.fiatCodes.contains($0.code) }) else { return nil }

        var coins: [String] = []
        for u in units where u.isCrypto && !coins.contains(u.code) { coins.append(u.code) }
        let fiatUnits = units.filter { !$0.isCrypto && $0.code != "USD" }
        let coinList = coins
        async let cryptoResult = captured { try await provider.cryptoRates(symbols: coinList) }
        async let fiatResult: Result<RateTable, Error>? = fiatUnits.isEmpty ? nil : captured { try await provider.fiatRates() }
        let (cr, fr) = await (cryptoResult, fiatResult)
        let crypto: RateTable
        do { crypto = try cr.get() } catch { return ConversionRows.errorRow(error, context: context) }
        func available(_ unit: CurrencyUnit) -> Bool { !unit.isCrypto || (crypto.rates[unit.code] ?? 0) > 0 }
        // a coin target without a price is dropped so the other targets still show
        let shown = targets.filter(available)
        guard available(parsed.from), !shown.isEmpty else { return nil }

        var fiat: RateTable?
        if let fr {
            let table: RateTable
            do { table = try fr.get() } catch { return ConversionRows.errorRow(error, context: context) }
            let known = ConversionRows.codes(in: table)
            guard fiatUnits.allSatisfy({ known.contains($0.code) }) else { return nil }
            fiat = table
        }
        return ConversionRows.rows(amount: parsed.amount ?? 1, from: parsed.from, targets: shown, fiat: fiat, crypto: crypto, context: context)
    }
}
