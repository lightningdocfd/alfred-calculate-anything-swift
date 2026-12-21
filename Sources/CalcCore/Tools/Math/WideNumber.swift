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

    /// The nearest Double: 0 or infinity when out of range.
    var double: Double { Double("\(mantissa)e\(exponent)") ?? (exponent > 0 ? (mantissa < 0 ? -.infinity : .infinity) : 0) }

    var log10Magnitude: Double { log10(abs(mantissa)) + Double(exponent) }

    var negated: WideNumber { WideNumber(-mantissa, exponent: exponent) }

    static func * (lhs: WideNumber, rhs: WideNumber) -> WideNumber {
        WideNumber(lhs.mantissa * rhs.mantissa, exponent: lhs.exponent + rhs.exponent)
    }

    static func / (lhs: WideNumber, rhs: WideNumber) -> WideNumber {
        WideNumber(lhs.mantissa / rhs.mantissa, exponent: lhs.exponent - rhs.exponent)
    }

    /// This number to the power `power`, or nil past 10^±1,000,000; a negative number needs a whole power.
    func raised(to power: Double) -> WideNumber? {
        guard abs(power * log10Magnitude) < 1e6 else { return nil }
        let whole = floor(power)
        guard abs(whole) < 1e15 else { return nil }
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
