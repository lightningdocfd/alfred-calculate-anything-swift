import Foundation

/// Helpers shared by the data storage, px/em/rem, VAT, percentage and math tools.
enum ToolSupport {
    /// A number with optional thousands/decimal separators, either style ("1,234.56" or "1.234,56").
    static let number = #"(?:\d+(?:[.,]\d+)*|[.,]\d+)(?:[eE][-+]?\d+)?"#
    static let signedNumber = "-?" + number

    /// The A$, C$ and CA$ dollar prefixes, single-character currency symbols and common lower-case ISO codes.
    static let currencyPattern = #"(?i:\b(?:ca|a|c)\$)|[$€£¥₹₩₺₪₦₴₱₡₽]|\b(?:usd|eur|gbp|jpy|cad|aud|chf|cny|inr|sek|nok|dkk|mxn|brl|rub)\b"#

    /// Replaces currency symbols and common ISO codes with spaces.
    static func stripCurrency(_ text: String) -> String {
        text.replacingOccurrences(of: currencyPattern, with: " ", options: .regularExpression)
    }

    /// A number (with an optional exponent, never starting inside one) followed by lakh, lac or crore.
    private static let indianMultiplierRegex = try? NSRegularExpression(
        pattern: "(?<![\\w.,#:])(?<![eE][-+])((?:\\d+(?:[.,]\\d+)*|[.,]\\d+)(?:[eE][-+]?\\d+)?)\\s*(lakhs?|lacs?|crores?)(?![\\p{L}\\d])",
        options: [.caseInsensitive])

    /// Rewrites "5 lakh", "1.5 crore" (lac, lakhs, crores) as plain numbers: "5 lakh usd" becomes "500000 usd".
    static func expandIndianMultipliers(_ query: String, settings: Settings) -> String {
        guard query.mayNameIndianMultiplier, let re = indianMultiplierRegex else { return query }
        var out = query
        let ns = query as NSString
        for m in re.matches(in: query, range: NSRange(location: 0, length: ns.length)).reversed() {
            guard let v = NumberFormat.parse(ns.substring(with: m.range(at: 1)), settings: settings) else { continue }
            if countTargetFollows(ns.substring(from: m.range.location + m.range.length)) { continue }
            let word = ns.substring(with: m.range(at: 2)).lowercased()
            let scaled = v * (word.hasPrefix("c") ? 1e7 : 1e5)
            guard scaled.isFinite else { continue }
            out = (out as NSString).replacingCharacters(in: m.range, with: roundTripText(scaled, settings))
        }
        return out
    }

    /// True when the text after a multiplier word is "to <count unit>" ("10 lakh to crore"): a unit conversion, not a plain number.
    private static func countTargetFollows(_ tail: String) -> Bool {
        guard let g = match(#"\s*(?:to|in|as|=)\s*(\p{L}+)(?:[\s,].*)?"#, in: tail) else { return false }
        return UnitsTable.candidates(g[0]).contains { $0.dim == .count }
    }

    /// Number text for rewriting a query: 15 significant digits, as plain decimals unless that would lose the value ("1e-15").
    static func roundTripText(_ v: Double, _ s: Settings) -> String {
        let clean = ScaleFormat.clean(v)
        let plain = NumberFormat.plain(clean, decimals: 10)
        let text = Double(plain) == clean ? plain : "\(clean)"
        return s.decimalSeparator == "." ? text : text.replacingOccurrences(of: ".", with: String(s.decimalSeparator))
    }

    /// Lowercases, trims and collapses whitespace.
    static func normalize(_ query: String) -> String {
        query.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Full-match regex (case-insensitive); returns the capture groups, or nil when it does not match.
    static func match(_ pattern: String, in text: String) -> [String]? {
        guard let re = compiled(pattern) else { return nil }
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (1..<max(m.numberOfRanges, 1)).map { i in
            m.range(at: i).location == NSNotFound ? "" : ns.substring(with: m.range(at: i))
        }
    }

    /// Pattern-keyed cache of compiled regexes; the lock makes it safe to share between threads.
    private final class RegexCache: @unchecked Sendable {
        private let lock = NSLock()
        private var table: [String: NSRegularExpression] = [:]

        func regex(_ pattern: String) -> NSRegularExpression? {
            lock.lock(); defer { lock.unlock() }
            if let re = table[pattern] { return re }
            guard let re = try? NSRegularExpression(pattern: "^" + pattern + "$", options: [.caseInsensitive]) else { return nil }
            table[pattern] = re
            return re
        }
    }
    private static let regexCache = RegexCache()

    /// Anchored case-insensitive regex, compiled once per pattern.
    private static func compiled(_ pattern: String) -> NSRegularExpression? { regexCache.regex(pattern) }

    /// Digits shown for a non-zero value that would otherwise round to 0.
    static let tinyDigits = 8

    /// Settings with extra precision when a non-zero value would display as 0 (never at decimals 0).
    static func displaySettings(_ values: [Double], _ s: Settings) -> Settings {
        guard s.decimals > 0 else { return s }
        var st = s
        let half = 0.5 * pow(10, -Double(s.decimals))
        if values.contains(where: { $0.isFinite && $0 != 0 && abs($0) < half }) { st.decimals = max(s.decimals, tinyDigits) }
        return st
    }

    /// Display string: grouped, rounded to the user's decimals, but keeps precision for tiny non-zero values.
    static func fmt(_ v: Double, _ s: Settings) -> String {
        NumberFormat.display(v, settings: displaySettings([v], s))
    }

    /// Magnitudes of 1e15 and above, or too small to show at the displayed precision, print in scientific form.
    static func usesScientific(_ v: Double, _ s: Settings = Settings()) -> Bool {
        v.isFinite && v != 0 && (abs(v) >= 1e15 || abs(v) < pow(10, -Double(max(s.decimals, tinyDigits))) * 0.999999)
    }

    /// Mantissa with trailing zeros trimmed plus a signed exponent, e.g. 1.204e+24.
    /// Falls back to the shortest round-trip digits when rounding a finite value would overflow to infinity.
    static func scientific(_ v: Double, digits: Int = 9) -> String {
        let s = String(format: "%.\(digits)e", v)
        guard let e = s.firstIndex(of: "e") else { return s }
        var mantissa = String(s[..<e])
        if mantissa.contains(".") { while mantissa.hasSuffix("0") { mantissa.removeLast() }; if mantissa.hasSuffix(".") { mantissa.removeLast() } }
        let out = mantissa + s[e...]
        return v.isFinite && Double(out)?.isFinite == false ? "\(v)" : out
    }

    /// Scientific form with the user's decimal separator in the mantissa.
    static func scientific(_ v: Double, _ s: Settings, digits: Int = 9) -> String {
        let t = scientific(v, digits: digits)
        return s.decimalSeparator == "." ? t : t.replacingOccurrences(of: ".", with: String(s.decimalSeparator))
    }

    /// Display string that switches huge and tiny magnitudes to scientific form.
    static func show(_ v: Double, _ s: Settings) -> String { usesScientific(v, s) ? scientific(v, s) : fmt(v, s) }

    /// Raw copy string that never prints hundreds of digits; values below 0.1 keep ten significant digits.
    static func rawValue(_ v: Double, _ s: Settings) -> String {
        if usesScientific(v, s) { return scientific(v, digits: 15) }
        guard v != 0, abs(v) < 0.1 else { return NumberFormat.plain(v, decimals: max(10, s.decimals)) }
        let decimals = max(10, s.decimals, 9 - Int(floor(log10(abs(v)))))
        var text = String(format: "%.\(decimals)f", Double(String(format: "%.14e", v)) ?? v)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text
    }

    /// Plain number text with the user's decimal separator.
    static func plainLocal(_ v: Double, decimals: Int, _ s: Settings) -> String {
        let t = NumberFormat.plain(v, decimals: decimals)
        return s.decimalSeparator == "." ? t : t.replacingOccurrences(of: ".", with: String(s.decimalSeparator))
    }

    static func invalidInput(_ strings: Strings) -> AlfredItem { .error(tr(strings, "error_math_domain", "Invalid input")) }

    /// Unformatted number for the cmd (raw copy) action.
    static func raw(_ v: Double) -> String { NumberFormat.plain(v, decimals: 10) }

    /// Translation with an English fallback when the language pack lacks the key.
    static func tr(_ strings: Strings, _ key: String, _ fallback: String) -> String {
        let v = strings[key]
        return v == key ? fallback : v
    }

    static func divisionByZero(_ strings: Strings) -> AlfredItem {
        .error(tr(strings, "error_div_zero", "Cannot divide by zero"))
    }
}
