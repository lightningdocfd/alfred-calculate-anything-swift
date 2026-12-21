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

        init(exact: Decimal? = nil, wide: WideNumber? = nil, failure: RangeError? = nil) {
            self.exact = exact
            self.wide = wide
            self.failure = failure
        }
    }

    /// The nearest Double; 0 or infinity when the value is out of range.
    let double: Double
    private let detail: Detail?

    var exact: Decimal? { detail?.exact }
    private var wide: WideNumber? { detail?.wide }
    private var failure: RangeError? { detail?.failure }

    /// A computed Double; whole numbers below 2^53 are exact.
    init(_ value: Double) {
        double = value
        if value.isInfinite {
            detail = Detail(failure: .tooLarge)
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

    init(wide value: WideNumber) {
        double = value.double
        detail = double.isNormal ? MathValue(double).detail : Detail(wide: value)
    }

    init(failure: RangeError) {
        double = failure == .tooLarge ? .infinity : 0
        detail = Detail(failure: failure)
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

    /// The scaled form of a non-zero value with no failure.
    private var scaled: WideNumber { wide ?? WideNumber(double) }

    var negated: MathValue {
        MathValue(double: -double, detail: detail.map { Detail(exact: $0.exact.map { -$0 }, wide: $0.wide?.negated, failure: $0.failure) })
    }

    /// A hundredth of the value; an in-range value whose hundredth underflows is 0 unless `extended`.
    func percent(extended: Bool = false) -> MathValue {
        if failure != nil || isZero { return self }
        if rangeError == nil, !extended || (double / 100).isNormal { return MathValue(double / 100) }
        return MathValue(wide: scaled / WideNumber(100))
    }

    /// The sum; an out-of-range operand or result leaves only its direction.
    static func + (lhs: MathValue, rhs: MathValue) -> MathValue {
        if let error = lhs.rangeError ?? rhs.rangeError { return MathValue(failure: error) }
        if let left = lhs.exact, let right = rhs.exact, let sum = ExactDecimal.sum(left, right) { return MathValue(exact: sum) }
        return MathValue(lhs.double + rhs.double)
    }

    static func * (lhs: MathValue, rhs: MathValue) -> MathValue {
        if lhs.isZero || rhs.isZero { return MathValue(0) }
        if let error = lhs.failure ?? rhs.failure { return MathValue(failure: error) }
        if let left = lhs.exact, let right = rhs.exact, let product = ExactDecimal.product(left, right) { return MathValue(exact: product) }
        let direct = lhs.double * rhs.double
        if lhs.wide == nil, rhs.wide == nil, direct.isNormal { return MathValue(direct) }
        return MathValue(wide: lhs.scaled * rhs.scaled)
    }

    static func / (lhs: MathValue, rhs: MathValue) throws -> MathValue {
        if rhs.isZero { throw MathTool.EvalError.divisionByZero }
        if lhs.isZero { return MathValue(0) }
        if let error = lhs.failure { return MathValue(failure: error) }
        // dividing by a number too large to represent gives one too small, and the reverse
        if let error = rhs.failure { return MathValue(failure: error == .tooLarge ? .tooSmall : .tooLarge) }
        if let left = lhs.exact, let right = rhs.exact, let quotient = ExactDecimal.quotient(left, right) { return MathValue(exact: quotient) }
        let direct = lhs.double / rhs.double
        if lhs.wide == nil, rhs.wide == nil, direct.isNormal { return MathValue(direct) }
        return MathValue(wide: lhs.scaled / rhs.scaled)
    }

    static func % (lhs: MathValue, rhs: MathValue) throws -> MathValue {
        if rhs.isZero { throw MathTool.EvalError.divisionByZero }
        if lhs.isZero { return lhs }
        if let error = lhs.rangeError ?? rhs.rangeError { return MathValue(failure: error) }
        if let left = lhs.exact, let right = rhs.exact, let rest = ExactDecimal.remainder(left, right) { return MathValue(exact: rest) }
        return MathValue(MathRemainder.remainder(lhs.double, rhs.double))
    }

    /// This value to the power `power`; NaN is a domain error and 0 to a negative power divides by zero.
    func raised(to power: MathValue) throws -> MathValue {
        if let error = failure ?? power.rangeError { return MathValue(failure: error) }
        if isZero, power.double < 0 { throw MathTool.EvalError.divisionByZero }
        if let base = exact, let count = power.exact, let result = ExactDecimal.power(base, count) { return MathValue(exact: result) }
        if rangeError == nil {
            let direct = pow(double, power.double)
            if direct.isNaN { throw MathTool.EvalError.domain }
            if direct.isNormal || isZero { return MathValue(direct) }
        }
        let base = scaled
        if base.mantissa < 0, power.double != power.double.rounded() { throw MathTool.EvalError.domain }
        if let result = base.raised(to: power.double) { return MathValue(wide: result) }
        return MathValue(failure: power.double * base.log10Magnitude > 0 ? .tooLarge : .tooSmall)
    }

    /// `key` applied to an out-of-range value: abs, sqrt, log and ln have a result, anything else keeps the range error.
    func outOfRangeResult(of key: String) throws -> MathValue {
        guard let wide else { return self }
        if wide.mantissa < 0, ["sqrt", "log", "ln"].contains(key) { throw MathTool.EvalError.domain }
        switch key {
        case "abs": return wide.mantissa < 0 ? negated : self
        case "sqrt": return try raised(to: MathValue(0.5))
        case "log": return MathValue(wide.log10Magnitude)
        case "ln": return MathValue(wide.log10Magnitude * M_LN10)
        default: return MathValue(failure: double == 0 ? .tooSmall : .tooLarge)
        }
    }
}
