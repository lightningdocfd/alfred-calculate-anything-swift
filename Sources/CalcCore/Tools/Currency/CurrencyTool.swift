import Foundation

/// Fiat conversions such as "100 usd to eur, gbp" or "10M eur in usd".
public struct CurrencyTool: Tool {
    public let name = "currency"
    public init() {}

    private static let krWord = try! NSRegularExpression(pattern: "(?<![\\p{L}])kr(?![\\p{L}])", options: .caseInsensitive)

    public func evaluate(_ query: String, context: Context) async -> [AlfredItem]? {
        let range = NSRange(query.startIndex..., in: query)
        if Self.krWord.firstMatch(in: query, range: range) != nil {
            // "kr" is Swedish for sv locales, otherwise ambiguous between SEK, NOK and DKK.
            let codes = context.settings.language.lowercased().hasPrefix("sv") ? ["SEK"] : ["SEK", "NOK", "DKK"]
            var rows: [AlfredItem] = []
            for code in codes {
                let q = Self.krWord.stringByReplacingMatches(in: query, range: range, withTemplate: code)
                rows += await evaluateResolved(q, context: context) ?? []
            }
            return rows.isEmpty ? nil : rows
        }
        return await evaluateResolved(query, context: context)
    }

    private func evaluateResolved(_ query: String, context: Context) async -> [AlfredItem]? {
        guard let provider = context.rates,
              let parsed = ConversionParser.parse(ToolSupport.expandIndianMultipliers(query, settings: context.settings), settings: context.settings, resolve: { CurrencyLexicon.resolve($0, coins: false) }),
              let amount = parsed.amount else { return nil }
        let explicit = !parsed.targets.isEmpty
        let targets = explicit ? parsed.targets : ConversionRows.defaultTargets(excluding: parsed.from.code, settings: context.settings)
        guard !targets.isEmpty else { return nil }
        let units = [parsed.from] + targets
        guard units.allSatisfy({ CurrencyLexicon.fiatCodes.contains($0.code) }) else { return nil }
        if !explicit && CurrencyLexicon.bareCollisions.contains(parsed.from.code) { return nil }

        let table: RateTable
        do { table = try await provider.fiatRates() } catch { return ConversionRows.errorRow(error, context: context) }
        let known = ConversionRows.codes(in: table)
        guard units.allSatisfy({ known.contains($0.code) }) else { return nil }
        return ConversionRows.rows(amount: amount, from: parsed.from, targets: targets, fiat: table, crypto: nil, context: context)
    }
}
