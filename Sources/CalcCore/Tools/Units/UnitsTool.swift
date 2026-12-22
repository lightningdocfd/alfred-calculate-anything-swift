import Foundation

/// Converts between physical units: "10 km to mi", "100oz kg", "1 l = gal", "10 km to mi, ft".
public struct UnitsTool: Tool {
    public let name = "units"
    public init() {}

    private static let stopWords: Set<String> = ["to", "in", "as", "="]

    public func evaluate(_ query: String, context: Context) async -> [AlfredItem]? {
        guard query.mayNameUnit else { return nil }
        return await UnitsTable.$smallCalorie.withValue(context.settings.calorieUnit == .small) { await evaluateAnyCase(query, context: context) }
    }

    private func evaluateAnyCase(_ query: String, context: Context) async -> [AlfredItem]? {
        let strict = await evaluateCased(query, context: context)
        // "5 MM to IN": units typed all in capitals are read case-insensitively when their case reading fails
        let unitText = query.split(separator: " ").filter { !Self.stopWords.contains($0.lowercased()) }.joined()
        guard strict?.contains(where: \.valid) != true, unitText.contains(where: \.isLetter), !unitText.contains(where: \.isLowercase) else { return strict }
        let caseless = await evaluateCased(Self.keepByteRates(query.lowercased()), context: context)
        return caseless?.contains(where: \.valid) == true ? caseless : strict
    }

    private func evaluateCased(_ query: String, context: Context) async -> [AlfredItem]? {
        let verdict = ScaleFormat.check(query)
        if verdict == .skip { return nil }
        if let compound = Self.expandCompound(query, settings: context.settings) {
            return await evaluateCased(compound, context: context)
        }
        guard let (parsed, parsedRest) = Self.splitAmount(query, settings: context.settings) else { return nil }
        var amount = parsed, rest = parsedRest
        if verdict == .overflow { amount = .infinity }
        // "3 lakh m to km": a multiplier word before a unit scales the amount
        let parts = rest.split(separator: " ", maxSplits: 1).map(String.init)
        if parts.count == 2, let k = Self.bareMultiplier(parts[0]), !Self.stopWords.contains(parts[1].lowercased().split(separator: " ").first.map(String.init) ?? "") {
            amount *= k; rest = parts[1]
        }
        if let words = Self.bareMultiplier(rest) {
            let v = amount * words
            guard v.isFinite else { return [ScaleFormat.invalid(context.strings)] }
            let shown = ToolSupport.fmt(v, context.settings)
            return [.value(title: shown, copy: shown, raw: ToolSupport.raw(v), strings: context.strings)]
        }
        if let composite = Self.composite(amount: amount, rest: rest, context: context) { return composite }
        guard let (from, targets) = Self.splitUnits(rest) else {
            return Self.defaultConversions(amount: amount, unitText: rest, query: query, context: context) ?? Self.ambiguousRow(rest, context: context)
        }
        if !amount.isFinite { return [ScaleFormat.invalid(context.strings)] }
        var items: [AlfredItem] = []
        for target in targets {
            guard let pair = Self.pick(from: from, to: target) else {
                items.append(.error(String(format: ToolSupport.tr(context.strings, "error_unit_convert", "Error, you can not convert from %@ to %@"), UnitsTable.displayName(from[0]), UnitsTable.displayName(target[0]))))
                continue
            }
            items += Self.rows(amount: amount, from: pair.0, to: pair.1, context: context)
        }
        return items
    }

    /// "10 km", "1 lb", "100 f": a few common conversions for an amount with no target unit.
    private static func defaultConversions(amount: Double, unitText: String, query: String, context: Context) -> [AlfredItem]? {
        var found = UnitsTable.candidates(unitText).filter { defaultIds(for: $0) != nil }
        if found.contains(where: { $0.id == "knot" }) { found.removeAll { $0.id == "kilonewton" } }
        guard !found.isEmpty, amount.isFinite else { return nil }
        // "10k", "5m", "2b", "3t" with no space are number suffixes, not units
        let spaced = query.range(of: #"[0-9.,]\s+\S"#, options: .regularExpression) != nil
        if !spaced, unitText.count == 1, "kmbt".contains(unitText.lowercased()) { return nil }
        if unitText.lowercased() == "k" { return nil }   // a bare "k" stays a number suffix, "kelvin" converts
        // an ambiguous word (oz: weight or fluid) shows each reading's best match and says which is which
        let ambiguous = found.count > 1
        var items: [AlfredItem] = []
        for from in found {
            let ids = defaultIds(for: from) ?? []
            for id in ambiguous ? Array(ids.prefix(1)) : ids {
                guard let to = UnitsTable.displayUnit(id) else { continue }
                var rows = Self.rows(amount: amount, from: from, to: to, context: context, fractions: false)
                if let bad = rows.first(where: { !$0.valid }) { return [bad] }   // out of range: one error, no partial answer
                if ambiguous { for i in rows.indices { rows[i].subtitle = ToolSupport.tr(context.strings, "unit_dim_" + from.dim.rawValue, from.dim.rawValue.capitalized) } }
                items += rows
            }
        }
        return items.isEmpty ? nil : items
    }

    /// One error row naming the first unit whose capitalisation makes its prefix ambiguous ("Ms", "pA", "Nm").
    private static func ambiguousRow(_ rest: String, context: Context) -> [AlfredItem]? {
        let tokens = rest.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "=" }).map(String.init)
        let pairs = zip(tokens, tokens.dropFirst()).map { $0 + " " + $1 }
        guard let bad = tokens.first(where: { !stopWords.contains($0.lowercased()) && UnitsTable.isAmbiguous($0) })
                ?? pairs.first(where: { isSpacedAmbiguous($0) }) else { return nil }
        return [.error(String(format: ToolSupport.tr(context.strings, "error_unit_ambiguous", "Ambiguous unit %@: check its capitalisation"), bad))]
    }

    /// True for two unit words that written together are an ambiguous symbol ("N m" as "Nm"); "m m" reads as "mm" and is not.
    private static func isSpacedAmbiguous(_ pair: String) -> Bool {
        let words = pair.split(separator: " ").map(String.init)
        guard words.count == 2, !words.contains(where: { stopWords.contains($0.lowercased()) }) else { return false }
        return UnitsTable.isAmbiguous(words.joined())
    }

    /// "mb/s" lowercased from "MB/S" goes back to the byte-rate spelling "MB/s".
    private static func keepByteRates(_ lowered: String) -> String {
        guard let re = try? NSRegularExpression(pattern: #"(?<![a-z])([kmgt]?)b/s(?![a-z])"#) else { return lowered }
        let ns = NSMutableString(string: lowered)
        for m in re.matches(in: lowered, range: NSRange(location: 0, length: ns.length)).reversed() {
            let prefix = ns.substring(with: m.range(at: 1))
            ns.replaceCharacters(in: m.range, with: (prefix == "k" ? "k" : prefix.uppercased()) + "B/s")
        }
        return ns as String
    }

    /// Default targets for a unit; a prefixed SI unit ("Mm", "mJ") uses its base unit's.
    private static func defaultIds(for unit: UnitDef) -> [String]? {
        let ids = UnitsTable.defaultTargets[unit.id] ?? unit.baseId.flatMap { UnitsTable.defaultTargets[$0] }
        // the calorie row follows the calorie setting
        return UnitsTable.smallCalorie ? ids : ids?.map { $0 == "cal" ? "kcal" : $0 }
    }

    // MARK: parsing

    /// Leading signed number and the remaining text; nil without a number.
    static func splitAmount(_ query: String, settings: Settings) -> (Double, String)? {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard let r = q.range(of: #"^[-+]?(?:\d[\d,. ]*|\.\d+)(?:(?<=[0-9.,])[eE][-+]?\d+)?"#, options: .regularExpression) else { return nil }
        var numText = String(q[r])
        var rest = String(q[r.upperBound...])
        // a trailing "." or "," belongs to the text, not the number
        while let last = numText.last, last == "." || last == "," || last == " " {
            numText.removeLast(); rest = String(last) + rest
        }
        if numText.hasPrefix("+") { numText.removeFirst() }
        guard let v = NumberFormat.parse(numText, settings: settings) ?? (ScaleFormat.overflowing(numText) ? Double.infinity : nil) else { return nil }
        return (v, rest.trimmingCharacters(in: .whitespaces))
    }

    /// "5 ft 3 in to cm": a run of amounts in descending units of one dimension, rewritten as a single amount of the smallest unit.
    static func expandCompound(_ query: String, settings: Settings) -> String? {
        // "-5 ft 3 in": a leading minus negates the whole run
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("-"), !trimmed.dropFirst().hasPrefix("-"), let positive = expandCompound(String(trimmed.dropFirst()), settings: settings) {
            return "-" + positive
        }
        if let r = expandCompoundParts(query, settings: settings) { return r }
        // "2 m 30 s": a leading "m" is minutes when a later part is a time unit
        guard let re = try? NSRegularExpression(pattern: #"^(\s*\d+(?:[.,]\d+)?\s*)m(?=\s*\d)"#, options: [.caseInsensitive]),
              let m = re.firstMatch(in: query, range: NSRange(location: 0, length: (query as NSString).length)) else { return nil }
        return expandCompoundParts((query as NSString).replacingCharacters(in: m.range(at: 0), with: (query as NSString).substring(with: m.range(at: 1)) + "min"), settings: settings)
    }

    private static func expandCompoundParts(_ query: String, settings: Settings) -> String? {
        let number = #"\d+(?:[.,]\d+)?"#
        guard let re = try? NSRegularExpression(pattern: #"\s*("# + number + #")\s*([\p{L}'"′″]+)"#, options: []) else { return nil }
        let ns = query as NSString
        var parts: [(Double, UnitDef)] = []
        var pos = 0
        while pos < ns.length, let m = re.firstMatch(in: query, options: [.anchored], range: NSRange(location: pos, length: ns.length - pos)) {
            guard let n = NumberFormat.parse(ns.substring(with: m.range(at: 1)), settings: settings) else { return nil }
            let text = ns.substring(with: m.range(at: 2))
            var found = UnitsTable.candidates(text)
            if let first = parts.first?.1 {
                if found.isEmpty || !found.contains(where: { $0.dim == first.dim }), text.lowercased() == "m", first.dim == .time { found = UnitsTable.candidates("min") }
                guard let u = found.first(where: { $0.dim == first.dim }) else { return nil }
                guard u.factor < parts[parts.count - 1].1.factor else { return nil }
                parts.append((n, u))
            } else {
                guard let u = found.first else { return nil }
                parts.append((n, u))
            }
            pos = m.range.location + m.range.length
        }
        guard parts.count >= 2, let smallest = parts.last?.1, ![.temperature, .fuel, .count].contains(smallest.dim) else { return nil }
        let rest = ns.substring(from: pos).trimmingCharacters(in: .whitespaces)
        let word = rest.split(separator: " ").first?.lowercased() ?? ""
        guard rest.isEmpty || stopWords.contains(word) || rest.hasPrefix("=") else { return nil }
        let total = parts.reduce(0.0) { $0 + $1.0 * $1.1.factor } / smallest.factor
        let text = ToolSupport.roundTripText(total, settings)
        if rest.isEmpty {
            // no target: show the total in the largest unit given and in the base unit
            let base = UnitsTable.all.first { $0.dim == smallest.dim && $0.factor == 1 }.map(token)
            var targets: [String] = []
            for id in [token(parts[0].1), base].compactMap({ $0 }) where id != token(smallest) && !targets.contains(id) { targets.append(id) }
            return "\(text) \(token(smallest)) to " + targets.joined(separator: ", ")
        }
        return "\(text) \(token(smallest)) \(rest)"
    }

    /// Text that parses back to the unit: its table id, or the typed symbol for a prefixed SI unit ("Mm").
    private static func token(_ unit: UnitDef) -> String {
        unit.id.hasPrefix("si:") ? unit.symbol : unit.id
    }

    /// "lakh", "lac" or "crore" alone after the number: the plain multiplier.
    static func bareMultiplier(_ rest: String) -> Double? {
        switch rest.lowercased() {
        case "lakh", "lakhs", "lac", "lacs": return 1e5
        case "crore", "crores": return 1e7
        default: return nil
        }
    }

    /// Splits "km to mi, ft" into source candidates and one candidate list per target.
    static func splitUnits(_ rest: String) -> ([UnitDef], [[UnitDef]])? {
        let tokens = rest.replacingOccurrences(of: "=", with: " = ")
            .split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard tokens.count >= 2 else { return nil }
        func attempt(_ i: Int, skipStop: Bool) -> ([UnitDef], [[UnitDef]])? {
            // "N m" is one ambiguous symbol, not newton to metre
            if !skipStop, isSpacedAmbiguous(tokens[i - 1] + " " + tokens[i]) { return nil }
            let from = UnitsTable.candidates(tokens[0..<i].joined(separator: " "))
            guard !from.isEmpty else { return nil }
            let right = tokens[(skipStop ? i + 1 : i)...].joined(separator: " ")
            let parts = right.split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            let targets = parts.map { UnitsTable.candidates($0) }
            guard !targets.isEmpty, targets.allSatisfy({ !$0.isEmpty }) else { return nil }
            return (from, targets)
        }
        for i in 1..<tokens.count where stopWords.contains(tokens[i].lowercased()) && i + 1 < tokens.count {
            if let r = attempt(i, skipStop: true) { return r }
        }
        for i in 1..<tokens.count {
            if let r = attempt(i, skipStop: false) { return r }
        }
        return nil
    }

    /// First candidate pair in the same dimension; resolves ambiguous aliases such as "oz".
    static func pick(from: [UnitDef], to: [UnitDef]) -> (UnitDef, UnitDef)? {
        for f in from { for t in to where f.dim == t.dim { return (f, t) } }
        return nil
    }

    // MARK: composite output

    /// "1 m to ft in", "10 kg to lb oz": a target list of two or three units of one dimension, largest first, shown as whole parts plus a remainder.
    private static func composite(amount: Double, rest: String, context: Context) -> [AlfredItem]? {
        let tokens = rest.split(separator: " ").map(String.init)
        guard amount.isFinite, tokens.count >= 3 else { return nil }
        for i in 1..<(tokens.count - 1) where stopWords.contains(tokens[i].lowercased()) {
            let from = UnitsTable.candidates(tokens[0..<i].joined(separator: " "))
            let targetTokens = Array(tokens[(i + 1)...])
            guard !from.isEmpty, (2...3).contains(targetTokens.count) else { continue }
            for f in from where ![.temperature, .fuel, .count].contains(f.dim) {
                let parts = targetTokens.compactMap { UnitsTable.candidates($0).first(where: { $0.dim == f.dim }) }
                guard parts.count == targetTokens.count, zip(parts, parts.dropFirst()).allSatisfy({ $0.factor > $1.factor }) else { continue }
                return compositeRows(amount: amount, from: f, parts: parts, context: context)
            }
        }
        return nil
    }

    private static func compositeRows(amount: Double, from: UnitDef, parts: [UnitDef], context: Context) -> [AlfredItem] {
        let decimals = context.settings.decimals
        var remaining = abs(amount) * from.factor / parts[0].factor
        var whole: [Double] = []
        for (i, unit) in parts.enumerated() where i < parts.count - 1 {
            let w = remaining.rounded(.down)
            whole.append(w)
            remaining = (remaining - w) * unit.factor / parts[i + 1].factor
        }
        guard remaining.isFinite, remaining < 1e15, whole.allSatisfy({ $0.isFinite && $0 < 1e15 }) else { return [ScaleFormat.invalid(context.strings)] }
        var last = Double(NumberFormat.plain(ScaleFormat.clean(remaining), decimals: decimals)) ?? remaining
        // a remainder that rounds up to a whole larger unit carries into it
        for i in stride(from: parts.count - 1, to: 0, by: -1) {
            let ratio = parts[i - 1].factor / parts[i].factor
            let carried = i == parts.count - 1 ? last : whole[i]
            guard carried >= ratio * (1 - 1e-12) else { break }
            if i == parts.count - 1 { last = 0 } else { whole[i] = 0 }
            whole[i - 1] += 1
        }
        var s0 = context.settings; s0.decimals = 0
        var pieces = whole.enumerated().map { "\(NumberFormat.display($1, settings: s0)) \(compositeLabel(parts[$0]))" }
        pieces.append("\(ScaleFormat.show(last, context.settings)) \(compositeLabel(parts[parts.count - 1]))")
        let title = (amount < 0 ? "-" : "") + pieces.joined(separator: " ")
        let total = convert(amount, from: from, to: parts[parts.count - 1])
        return [.value(title: title, copy: title, raw: ScaleFormat.raw(total, decimals: 10), withUnit: title, strings: context.strings)]
    }

    /// Short symbol for a composite row part: time units use h, min, s instead of their long names.
    private static func compositeLabel(_ unit: UnitDef) -> String {
        let short = ["s": "s", "ms": "ms", "μs": "μs", "ns": "ns", "min": "min", "hr": "h", "day": "d", "week": "wk", "month": "mo", "year": "yr"]
        return unit.dim == .time ? short[unit.id] ?? unit.symbol : unit.symbol
    }

    // MARK: conversion

    static func convert(_ v: Double, from: UnitDef, to: UnitDef) -> Double {
        if from.dim == .fuel {
            guard v > 0 else { return .nan }
            let kmpl = from.id == "l100km" ? 100 / v : v * from.factor
            return to.id == "l100km" ? 100 / kmpl : kmpl / to.factor
        }
        guard from.dim == .temperature else {
            let r = v * from.factor / to.factor
            return r.isFinite ? r : v * (from.factor / to.factor)
        }
        let kv = kelvin(v, from)
        guard !kv.isNaN else { return kv }
        // Celsius and Fahrenheit convert directly so landmarks such as 32 f to c land exactly
        switch (from.id, to.id) {
        case ("f", "c"): return (v - 32) / 9 * 5
        case ("c", "f"): return v / 5 * 9 + 32
        case (_, "c"): return kv - 273.15
        case (_, "f"): return kv / 5 * 9 - 459.67
        default: return kv
        }
    }

    /// Kelvin value of a temperature; below absolute zero (beyond rounding noise) is NaN.
    static func kelvin(_ v: Double, _ from: UnitDef) -> Double {
        let k: Double
        switch from.id {
        case "c": k = v + 273.15
        case "f": k = (v + 459.67) / 9 * 5
        default: k = v
        }
        if k < -1e-9 { return .nan }
        return max(k, 0)
    }

    // MARK: output

    private static func settingsFor(_ unit: UnitDef, _ s: Settings) -> Settings {
        var out = s
        if unit.dim != .temperature, unit.dim != .fuel { out.decimals = max(s.decimals, 8) }
        return out
    }

    private static func show(_ v: Double, _ s: Settings) -> String { ScaleFormat.show(v, s) }

    private static func label(_ unit: UnitDef, value: Double) -> String {
        guard let plural = unit.plural else { return unit.symbol }
        return abs(value) == 1 ? unit.symbol : plural
    }

    private static func rows(amount: Double, from: UnitDef, to: UnitDef, context: Context, fractions: Bool = true) -> [AlfredItem] {
        let s = settingsFor(to, context.settings)
        if from.dim == .temperature, kelvin(amount, from).isNaN { return [ScaleFormat.invalid(context.strings)] }
        let rawConverted = convert(amount, from: from, to: to)
        guard rawConverted.isFinite else { return [ScaleFormat.invalid(context.strings)] }
        let converted = ScaleFormat.clean(rawConverted)
        let shown = show(converted, s)
        let unitText = label(to, value: Double(NumberFormat.plain(converted, decimals: s.decimals)) ?? converted)
        let raw = ScaleFormat.raw(converted, decimals: s.decimals)
        let title = "\(shown) \(unitText)"
        var items = [AlfredItem.value(title: title, copy: shown, raw: raw, withUnit: title, strings: context.strings)]

        if fractions, converted >= 1, UnitsTable.fractionTargets.contains(to.id), let smallID = UnitsTable.fraction[to.id], let small = UnitsTable.byId[smallID] {
            let fs = settingsFor(small, context.settings)
            let ratio = ScaleFormat.clean(convert(1, from: to, to: small))
            // the remainder comes from the amount in the smaller unit, which keeps it exact for huge values
            let smallTotal = convert(amount, from: from, to: small)
            let whole = (smallTotal / ratio).rounded(.towardZero)
            let fracValue = ScaleFormat.clean(smallTotal - whole * ratio)
            let shownFrac = Double(NumberFormat.plain(fracValue, decimals: fs.decimals)) ?? fracValue
            // a remainder that rounds to zero or to a whole larger unit, or is below the amount's precision, gets no row
            if shownFrac > 0, shownFrac < ratio, smallTotal.ulp <= 1 {
                var s0 = context.settings; s0.decimals = 0
                let ft = "\(NumberFormat.display(whole, settings: s0)) \(to.symbol), \(show(fracValue, fs)) \(small.symbol)"
                items.append(.value(title: ft, copy: shown, raw: raw, withUnit: ft, strings: context.strings))
            }
        }
        return items
    }
}
