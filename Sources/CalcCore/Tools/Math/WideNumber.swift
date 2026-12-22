import Foundation

/// (mantissa ± radius) · 10^exponent: about 37 digits with a bound on their rounding error, for magnitudes a Double cannot hold.
struct WideNumber {
    /// From 1 up to 10 in size, or 0 for a value that cannot be told from 0.
    let mantissa: Decimal
    let exponent: Int
    /// The largest error of `mantissa`; 0 for an exact number.
    let radius: Double

    /// The rounding error of one Decimal operation on a mantissa.
    private static let unit = 1e-36
    /// The largest size of a base-ten logarithm whose power is computed.
    private static let maxLogarithm = 1e15

    /// `value` · 10^`exponent`, scaled to a mantissa from 1 to 10.
    init(_ value: Decimal, exponent: Int = 0, radius: Double = 0) {
        let size = abs(DecimalFunctions.double(value))
        if size <= radius || value.isZero {
            // the error is kept near 1 so that adding this number does not coarsen the other one
            let error = size + radius
            let shift = error.isNormal ? Int(log10(error).rounded(.down)) : 0
            mantissa = 0
            self.exponent = exponent + shift
            self.radius = error * pow(10, -Double(shift))
            return
        }
        let shift = value.exponent + "\(value.significand)".count - 1
        mantissa = shift == 0 ? value : Decimal(sign: value.sign, exponent: value.exponent - shift, significand: Decimal(sign: .plus, exponent: 0, significand: value.significand))
        self.exponent = exponent + shift
        self.radius = shift == 0 || radius == 0 ? radius : max(radius * pow(10, -Double(shift)), Self.unit)
    }

    /// A whole number, exact up to 126 bits and otherwise with about 30 digits.
    init(_ value: BigInt) {
        let (top, shift) = value.leading
        let head = WideNumber(top, radius: shift == 0 ? 0 : 1)
        self = shift == 0 ? head : head * (WideNumber(2).raised(to: WideNumber(Decimal(shift))) ?? WideNumber(0, radius: 1))
    }

    /// A computed Double: its shortest digits, off by up to one unit in the last place.
    init(computed value: Double) {
        let parts = "\(value)".lowercased().split(separator: "e")
        let digits = Decimal(string: String(parts[0])) ?? 0
        self.init(digits, exponent: parts.count == 2 ? Int(parts[1]) ?? 0 : 0, radius: abs(DecimalFunctions.double(digits)) * 2.3e-16)
    }

    /// Typed digits ("." as the decimal point, at least one of them not 0) · 10^`exponent`.
    init(digits: String, exponent: Int) {
        let point = digits.firstIndex(of: ".") ?? digits.endIndex
        let whole = digits.distance(from: digits.startIndex, to: point)
        let all = digits.filter { $0 != "." }, significant = all.drop { $0 == "0" }
        let kept = significant.prefix(38), dropped = significant.dropFirst(38).contains { $0 != "0" }
        self.init(Decimal(string: "\(kept.prefix(1)).\(kept.count > 1 ? kept.dropFirst() : "0")") ?? 1, exponent: exponent + whole - 1 - (all.count - significant.count), radius: dropped ? Self.unit : 0)
    }

    var isExact: Bool { radius == 0 }
    /// True when more digits are known than a Double holds.
    var isPrecise: Bool { relativeError < 1e-17 }
    /// True when the number cannot be told from 0.
    var isNearZero: Bool { mantissa.isZero }
    var sign: Int { mantissa.isZero ? 0 : mantissa < 0 ? -1 : 1 }
    /// The mantissa's possible error as a fraction of it.
    var relativeError: Double { isNearZero ? .infinity : radius / size }
    private var size: Double { abs(DecimalFunctions.double(mantissa)) }

    /// The nearest Double: 0 or infinity when out of range.
    var double: Double {
        if isNearZero || exponent < -400 { return 0 }
        if exponent > 400 { return mantissa < 0 ? -.infinity : .infinity }
        return Double("\(mantissa)e\(exponent)") ?? (exponent > 0 ? (mantissa < 0 ? -.infinity : .infinity) : 0)
    }

    /// The possible error as a Double.
    var absoluteError: Double { radius == 0 ? 0 : radius * pow(10, Double(exponent)) }

    /// The approximate base-ten logarithm of the size of a non-zero number.
    var log10Magnitude: Double { log10(size) + Double(exponent) }

    var negated: WideNumber { WideNumber(-mantissa, exponent: exponent, radius: radius) }

    /// The value as a plain Decimal with its error; nil from 10^37 on.
    private var plain: (value: Decimal, error: Double)? {
        if isNearZero { return exponent > 300 ? nil : (0, absoluteError) }
        if exponent >= 37 { return nil }
        if exponent < -60 { return (0, Self.unit) }
        return (Decimal(sign: mantissa.sign, exponent: exponent, significand: mantissa.magnitude), radius * pow(10, Double(exponent)))
    }

    /// The exact value when it is one that a Decimal holds.
    var exactDecimal: Decimal? { isExact ? ExactDecimal.scaled(mantissa, power: exponent) : nil }

    /// True when this number is certainly smaller in size than `other`.
    func isSmaller(than other: WideNumber) -> Bool {
        (size + radius) * pow(10, Double(exponent - other.exponent)) < other.size - other.radius
    }

    /// True when this non-zero term is far below the last digit of the sum `total`.
    func isLost(in total: WideNumber) -> Bool {
        !isNearZero && !total.isNearZero && exponent < total.exponent - 33
    }

    static func + (lhs: WideNumber, rhs: WideNumber) -> WideNumber {
        if lhs.isNearZero, lhs.isExact { return rhs }
        if rhs.isNearZero, rhs.isExact { return lhs }
        let (big, small) = lhs.exponent >= rhs.exponent ? (lhs, rhs) : (rhs, lhs)
        let gap = small.exponent - big.exponent
        // a term below the last digit only widens the error
        if gap < -45 { return WideNumber(big.mantissa, exponent: big.exponent, radius: big.radius + max(small.radius * pow(10, Double(gap)), unit)) }
        let shifted = Decimal(sign: small.mantissa.sign, exponent: gap, significand: small.mantissa.magnitude)
        let radius = big.radius + small.radius * pow(10, Double(gap))
        if let exact = ExactDecimal.sum(big.mantissa, shifted) { return WideNumber(exact, exponent: big.exponent, radius: radius) }
        return WideNumber(DecimalFunctions.sum(big.mantissa, shifted), exponent: big.exponent, radius: radius + unit * 10)
    }

    static func * (lhs: WideNumber, rhs: WideNumber) -> WideNumber {
        let radius = lhs.size * rhs.radius + rhs.size * lhs.radius + lhs.radius * rhs.radius
        let exponent = lhs.exponent + rhs.exponent
        if let exact = ExactDecimal.product(lhs.mantissa, rhs.mantissa) { return WideNumber(exact, exponent: exponent, radius: radius) }
        return WideNumber(lhs.mantissa * rhs.mantissa, exponent: exponent, radius: radius + unit * 10)
    }

    /// The quotient by a number that is not near 0.
    static func / (lhs: WideNumber, rhs: WideNumber) -> WideNumber {
        let quotient = DecimalFunctions.quotient(lhs.mantissa, rhs.mantissa.magnitude) * (rhs.sign < 0 ? -1 : 1), size = abs(DecimalFunctions.double(quotient))
        let isExact = ExactDecimal.product(quotient, rhs.mantissa) == lhs.mantissa
        let radius = (lhs.radius + size * rhs.radius) / (rhs.size - rhs.radius)
        return WideNumber(quotient, exponent: lhs.exponent - rhs.exponent, radius: isExact ? radius : radius + unit)
    }

    /// The remainder with the sign of this number, or nil when its digits are lost.
    func remainder(_ divisor: WideNumber) -> WideNumber? {
        if isSmaller(than: divisor) { return self }
        guard !divisor.isNearZero, let (quotient, error) = (self / divisor).plain, error < 0.1 else { return nil }
        // a quotient that may be whole is taken as whole
        let size = quotient.magnitude, nearest = DecimalFunctions.floor(size + 1 / Decimal(2))
        let whole = DecimalFunctions.double((size - nearest).magnitude) <= error ? nearest : DecimalFunctions.floor(size)
        let signed = (sign < 0) == (divisor.sign < 0) ? -whole : whole
        let rest = self + divisor * WideNumber(signed)
        return rest.radius * pow(10, Double(rest.exponent - divisor.exponent)) < divisor.size * 0.1 ? rest : nil
    }

    /// The base-ten logarithm of a positive number.
    var logarithm: WideNumber {
        let value = DecimalFunctions.sum(DecimalFunctions.quotient(DecimalFunctions.ln(mantissa), DecimalFunctions.ln10), Decimal(exponent), places: 37 - "\(abs(exponent))".count)
        if mantissa == 1, isExact { return WideNumber(Decimal(exponent)) }
        let error = -log1p(-relativeError) / M_LN10
        return WideNumber(value, radius: error + Self.unit * (10 + abs(Double(exponent))))
    }

    /// 10 to the power `power`, or nil when that is too large to compute or its digits are lost.
    static func powerOfTen(_ power: WideNumber) -> WideNumber? {
        guard power.isNearZero || power.log10Magnitude < log10(maxLogarithm), let (value, error) = power.plain, error < 0.1 else { return nil }
        var whole = DecimalFunctions.floor(value)
        if whole > value { whole -= 1 }
        guard let exponent = Int("\(whole)") else { return nil }
        if value == whole, error == 0 { return WideNumber(1, exponent: exponent) }
        let mantissa = DecimalFunctions.exp(DecimalFunctions.sum(value, -whole, places: 37 - "\(abs(exponent))".count) * DecimalFunctions.ln10)
        let relative = expm1(error * M_LN10) + unit * (100 + abs(Double(exponent)))
        return WideNumber(mantissa, exponent: exponent, radius: 10 * relative)
    }

    /// e to the power `power`, or nil when that is too large to compute or its digits are lost.
    static func exponential(_ power: WideNumber) -> WideNumber? {
        powerOfTen(power * WideNumber(1 / DecimalFunctions.ln10, radius: unit))
    }

    /// This positive number to the power `power`, or nil when that is too large to compute or its digits are lost.
    func raised(to power: WideNumber) -> WideNumber? {
        let target = logarithm * power
        guard target.isNearZero || target.log10Magnitude < log10(Self.maxLogarithm) else { return nil }
        guard let (value, error) = power.plain, value.magnitude < Decimal(Self.maxLogarithm) else { return Self.powerOfTen(target) }
        let whole = DecimalFunctions.floor(value.magnitude)
        guard var rest = Int("\(whole)"), Double(rest) * relativeError < 0.1 else { return nil }
        var result = WideNumber(1), factor = self
        while rest > 0 {
            if rest & 1 == 1 { result = result * factor }
            rest >>= 1
            if rest > 0 { factor = factor * factor }
        }
        if value < 0 { result = WideNumber(1) / result }
        let fraction = value.magnitude - whole
        if fraction.isZero, error == 0 { return result }
        return Self.powerOfTen(logarithm * WideNumber(value < 0 ? -fraction : fraction, radius: error)).map { result * $0 }
    }

    /// The factorials computed so far; the lock makes it safe to share between threads.
    private final class FactorialTable: @unchecked Sendable {
        private let lock = NSLock()
        private var table = [WideNumber(1), WideNumber(1)]

        func value(_ n: Int) -> WideNumber {
            lock.lock(); defer { lock.unlock() }
            while table.count <= n { table.append(table[table.count - 1] * WideNumber(Decimal(table.count))) }
            return table[n]
        }
    }
    private static let factorials = FactorialTable()

    /// n! for a whole n of at least 0, or nil when it is too large to compute.
    static func factorial(_ n: Double) -> WideNumber? {
        if n < 1000 { return factorials.value(max(Int(n), 1)) }
        guard n <= 1e13 else { return nil }
        let count = Decimal(Int(n)), number = WideNumber(count)
        let logN = DecimalFunctions.ln(number.mantissa) + Decimal(number.exponent) * DecimalFunctions.ln10
        let value = DecimalFunctions.logFactorial(count, logN: logN)
        return exponential(WideNumber(value, radius: 1e-33 * DecimalFunctions.double(value)))
    }

    /// Scientific form with trailing zeros trimmed, e.g. 1.5e-320.
    func scientific(digits: Int) -> String {
        let parts = String(format: "%.\(digits)e", DecimalFunctions.double(mantissa)).split(separator: "e")
        var text = String(parts[0])
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        let power = exponent + (Int(parts[1]) ?? 0)
        return "\(text)e\(power < 0 ? "" : "+")\(power)"
    }
}
