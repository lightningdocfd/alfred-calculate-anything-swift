import Foundation

/// A math operand: its Double, plus the exact decimal when known and the scaled form when the Double range cannot hold it.
struct MathValue {
    enum RangeError { case tooLarge, tooSmall }

    /// What the Double alone does not say; boxed so a value stays small on the recursive parser's stack.
    private final class Detail {
        /// The value of typed digits and of exact arithmetic on them.
        let exact: Decimal?
        /// Set when `double` is subnormal, 0 or infinite for a value that is not.
        let wide: WideNumber?
        /// Set when only the direction in which the value left the Double range is known.
        let failure: RangeError?
        /// The sign of a failed value: -1, 1, or 0 when unknown.
        let failureSign: Int
        /// True only for a failed value known to lie beyond the Double range, so it can serve as a modulus.
        let unbounded: Bool
        /// True for an underflowed percent of an in-range number, which a sum counts as 0.
        let vanishes: Bool

        init(exact: Decimal? = nil, wide: WideNumber? = nil, failure: RangeError? = nil, failureSign: Int = 0, vanishes: Bool = false, unbounded: Bool = false) {
            self.exact = exact
            self.wide = wide
            self.failure = failure
            self.failureSign = failureSign
            self.vanishes = vanishes
            self.unbounded = unbounded
        }
    }

    /// The nearest Double; 0 or infinity when the value is out of range.
    let double: Double
    private let detail: Detail?

    var exact: Decimal? { detail?.exact }
    var wide: WideNumber? { detail?.wide }
    private var failure: RangeError? { detail?.failure }
    private var unbounded: Bool { detail?.unbounded ?? false }

    /// A computed Double; whole numbers below 2^53 are exact.
    init(_ value: Double) {
        double = value
        if value.isInfinite {
            detail = Detail(failure: .tooLarge, failureSign: value < 0 ? -1 : 1)
        } else if value == value.rounded(), abs(value) < 9_007_199_254_740_992 {
            detail = Detail(exact: Decimal(Int(value)))
        } else { detail = nil }
    }

    init(exact value: Decimal) {
        self.init(typed: Double("\(value)") ?? 0, exact: value)
    }

    /// A typed number with the exact value of its digits, if they fit.
    init(typed value: Double, exact: Decimal?) {
        double = value
        detail = exact.map { Detail(exact: $0) }
    }

    init(wide value: WideNumber, vanishes: Bool = false) {
        double = value.double
        detail = double.isNormal ? MathValue(double).detail : Detail(wide: value, vanishes: vanishes)
    }

    init(failure: RangeError, sign: Int, unbounded: Bool = false) {
        double = failure == .tooSmall ? 0 : sign < 0 ? -.infinity : .infinity
        detail = Detail(failure: failure, failureSign: sign, unbounded: unbounded)
    }

    private init(double: Double, detail: Detail?) {
        self.double = double
        self.detail = detail
    }

    /// Why the value cannot be shown as a Double, or nil when it can.
    var rangeError: RangeError? {
        if let failure { return failure }
        guard wide != nil, double == 0 || double.isInfinite else { return nil }
        return double == 0 ? .tooSmall : .tooLarge
    }

    private var isZero: Bool { double == 0 && rangeError == nil }

    private var vanishes: Bool { detail?.vanishes ?? false }

    /// The value as a sum sees it.
    private var addend: MathValue { vanishes && rangeError == .tooSmall ? MathValue(0) : self }

    /// -1, 0 or 1; 0 also when the sign is not known.
    private var sign: Int {
        if failure != nil { return detail?.failureSign ?? 0 }
        let number = wide?.mantissa ?? double
        return number < 0 ? -1 : number > 0 ? 1 : 0
    }

    /// The scaled form of a non-zero value with no failure.
    private var scaled: WideNumber { wide ?? WideNumber(double) }

    var negated: MathValue {
        MathValue(double: -double, detail: detail.map { Detail(exact: $0.exact.map { -$0 }, wide: $0.wide?.negated, failure: $0.failure, failureSign: -$0.failureSign, vanishes: $0.vanishes, unbounded: $0.unbounded) })
    }

    /// A hundredth of the value; an in-range value whose hundredth underflows is 0 unless `extended`.
    func percent(extended: Bool = false) -> MathValue {
        if failure != nil || isZero { return self }
        if wide == nil, rangeError == nil, !extended || (double / 100).isNormal { return MathValue(double / 100) }
        return MathValue(wide: scaled / WideNumber(100), vanishes: rangeError == nil)
    }

    /// The sum; an out-of-range operand or result leaves only its direction.
    static func + (left: MathValue, right: MathValue) -> MathValue {
        let (lhs, rhs) = (left.addend, right.addend)
        if let total = scaledSum(lhs, rhs) { return total }
        // a term too close to 0 to hold leaves an ordinary one as it is
        if lhs.rangeError == .tooSmall, rhs.rangeError == nil, !rhs.isZero { return rhs }
        if rhs.rangeError == .tooSmall, lhs.rangeError == nil, !lhs.isZero { return lhs }
        if let first = lhs.rangeError ?? rhs.rangeError {
            let large = lhs.rangeError == .tooLarge || rhs.rangeError == .tooLarge
            return MathValue(failure: large ? .tooLarge : first, sign: sumSign(lhs, rhs))
        }
        if let left = lhs.exact, let right = rhs.exact, let sum = ExactDecimal.sum(left, right) { return MathValue(exact: sum) }
        if rhs.isZero { return lhs }
        if lhs.isZero { return rhs }
        let direct = lhs.double + rhs.double
        // an overflowing sum of in-range operands keeps its magnitude in scaled form
        if !direct.isFinite, let total = lhs.scaled + rhs.scaled { return MathValue(wide: total) }
        return MathValue(direct)
    }

    /// The sum on scaled digits when an operand is outside the normal range; nil when this does not apply or cancellation loses every digit of a huge term.
    private static func scaledSum(_ lhs: MathValue, _ rhs: MathValue) -> MathValue? {
        guard lhs.failure == nil, rhs.failure == nil, lhs.wide != nil || rhs.wide != nil, !lhs.isZero, !rhs.isZero,
              !(lhs.double + rhs.double).isNormal else { return nil }
        let huge = lhs.rangeError == .tooLarge || rhs.rangeError == .tooLarge
        guard let total = lhs.scaled + rhs.scaled else { return huge ? nil : MathValue(0) }
        let largest = max(lhs.scaled.log10Magnitude, rhs.scaled.log10Magnitude)
        if huge, total.log10Magnitude < largest - 12 { return nil }
        return MathValue(wide: total)
    }

    /// The sign of a sum with an out-of-range operand: that of the operand known to be larger.
    private static func sumSign(_ lhs: MathValue, _ rhs: MathValue) -> Int {
        if lhs.sign == rhs.sign || rhs.isZero { return lhs.sign }
        if lhs.isZero { return rhs.sign }
        if lhs.failure == nil, rhs.failure == nil {
            let (left, right) = (lhs.scaled.log10Magnitude, rhs.scaled.log10Magnitude)
            return left == right ? 0 : left > right ? lhs.sign : rhs.sign
        }
        let left = lhs.rangeError, right = rhs.rangeError
        if left == right { return 0 }
        return left == .tooLarge || right == .tooSmall ? lhs.sign : rhs.sign
    }

    /// True when this unbounded value times `factor` is still beyond the Double range.
    private func staysUnbounded(times factor: MathValue) -> Bool {
        unbounded && (factor.unbounded || (factor.failure == nil && factor.scaled.log10Magnitude >= 0))
    }

    static func * (lhs: MathValue, rhs: MathValue) -> MathValue {
        if lhs.isZero || rhs.isZero { return MathValue(0) }
        if let error = lhs.failure ?? rhs.failure {
            return MathValue(failure: error, sign: lhs.sign * rhs.sign, unbounded: lhs.staysUnbounded(times: rhs) || rhs.staysUnbounded(times: lhs))
        }
        if let left = lhs.exact, let right = rhs.exact, let product = ExactDecimal.product(left, right) { return MathValue(exact: product) }
        let direct = lhs.double * rhs.double
        if lhs.wide == nil, rhs.wide == nil, direct.isNormal { return MathValue(direct) }
        return MathValue(wide: lhs.scaled * rhs.scaled, vanishes: lhs.vanishes || rhs.vanishes)
    }

    static func / (lhs: MathValue, rhs: MathValue) throws -> MathValue {
        if rhs.isZero { throw MathTool.EvalError.divisionByZero }
        if lhs.isZero { return MathValue(0) }
        if let error = lhs.failure {
            let kept = lhs.unbounded && rhs.failure == nil && rhs.scaled.log10Magnitude <= 0
            return MathValue(failure: error, sign: lhs.sign * rhs.sign, unbounded: kept)
        }
        // dividing by a number too large to represent gives one too small, and the reverse
        if let error = rhs.failure { return MathValue(failure: error == .tooLarge ? .tooSmall : .tooLarge, sign: lhs.sign * rhs.sign) }
        if let left = lhs.exact, let right = rhs.exact, let quotient = ExactDecimal.quotient(left, right) { return MathValue(exact: quotient) }
        let direct = lhs.double / rhs.double
        if lhs.wide == nil, rhs.wide == nil, direct.isNormal { return MathValue(direct) }
        return MathValue(wide: lhs.scaled / rhs.scaled, vanishes: lhs.vanishes)
    }

    static func % (lhs: MathValue, rhs: MathValue) throws -> MathValue {
        if rhs.isZero { throw MathTool.EvalError.divisionByZero }
        if lhs.isZero { return lhs }
        // a modulus known to be past the Double range, or above a subnormal dividend, leaves the dividend as it is
        if rhs.wide != nil || rhs.unbounded, rhs.rangeError == .tooLarge, lhs.rangeError != .tooLarge { return lhs }
        if lhs.wide != nil, lhs.rangeError == nil, abs(lhs.double) < abs(rhs.double) { return lhs }
        if let error = lhs.rangeError ?? rhs.rangeError { return MathValue(failure: error, sign: lhs.sign) }
        if let left = lhs.exact, let right = rhs.exact, let rest = ExactDecimal.remainder(left, right) { return MathValue(exact: rest) }
        return MathValue(MathRemainder.remainder(lhs.double, rhs.double))
    }

    /// This value to the power `power`; NaN is a domain error and 0 to a negative power divides by zero.
    func raised(to power: MathValue) throws -> MathValue {
        if isZero, power.sign < 0 { throw MathTool.EvalError.divisionByZero }
        if let error = failure {
            // a non-zero tiny power is never whole
            if sign < 0, power.rangeError == .tooSmall || (power.rangeError == nil && !power.isWhole) { throw MathTool.EvalError.domain }
            if power.isZero { return MathValue(1) }
            // the size of a failed base is unknown, so its root cannot be computed
            if power.rangeError == .tooSmall { return MathValue(failure: error, sign: 0) }
            // a negative power turns too large into too small and the reverse
            let large = (error == .tooLarge) != (power.sign < 0)
            return MathValue(failure: large ? .tooLarge : .tooSmall, sign: 0)
        }
        if let error = power.rangeError { return try raised(toOutOfRange: power, error) }
        if let base = exact, let count = power.exact, let result = ExactDecimal.power(base, count) { return MathValue(exact: result) }
        if sign < 0, power.isWhole {
            let result = try negated.raised(to: power)
            return power.isOdd ? result.negated : result
        }
        if rangeError == nil, wide == nil {
            let direct = pow(double, power.double)
            if direct.isNaN { throw MathTool.EvalError.domain }
            if direct.isNormal || isZero { return MathValue(direct) }
        }
        let base = scaled
        if base.mantissa < 0 { throw MathTool.EvalError.domain }
        if let result = base.raised(to: power.double) { return MathValue(wide: result) }
        let large = power.double * base.log10Magnitude > 0
        let beyondDouble = power.double * base.log10Magnitude > 400
        return MathValue(failure: large ? .tooLarge : .tooSmall, sign: 1, unbounded: beyondDouble)
    }

    private var isWhole: Bool { exact.map(ExactDecimal.isWhole) ?? (double == double.rounded()) }
    private var isOdd: Bool { exact.map(ExactDecimal.isOdd) ?? (fmod(double, 2) != 0) }

    /// This value to an out-of-range power; a huge power of known sign says which way the result goes.
    private func raised(toOutOfRange power: MathValue, _ error: RangeError) throws -> MathValue {
        // a positive number to a power too close to 0 to hold rounds to 1
        if error == .tooSmall {
            if isZero { return self }
            if sign > 0 { return MathValue(typed: 1, exact: nil) }
            // a known non-zero tiny power is never whole, so a negative base has no real result
            if power.wide != nil { throw MathTool.EvalError.domain }
        }
        guard error == .tooLarge, power.sign != 0 else { return MathValue(failure: error, sign: 0) }
        if isZero || double == 1 { return self }
        let grows = (scaled.log10Magnitude > 0) == (power.sign > 0)
        return MathValue(failure: grows ? .tooLarge : .tooSmall, sign: 0, unbounded: grows && sign > 0)
    }

    /// The value after floor, ceil or round on its exact digits, if known.
    func rounded(by function: String) -> MathValue? {
        exact.flatMap { ExactDecimal.rounded($0, by: function) }.map { MathValue(exact: $0) }
    }

    /// The factorial of an out-of-range value: a domain error unless it is positive and huge.
    func outOfRangeFactorial() throws -> MathValue {
        guard rangeError == .tooLarge, sign >= 0 else { throw MathTool.EvalError.domain }
        return MathValue(failure: .tooLarge, sign: 1)
    }

    /// True for a value closer to 0 than a normal Double holds.
    var isTiny: Bool { rangeError == .tooSmall || (wide != nil && double.isSubnormal) }

    /// `key` applied to a value too close to 0 for its digits to matter beyond the first order.
    private func tinyResult(of key: String) throws -> MathValue {
        switch key {
        case "sin", "tan", "asin", "atan": return self
        case "cos", "exp": return MathValue(1)
        case "acos": return MathValue(Double.pi / 2)
        case "round": return MathValue(0)
        case "floor" where sign != 0: return MathValue(sign < 0 ? -1 : 0)
        case "ceil" where sign != 0: return MathValue(sign > 0 ? 1 : 0)
        case "abs": return sign < 0 ? negated : self
        default:
            guard let wide else { return self }
            if key == "sqrt" { return try raised(to: MathValue(0.5)) }
            return MathValue(key == "log" ? wide.log10Magnitude : wide.log10Magnitude * M_LN10)
        }
    }

    /// `key` applied to a value outside the normal Double range; where nothing can be computed the range error stays.
    func outOfRangeResult(of key: String) throws -> MathValue {
        let large = rangeError == .tooLarge
        if sign < 0, ["sqrt", "log", "ln"].contains(key) { throw MathTool.EvalError.domain }
        if large, ["asin", "acos"].contains(key) { throw MathTool.EvalError.domain }
        if isTiny { return try tinyResult(of: key) }
        if key == "exp", sign < 0 { return MathValue(failure: .tooSmall, sign: 1) }
        if key == "atan", sign != 0 { return MathValue(Double(sign) * Double.pi / 2) }
        if key == "abs" { return sign < 0 ? negated : self }
        guard let wide else { return failedResult(of: key) }
        switch key {
        case "sqrt": return try raised(to: MathValue(0.5))
        case "log": return MathValue(wide.log10Magnitude)
        case "ln": return MathValue(wide.log10Magnitude * M_LN10)
        case "floor", "ceil", "round": return self
        default: return failedResult(of: key)
        }
    }

    /// `key` applied to a failed value: only floor, ceil, round and a huge exp are still known to be beyond the Double range.
    private func failedResult(of key: String) -> MathValue {
        switch key {
        case "floor", "ceil", "round": return self
        case "exp" where sign > 0: return MathValue(failure: .tooLarge, sign: 1, unbounded: true)
        // a root keeps the sign but its size is unknown
        case "sqrt": return MathValue(failure: rangeError ?? .tooLarge, sign: sign)
        default: return MathValue(failure: rangeError ?? .tooLarge, sign: 0)
        }
    }

    /// e to the power `operand` when that leaves the normal Double range; a large argument must be an exact whole number to keep the result's digits.
    static func exponential(_ operand: MathValue) -> MathValue {
        let arg = operand.double
        // log10(e) in two parts, so the fraction of a large power of ten keeps its digits
        let high = 0.4342944819032518, low = 1.098319650216765e-17
        let magnitude = arg * high
        guard abs(magnitude) < 1e15, abs(arg) <= 1e6 || operand.isExactWhole else {
            return MathValue(failure: arg < 0 ? .tooSmall : .tooLarge, sign: 1, unbounded: arg > 0)
        }
        let whole = floor(magnitude)
        let fraction = magnitude - whole + (fma(arg, high, -magnitude) + arg * low)
        return MathValue(wide: WideNumber(pow(10, fraction), exponent: Int(whole)))
    }

    private var isExactWhole: Bool {
        guard double == double.rounded(), abs(double) < 9e15 else { return false }
        return exact == Decimal(Int(double))
    }
}
