import Foundation

/// Shared conversion maths and Alfred rows for the fiat and crypto tools.
enum ConversionRows {
    /// Converts through USD when either side is a coin (crypto table is coins per USD), directly otherwise.
    static func convert(_ amount: Double, from: CurrencyUnit, to: CurrencyUnit, fiat: RateTable?, crypto: RateTable?) -> Double? {
        if !from.isCrypto && !to.isCrypto { return fiat?.convert(amount, from: from.code, to: to.code) }
        guard let out = convertViaUSD(amount, from: from, to: to, fiat: fiat, crypto: crypto), out.isFinite else { return nil }
        return out
    }

    private static func convertViaUSD(_ amount: Double, from: CurrencyUnit, to: CurrencyUnit, fiat: RateTable?, crypto: RateTable?) -> Double? {
        var usd = amount
        if from.isCrypto {
            guard let r = crypto?.rates[from.code], r > 0 else { return nil }
            usd = amount / r
        } else if from.code != "USD" {
            guard let v = fiat?.convert(amount, from: from.code, to: "USD") else { return nil }
            usd = v
        }
        if to.isCrypto {
            guard let r = crypto?.rates[to.code], r > 0 else { return nil }
            return usd * r
        }
        return to.code == "USD" ? usd : fiat?.convert(usd, from: "USD", to: to.code)
    }

    static func rows(amount: Double, from: CurrencyUnit, targets: [CurrencyUnit], fiat: RateTable?, crypto: RateTable?, context: Context) -> [AlfredItem]? {
        let s = context.settings
        guard amount.isFinite else { return [invalidRow(context)] }
        let multiple = targets.count > 1
        var overflow = false
        var items: [AlfredItem] = []
        var seen = Set<String>()
        for to in targets {
            if multiple && to.code == from.code { continue }
            guard seen.insert(to.code).inserted else { continue }
            guard let one = convert(1, from: from, to: to, fiat: fiat, crypto: crypto), one.isFinite else { continue }
            guard let out = convert(amount, from: from, to: to, fiat: fiat, crypto: crypto), out.isFinite else { overflow = true; continue }
            var display = ToolSupport.displaySettings([out], s)
            if to.isCrypto && abs(out) < 1 { display.decimals = max(display.decimals, 8) }
            let sci = ToolSupport.usesScientific(out, display)
            let shown = sci ? ToolSupport.scientific(out, s, digits: 6) : NumberFormat.display(out, settings: display)
            var rateSettings = s
            rateSettings.decimals = abs(one) >= 100 ? max(s.decimals, 2) : abs(one) >= 1 ? max(s.decimals, 4) : max(s.decimals, 8)
            var item = AlfredItem.value(
                title: "\(shown) \(to.code)", copy: shown, raw: sci ? ToolSupport.scientific(out, digits: 15) : NumberFormat.plain(out, decimals: display.decimals),
                withUnit: "\(shown) \(to.code)", strings: context.strings)
            let rate = ToolSupport.usesScientific(one, rateSettings)
                ? ToolSupport.scientific(one, s, digits: 6) : NumberFormat.display(one, settings: rateSettings)
            item.subtitle = "1 \(from.code) = \(rate) \(to.code)"
            if let stale = staleDate(from, to, fiat: fiat, crypto: crypto) { item.subtitle += " (\(text(context, "cached_rates_from", "cached rates from")) \(stale))" }
            items.append(item)
        }
        if items.isEmpty && overflow { return [invalidRow(context)] }
        return items.isEmpty ? nil : items
    }

    /// Date of the oldest stale rate this pair uses; nil when every rate it uses is fresh.
    private static func staleDate(_ from: CurrencyUnit, _ to: CurrencyUnit, fiat: RateTable?, crypto: RateTable?) -> String? {
        var found: [(Date, String)] = []
        for unit in [from, to] where unit.isCrypto || unit.code != "USD" {
            guard let table = unit.isCrypto ? crypto : fiat, table.stale else { continue }
            if let codes = table.staleCodes, !codes.contains(unit.code) { continue }
            let stamp = table.stamp(unit.code)
            let label = table.date.flatMap { stamp >= (table.refreshedAt ?? table.fetchedAt) ? $0 : nil } ?? dateString(stamp)
            found.append((stamp, label))
        }
        return found.min { $0.0 < $1.0 }?.1
    }

    private static func invalidRow(_ context: Context) -> AlfredItem {
        AlfredItem.error(text(context, "error_math_domain", "Invalid input"))
    }

    private static let krWord = try? NSRegularExpression(pattern: "(?<![\\p{L}])kr(?![\\p{L}])", options: .caseInsensitive)

    /// The query with "kr" replaced by each krona it can mean (SEK for sv languages, else SEK, NOK and DKK); nil without "kr".
    static func kronaVariants(_ query: String, settings: Settings) -> [String]? {
        let range = NSRange(query.startIndex..., in: query)
        guard let re = krWord, re.firstMatch(in: query, range: range) != nil else { return nil }
        let codes = settings.language.lowercased().hasPrefix("sv") ? ["SEK"] : ["SEK", "NOK", "DKK"]
        return codes.map { re.stringByReplacingMatches(in: query, range: range, withTemplate: $0) }
    }

    /// Rows for each krona reading; a reading that only errors (rates unavailable) stops the rest so the error shows once.
    static func eachKrona(_ variants: [String], _ evaluate: (String) async -> [AlfredItem]?) async -> [AlfredItem]? {
        var rows: [AlfredItem] = []
        for query in variants {
            let found = await evaluate(query) ?? []
            if !found.isEmpty, !found.contains(where: \.valid) {
                if rows.isEmpty { return found }
                break
            }
            rows += found
        }
        return rows.isEmpty ? nil : rows
    }

    static func errorRow(_ error: Error, context: Context) -> [AlfredItem] {
        [AlfredItem.error(text(context, "rates_unavailable", "Exchange rates unavailable"), subtitle: message(error))]
    }

    private static func message(_ error: Error) -> String {
        if case RatesError.unavailable(let m) = error { return m }
        return error.localizedDescription
    }

    /// Targets for a query with none: the configured base currencies other than the source.
    static func defaultTargets(excluding code: String, settings: Settings) -> [CurrencyUnit] {
        let list = settings.baseCurrency.split(whereSeparator: { ", ;".contains($0) }).map { $0.uppercased() }
        var codes: [String] = []
        for entry in list where entry != code && CurrencyLexicon.fiatCodes.contains(entry) && !codes.contains(entry) {
            codes.append(entry)
        }
        let configured = list.contains { CurrencyLexicon.fiatCodes.contains($0) }
        if codes.isEmpty && !configured { codes = [code == "USD" ? "EUR" : "USD"] }
        else if codes.isEmpty { codes = code == "USD" ? ["EUR", "GBP", "JPY"] : ["USD"] }
        return codes.map { CurrencyUnit(code: $0) }
    }

    static func codes(in table: RateTable) -> Set<String> {
        Set(table.rates.keys.map { $0.uppercased() } + [table.base.uppercased()])
    }

    private static func text(_ c: Context, _ key: String, _ fallback: String) -> String {
        let v = c.strings[key]
        return v == key ? fallback : v
    }

    private static func dateString(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullDate]
        f.timeZone = TimeZone.current
        return f.string(from: d)
    }
}
