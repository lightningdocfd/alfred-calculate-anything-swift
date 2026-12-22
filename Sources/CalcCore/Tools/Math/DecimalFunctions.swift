import Foundation

/// Logarithm and exponential on about 37 significant digits.
enum DecimalFunctions {
    static let ln10 = Decimal(string: "2.3025850929940456840179914546843642076") ?? 0
    static let pi = Decimal(string: "3.1415926535897932384626433832795028842") ?? 0
    static let e = Decimal(string: "2.7182818284590452353602874713526624978") ?? 0
    private static let halfLogTwoPi = Decimal(string: "0.91893853320467274178032973640561763986") ?? 0

    private static let sixteenth = Decimal(string: "0.0625") ?? 0

    static func double(_ value: Decimal) -> Double { Double("\(value)") ?? 0 }

    /// The sum of numbers up to 10 in size, rounded to `places` decimals; Decimal's own `+` can drop digits when the exact sum does not fit.
    static func sum(_ lhs: Decimal, _ rhs: Decimal, places: Int = 37) -> Decimal {
        var (first, second) = (lhs, rhs), left = Decimal(), right = Decimal()
        NSDecimalRound(&left, &first, places, .plain)
        NSDecimalRound(&right, &second, places, .plain)
        return left + right
    }

    /// The quotient of a number up to 10 in size by one of at least 1, to 36 decimals; Decimal's own `/` can stop at 20 digits.
    static func quotient(_ lhs: Decimal, _ rhs: Decimal) -> Decimal {
        let rough = lhs / rhs, rest = sum(lhs, -(rough * rhs))
        if rest.isZero { return rough }
        // scaled up because dividing a tiny Decimal by a long one gives NaN
        let correction = Decimal(sign: rest.sign, exponent: 30, significand: rest.magnitude) / rhs
        return sum(rough, Decimal(sign: correction.sign, exponent: -30, significand: correction.magnitude))
    }

    /// e^x for x from 0 to about ln 10.
    static func exp(_ x: Decimal) -> Decimal {
        let small = x * sixteenth
        var term = Decimal(1), total = Decimal(1), count = 1
        while count < 40, abs(double(term)) > 1e-37 {
            term = quotient(term * small, Decimal(count))
            total = sum(total, term)
            count += 1
        }
        for _ in 0..<4 { total *= total }
        return total
    }

    /// ln m for m from 1 to 10: one third-order correction of the Double logarithm.
    static func ln(_ m: Decimal) -> Decimal {
        if m == 1 { return 0 }
        let guess = Decimal(string: String(format: "%.17f", max(log(double(m)), 0))) ?? 0
        let power = exp(guess)
        return sum(guess, 2 * sum(m, -power) / sum(m, power, places: 36))
    }

    static func floor(_ value: Decimal) -> Decimal {
        var source = value, whole = Decimal()
        NSDecimalRound(&whole, &source, 0, .down)
        return whole
    }

    /// ln(n!) by Stirling's series, for n of at least 1000 with logarithm `logN`.
    static func logFactorial(_ n: Decimal, logN: Decimal) -> Decimal {
        let inverse = 1 / n, square = inverse * inverse
        var series = Decimal(), power = inverse
        for divisor in [12, -360, 1260, -1680, 1188] where double(power) > 1e-45 {
            series += power / Decimal(divisor)
            power *= square
        }
        return (n + 1 / Decimal(2)) * logN - n + halfLogTwoPi + series
    }
}
