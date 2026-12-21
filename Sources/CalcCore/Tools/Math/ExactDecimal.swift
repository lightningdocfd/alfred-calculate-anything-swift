import Foundation

/// Decimal arithmetic that returns nil whenever a Decimal (at least 38 significant digits) cannot hold the exact result.
enum ExactDecimal {
    private static let maxExponent = 60
    /// Just under 2^128, the largest significand a Decimal holds.
    private static let maxSignificand = 3.4e38

    /// The significand of `value` counted in units of 10^`low`.
    private static func units(_ value: Decimal, _ low: Int) -> Double {
        (Double("\(value.significand)") ?? .infinity) * pow(10, Double(value.exponent - low))
    }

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
        let low = min(lhs.exponent, rhs.exponent)
        return units(lhs, low) + units(rhs, low) < maxSignificand ? inRange(lhs + rhs) : nil
    }

    static func product(_ lhs: Decimal, _ rhs: Decimal) -> Decimal? {
        if lhs.isZero || rhs.isZero { return 0 }
        guard units(lhs, lhs.exponent) * units(rhs, rhs.exponent) < maxSignificand, abs(lhs.exponent + rhs.exponent) <= maxExponent else { return nil }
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
        guard units(lhs, low) + units(rhs, low) < maxSignificand else { return nil }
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

    static func isOdd(_ value: Decimal) -> Bool { remainder(value.magnitude, 2) == 1 }

    /// `value` after floor, ceil or round (half away from zero); nil for any other function name.
    static func rounded(_ value: Decimal, by function: String) -> Decimal? {
        var source = value.magnitude, whole = Decimal()
        let negative = value < 0
        switch function {
        case "floor": NSDecimalRound(&whole, &source, 0, negative ? .up : .down)
        case "ceil": NSDecimalRound(&whole, &source, 0, negative ? .down : .up)
        case "round": NSDecimalRound(&whole, &source, 0, .plain)
        default: return nil
        }
        return negative ? -whole : whole
    }

    /// True when 15 significant digits of the nearest Double lose typed digits of `value`; a difference past ten decimals that the Double itself shows is float noise.
    static func exceedsDouble(_ value: Decimal, _ nearest: Double) -> Bool {
        guard let short = Decimal(string: String(format: "%.14e", nearest)), short != value else { return false }
        return Decimal(string: "\(nearest)") != value || abs(short - value) >= Decimal(sign: .plus, exponent: -11, significand: 5)
    }

    static func isWhole(_ value: Decimal) -> Bool {
        var source = value, rounded = Decimal()
        NSDecimalRound(&rounded, &source, 0, .plain)
        return rounded == value
    }
}
