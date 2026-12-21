import Foundation

/// Decimal arithmetic that returns nil whenever 38 significant digits cannot hold the exact result.
enum ExactDecimal {
    private static let maxDigits = 38
    private static let maxExponent = 60

    private static func digits(_ value: Decimal) -> Int { value.isZero ? 0 : "\(value.significand)".count }

    private static func inRange(_ value: Decimal) -> Decimal? {
        !value.isNaN && abs(value.exponent) <= maxExponent ? value : nil
    }

    /// `value` · 10^`power`.
    static func scaled(_ value: Decimal, power: Int) -> Decimal? {
        if value.isZero { return value }
        guard abs(value.exponent + power) <= maxExponent else { return nil }
        return Decimal(sign: value.sign, exponent: power, significand: value.magnitude)
    }

    static func sum(_ lhs: Decimal, _ rhs: Decimal) -> Decimal? {
        if lhs.isZero { return rhs }
        if rhs.isZero { return lhs }
        let top = max(digits(lhs) + lhs.exponent, digits(rhs) + rhs.exponent) + 1
        return top - min(lhs.exponent, rhs.exponent) <= maxDigits ? inRange(lhs + rhs) : nil
    }

    static func product(_ lhs: Decimal, _ rhs: Decimal) -> Decimal? {
        if lhs.isZero || rhs.isZero { return 0 }
        guard digits(lhs) + digits(rhs) <= maxDigits, abs(lhs.exponent + rhs.exponent) <= maxExponent else { return nil }
        return inRange(lhs * rhs)
    }

    /// The quotient of two whole numbers when it terminates.
    static func quotient(_ lhs: Decimal, _ rhs: Decimal) -> Decimal? {
        guard !rhs.isZero, isWhole(lhs), isWhole(rhs) else { return nil }
        guard let result = inRange(lhs / rhs), product(result, rhs) == lhs else { return nil }
        return result
    }

    /// `base` to a whole power, by repeated multiplication.
    static func power(_ base: Decimal, _ exponent: Decimal) -> Decimal? {
        guard isWhole(base), isWhole(exponent), exponent >= 0, exponent <= 127, let count = Int("\(exponent)") else { return nil }
        var result = Decimal(1)
        for _ in 0..<count {
            guard let next = product(result, base) else { return nil }
            result = next
        }
        return result
    }

    /// The remainder with the sign of `lhs`.
    static func remainder(_ lhs: Decimal, _ rhs: Decimal) -> Decimal? {
        guard !rhs.isZero else { return nil }
        if lhs.magnitude < rhs.magnitude { return lhs }
        // both sides as whole numbers over the smaller power of ten
        let low = min(lhs.exponent, rhs.exponent)
        guard digits(lhs) + lhs.exponent - low <= maxDigits, digits(rhs) + rhs.exponent - low <= maxDigits else { return nil }
        let dividend = Decimal(sign: .plus, exponent: -low, significand: lhs.magnitude)
        let divisor = Decimal(sign: .plus, exponent: -low, significand: rhs.magnitude)
        var quotient = dividend / divisor, whole = Decimal()
        NSDecimalRound(&whole, &quotient, 0, .down)
        var rest = dividend - whole * divisor
        // the 38-digit quotient may round up across a whole number
        if rest < 0 { rest += divisor }
        guard rest >= 0, rest < divisor else { return nil }
        return rest.isZero ? 0 : Decimal(sign: lhs.sign, exponent: low, significand: rest)
    }

    private static func isWhole(_ value: Decimal) -> Bool {
        var source = value, rounded = Decimal()
        NSDecimalRound(&rounded, &source, 0, .plain)
        return rounded == value
    }
}
