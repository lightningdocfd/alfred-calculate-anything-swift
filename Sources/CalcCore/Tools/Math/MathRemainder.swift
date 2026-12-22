import Foundation

/// The `%` operator on Doubles, read as the numbers the user meant rather than their binary approximations.
enum MathRemainder {
    /// A positive number as significand · 2^shift · 10^power.
    private struct Exact {
        var significand: UInt64
        var shift = 0
        var power = 0
    }

    /// value % modulus on each operand's exact reading, so 0.3 % 0.1 is 0, 1e23 % 3 is 1 and 2^64 % 0.7 is 0.6.
    static func remainder(_ value: Double, _ modulus: Double) -> Double {
        if value == 0 || abs(value) < abs(modulus) { return value }
        if let exact = wideRemainder(value, modulus)?.double { return exact }
        // a modulus past 64 bits: Decimal on the shortest digits for a moderate quotient, else the float remainder
        let rem = value.truncatingRemainder(dividingBy: modulus)
        let limit = Decimal(sign: .plus, exponent: 27, significand: 1)
        guard let dividend = decimal15(abs(value)), let divisor = decimal15(abs(modulus)) else { return rem }
        guard dividend / divisor < limit else { return rem }
        var quotient = dividend / divisor, whole = Decimal()
        NSDecimalRound(&whole, &quotient, 0, .down)
        let result = NSDecimalNumber(decimal: dividend - divisor * whole).doubleValue
        return value < 0 ? -result : result
    }

    /// A whole number whose shortest digits run past 15 figures (a computed 2^64) is its exact binary value;
    /// anything else is its shortest decimal digits (a typed 1e23 is 10^23).
    private static func exactReading(_ number: Double) -> Exact? {
        if number == number.rounded(), longDigits(number) {
            if number < 18_446_744_073_709_551_616.0 { return Exact(significand: UInt64(number)) }
            return Exact(significand: number.significandBitPattern | (1 << 52), shift: Int(number.exponent) - 52)
        }
        return decimalDigits(number).map { Exact(significand: $0.0, power: $0.1) }
    }

    /// value % modulus with all its digits, or nil when the scaled modulus does not fit 64 bits.
    private static func wideRemainder(_ value: Double, _ modulus: Double) -> WideNumber? {
        exactRemainder(abs(value), abs(modulus)).map { value < 0 ? $0.negated : $0 }
    }

    /// dividend % divisor for positive operands, or nil when the scaled modulus does not fit 64 bits.
    private static func exactRemainder(_ dividend: Double, _ divisor: Double) -> WideNumber? {
        guard let top = exactReading(dividend), let bottom = exactReading(divisor) else { return nil }
        if top.shift > 0, bottom.shift > 0 { return WideNumber(computed: dividend.truncatingRemainder(dividingBy: divisor)) }
        guard bottom.shift == 0, bottom.significand > 0 else { return nil }
        // both sides over the smaller power of ten: (top · 10^k) mod (bottom · 10^j), scaled back by that power
        let low = min(top.power, bottom.power)
        var modulus = bottom.significand
        for _ in 0..<(bottom.power - low) {
            let (next, overflow) = modulus.multipliedReportingOverflow(by: 10)
            if overflow { return nil }
            modulus = next
        }
        func mulMod(_ lhs: UInt64, _ rhs: UInt64) -> UInt64 {
            let wide = lhs.multipliedFullWidth(by: rhs)
            return modulus.dividingFullWidth((high: wide.high, low: wide.low)).remainder
        }
        func powMod(_ base: UInt64, _ exponent: Int) -> UInt64 {
            var result: UInt64 = 1 % modulus, factor = base % modulus, rest = exponent
            while rest > 0 {
                if rest & 1 == 1 { result = mulMod(result, factor) }
                factor = mulMod(factor, factor)
                rest >>= 1
            }
            return result
        }
        let scaled = mulMod(mulMod(top.significand % modulus, powMod(2, top.shift)), powMod(10, top.power - low))
        return WideNumber(Decimal(scaled), exponent: low)
    }

    /// Positive finite `number` as significand and power of ten from its shortest digits ("1.5e-07" is (15, -8)).
    private static func decimalDigits(_ number: Double) -> (UInt64, Int)? {
        guard number.isFinite, number > 0 else { return nil }
        let text = "\(number)".lowercased()
        let parts = text.split(separator: "e")
        guard let mantissa = parts.first, parts.count <= 2 else { return nil }
        var power = parts.count == 2 ? Int(parts[1]) ?? 0 : 0
        var digits = mantissa
        if let dot = digits.firstIndex(of: ".") {
            power -= digits.distance(from: dot, to: digits.endIndex) - 1
            digits.remove(at: dot)
        }
        while digits.count > 1, digits.hasSuffix("0") { digits.removeLast(); power += 1 }
        guard let significand = UInt64(digits) else { return nil }
        return (significand, power)
    }

    /// True when the shortest digits of `number` have more than 15 significant figures, so they are not what was typed.
    private static func longDigits(_ number: Double) -> Bool {
        guard number != 0, let (significand, _) = decimalDigits(abs(number)) else { return false }
        return significand >= 1_000_000_000_000_000
    }

    /// `number` as the Decimal of its shortest digits, or nil outside Decimal's comfortable range.
    private static func decimal15(_ number: Double) -> Decimal? {
        guard number.isFinite, number >= 1e-100, number <= 1e100 else { return nil }
        return Decimal(string: "\(number)", locale: Locale(identifier: "en_US_POSIX"))
    }
}
