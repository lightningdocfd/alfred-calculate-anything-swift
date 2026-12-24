import Foundation

enum NumberFormat {
    /// Formats with thousands grouping and up to `decimals` fraction digits, trailing zeros trimmed.
    static func display(_ value: Double, settings: Settings) -> String {
        grouped(plain(value, decimals: settings.decimals), settings: settings)
    }

    /// An exact decimal formatted the same way.
    static func display(exact value: Decimal, settings: Settings) -> String {
        grouped(plain(exact: value, decimals: settings.decimals), settings: settings)
    }

    /// Unformatted exact decimal rounded half away from zero, "." decimal point.
    static func plain(exact value: Decimal, decimals: Int) -> String {
        var source = value, rounded = Decimal()
        NSDecimalRound(&rounded, &source, min(max(decimals, 0), 12), .plain)
        return String(describing: rounded)
    }

    /// Every digit of an exact decimal, "." decimal point.
    static func plain(exact value: Decimal) -> String {
        var text = String(describing: value)
        if text.contains(".") { while text.hasSuffix("0") { text.removeLast() }; if text.hasSuffix(".") { text.removeLast() } }
        return text
    }

    private static func grouped(_ s: String, settings: Settings) -> String {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        var int = String(parts[0]); let neg = int.hasPrefix("-"); if neg { int.removeFirst() }
        var out = ""
        for (i, ch) in int.reversed().enumerated() {
            let groupEnd = i == 3 || (i > 3 && (i - 3) % 2 == 0)
            if settings.numberGrouping == .indian ? groupEnd : (i > 0 && i % 3 == 0) { out.append(settings.thousandsSeparator) }
            out.append(ch)
        }
        out = String(out.reversed())
        if parts.count > 1 { out += String(settings.decimalSeparator) + parts[1] }
        return (neg ? "-" : "") + out
    }

    /// Unformatted number rounded half away from zero, trailing zeros trimmed, "." decimal point.
    static func plain(_ value: Double, decimals: Int) -> String {
        var d = min(max(decimals, 0), 12)
        // no decimal places finer than the rounding error (half the gap between adjacent Doubles) at this magnitude
        if value.isFinite, value != 0 { d = min(d, max(0, Int(floor(log10(2.0) - log10(value.ulp))))) }
        var s: String
        // 15 significant digits drop binary float noise such as -6995.039999999999; from 1e13 up only when that keeps the cents
        let snapped = value.isFinite ? (Double(String(format: "%.14e", value)) ?? value) : value
        let clean = abs(value) < 1e13 || abs(snapped - value) < 0.005 ? snapped : value
        if clean.isFinite, abs(clean) < 1e15, var src = Decimal(string: String(clean)) {
            var rounded = Decimal()
            NSDecimalRound(&rounded, &src, d, .plain)
            s = String(describing: rounded)
        } else {
            s = String(format: "%.\(d)f", clean)
        }
        if s.contains(".") { while s.hasSuffix("0") { s.removeLast() }; if s.hasSuffix(".") { s.removeLast() } }
        return s == "-0" ? "0" : s
    }

    /// Parses "1,234.56", "1.234,56", "1234.5" and "1,5": with both separators the last one is the decimal point; a lone one is a decimal point unless repeated or followed by exactly three digits where the setting says thousands (so with decimal_separator=",", 1.2345 is a decimal and only 1.234 reads as thousands). Malformed grouping returns nil.
    static func parse(_ text: String, settings: Settings) -> Double? {
        var t = text.trimmingCharacters(in: .whitespaces)
        t.removeAll { $0 == " " }
        var exponent = ""
        if t.utf8.contains(where: { $0 | 0x20 == UInt8(ascii: "e") }), let r = t.range(of: #"(?<=[0-9.,])[eE][-+]?[0-9]+$"#, options: .regularExpression) {
            exponent = "e" + t[r].dropFirst().replacingOccurrences(of: "+", with: "")
            t = String(t[..<r.lowerBound])
        }
        var sign = ""
        if let f = t.first, f == "-" || f == "+" { sign = f == "-" ? "-" : ""; t.removeFirst() }
        guard let digits = normalizedDigits(t, settings: settings) else { return nil }
        guard let v = Double(sign + digits + exponent), v.isFinite else { return nil }
        return v
    }

    /// The typed digits of an unsigned number without exponent as a Decimal, or nil when they do not fit one exactly.
    static func exactDecimal(_ text: String, settings: Settings) -> Decimal? {
        guard let digits = normalizedDigits(text, settings: settings) else { return nil }
        let places = digits.firstIndex(of: ".").map { digits.distance(from: $0, to: digits.endIndex) - 1 } ?? 0
        let significant = digits.filter { $0 != "." }.drop { $0 == "0" }
        guard significant.count <= 38, let whole = Decimal(string: significant.isEmpty ? "0" : String(significant), locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        return ExactDecimal.scaled(whole, power: -places)
    }

    /// Digits with "." as the only separator, or nil when the grouping is malformed.
    static func normalizedDigits(_ t: String, settings: Settings) -> String? {
        guard !t.isEmpty, t.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "." || $0 == ",") }) else { return nil }
        func isGrouped(_ parts: [Substring]) -> Bool {
            guard let first = parts.first, first.first != "0", parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }), let last = parts.last, parts.count > 1 else { return false }
            let western = (1...3).contains(first.count) && parts.dropFirst().allSatisfy { $0.count == 3 }
            // Indian grouping: 1-2 leading digits, then pairs, then a final group of three.
            let indian = parts.count > 2 && (1...2).contains(first.count) && last.count == 3 && parts.dropFirst().dropLast().allSatisfy { $0.count == 2 }
            return western || indian
        }
        let hasDot = t.contains("."), hasComma = t.contains(",")
        if !hasDot && !hasComma { return t }
        if let dot = t.lastIndex(of: "."), let comma = t.lastIndex(of: ",") {
            let dec: Character = dot > comma ? "." : ","
            let thou: Character = dec == "." ? "," : "."
            let halves = t.split(separator: dec, omittingEmptySubsequences: false)
            guard halves.count == 2, !halves[1].contains(thou), isGrouped(halves[0].split(separator: thou, omittingEmptySubsequences: false)) else { return nil }
            return halves[0].replacingOccurrences(of: String(thou), with: "") + "." + halves[1]
        }
        let sep: Character = hasDot ? "." : ","
        let parts = t.split(separator: sep, omittingEmptySubsequences: false)
        if parts.count > 2 { return isGrouped(parts) ? parts.joined() : nil }
        // under the default US layout a comma followed by 4+ digits is a malformed thousands group
        if parts[1].count > 3, sep == ",", settings.thousandsSeparator == "," { return nil }
        if parts[1].count == 3, sep == settings.thousandsSeparator, isGrouped(parts) { return parts.joined() }
        return parts[0] + "." + parts[1]
    }
}
