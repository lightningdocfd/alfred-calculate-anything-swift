import Foundation

/// A non-zero number as mantissa · 10^exponent with a mantissa of about 1 to 10, for magnitudes outside the Double range.
struct WideNumber {
    let mantissa: Double
    let exponent: Int

    /// `value` · 10^`exponent` for a finite non-zero `value`, shifted on its shortest decimal digits.
    init(_ value: Double, exponent: Int = 0) {
        let parts = "\(value)".lowercased().split(separator: "e")
        let own = parts.count == 2 ? Int(parts[1]) ?? 0 : 0
        let shift = Int(floor(log10(abs(value))))
        mantissa = Double("\(parts[0])e\(own - shift)") ?? value
        self.exponent = exponent + shift
    }

    /// Typed digits ("." as the decimal point, at least one of them not 0) · 10^`exponent`.
    init(digits: String, exponent: Int) {
        let point = digits.firstIndex(of: ".") ?? digits.endIndex
        let whole = digits.distance(from: digits.startIndex, to: point)
        let all = digits.filter { $0 != "." }, significant = all.drop { $0 == "0" }
        mantissa = Double("\(significant.prefix(1)).\(significant.dropFirst())0") ?? 1
        self.exponent = exponent + whole - 1 - (all.count - significant.count)
    }

    /// The nearest Double: 0 or infinity when out of range.
    var double: Double { Double("\(mantissa)e\(exponent)") ?? (exponent > 0 ? (mantissa < 0 ? -.infinity : .infinity) : 0) }

    var log10Magnitude: Double { log10(abs(mantissa)) + Double(exponent) }

    var negated: WideNumber { WideNumber(-mantissa, exponent: exponent) }

    /// The sum, or nil when it is 0.
    static func + (lhs: WideNumber, rhs: WideNumber) -> WideNumber? {
        let (big, small) = lhs.exponent >= rhs.exponent ? (lhs, rhs) : (rhs, lhs)
        let total = big.mantissa + small.mantissa * pow(10, Double(small.exponent - big.exponent))
        return total == 0 ? nil : WideNumber(total, exponent: big.exponent)
    }

    /// Scientific form with trailing zeros trimmed, e.g. 1.5e-320.
    func scientific(digits: Int) -> String {
        let parts = String(format: "%.\(digits)e", mantissa).split(separator: "e")
        var text = String(parts[0])
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        let power = exponent + (Int(parts[1]) ?? 0)
        return "\(text)e\(power < 0 ? "" : "+")\(power)"
    }

    static func * (lhs: WideNumber, rhs: WideNumber) -> WideNumber {
        WideNumber(lhs.mantissa * rhs.mantissa, exponent: lhs.exponent + rhs.exponent)
    }

    static func / (lhs: WideNumber, rhs: WideNumber) -> WideNumber {
        WideNumber(lhs.mantissa / rhs.mantissa, exponent: lhs.exponent - rhs.exponent)
    }

    /// This positive number to the power `power`, or nil when the exponent or the accumulated rounding grows too large.
    func raised(to power: Double) -> WideNumber? {
        guard abs(power * log10Magnitude) < 1e15 else { return nil }
        let whole = floor(power)
        // past 1e6 only an exact power of ten with a whole exponent keeps its digits
        guard abs(whole) <= 1e6 || (mantissa == 1 && power == whole && abs(whole) < 1e15) else { return nil }
        var result = WideNumber(1), factor = self, rest = Int(abs(whole))
        while rest > 0 {
            if rest & 1 == 1 { result = result * factor }
            rest >>= 1
            if rest > 0 { factor = factor * factor }
        }
        if whole < 0 { result = WideNumber(1) / result }
        guard power != whole else { return result }
        let logarithm = (power - whole) * log10Magnitude
        return result * WideNumber(pow(10, logarithm - floor(logarithm)), exponent: Int(floor(logarithm)))
    }
}
