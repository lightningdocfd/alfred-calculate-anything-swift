import Foundation

/// A math operand: its Double, plus the exact decimal when known and a wide number that bounds its rounding error.
///
/// Arithmetic inside the normal Double range uses the Double. A step that leaves that range, or a sum that drops a whole
/// term, makes the value `tracked`: later steps use the wide number, and a result is shown only if its error is below the last digit shown.
struct MathValue: Sendable {
    enum RangeError { case tooLarge, tooSmall }

    /// A value too large, too small or too uncertain to compute.
    private struct Failure: Sendable {
        let error: RangeError
        /// -1, 1, or 0 when unknown.
        let sign: Int
        /// The base-ten logarithm is known to be at least this far from 0 in the direction of `error`; nil when nothing is known.
        let bound: Double?
    }

    /// What the Double alone does not say; boxed so a value stays small on the recursive parser's stack.
    private final class Detail: Sendable {
        /// The value of typed digits and of exact arithmetic on them.
        let exact: Decimal?
        /// The value of a whole number made of whole numbers that a Decimal cannot hold.
        let whole: BigInt?
        /// The value with its error bound.
        let number: WideNumber?
        let tracked: Bool
        let failure: Failure?
        /// True for an underflowed percent of an in-range number, which a sum counts as 0.
        let vanishes: Bool
        /// True for a value near 0 whose size is not known, which on its own is not shown as 0.
        let unsized: Bool

        init(exact: Decimal? = nil, whole: BigInt? = nil, number: WideNumber? = nil, tracked: Bool = false, failure: Failure? = nil, vanishes: Bool = false, unsized: Bool = false) {
            self.exact = exact
            self.whole = whole
            self.number = number
            self.tracked = tracked
            self.failure = failure
            self.vanishes = vanishes
            self.unsized = unsized
        }
    }

    /// The nearest Double; 0 or infinity when the value is out of range.
    let double: Double
    private let detail: Detail?

    /// The size a bound must have to put a value beyond the Double range.
    private static let doubleLimit = 400.0
    /// Stands for a logarithm too large for a Double.
    private static let endless = 1e300
    /// Rounding of ordinary numbers leaves 0 to ten decimals; a larger error is a value that is not known.
    private static let noise = 5e-11

    var exact: Decimal? { detail?.exact }
    /// The exact whole number, when every operand on the way was one.
    private var whole: BigInt? { detail?.whole ?? exact.flatMap { BigInt(decimal: $0) } }
    private var isLongWhole: Bool { detail?.whole != nil }
    /// The value with its error bound when a step has left the Double range.
    var wide: WideNumber? { isTracked ? detail?.number : nil }
    /// True when a step has left the normal Double range, so the Double alone does not say how reliable its digits are.
    var isTracked: Bool { detail?.tracked ?? false }
    private var failure: Failure? { detail?.failure }
    private var vanishes: Bool { detail?.vanishes ?? false }
    private var isUnsized: Bool { detail?.unsized ?? false }

    /// A computed Double; whole numbers below 2^53 are exact.
    init(_ value: Double) { self.init(value, number: nil) }

    /// A computed Double with a wide number for the same result, whose digits win when the Double has lost more than its last place.
    init(_ result: Double, number: WideNumber?) {
        // cancellation leaves the Double further from the wide number than that number's own error
        let precise = number.flatMap { wide -> WideNumber? in
            let nearest = wide.double, gap = abs(nearest - result)
            return nearest.isNormal && wide.relativeError < 1e-9 && gap > 8 * wide.absoluteError && gap > 2e-15 * abs(nearest) ? wide : nil
        }
        let value = precise?.double ?? result
        double = value
        if value.isInfinite {
            detail = Detail(failure: Failure(error: .tooLarge, sign: value < 0 ? -1 : 1, bound: nil))
        } else if value == value.rounded(), abs(value) < 9_007_199_254_740_992,
                  Self.isWhole(value, number) {
            detail = Detail(exact: Decimal(Int(value)))
        } else { detail = number.map { Detail(number: $0) } }
    }

    /// True unless `number` shows that the whole Double `value` is only the nearest one to a number with decimals.
    private static func isWhole(_ value: Double, _ number: WideNumber?) -> Bool {
        number.map { ($0 + WideNumber(-Decimal(Int(value)))).isNearZero } ?? true
    }

    init(exact value: Decimal) {
        self.init(typed: Double("\(value)") ?? 0, exact: value)
    }

    /// A typed number with the exact value of its digits, if they fit, else their wide form.
    init(typed value: Double, exact: Decimal?, whole: BigInt? = nil, number: WideNumber? = nil) {
        double = value
        detail = exact == nil && number == nil ? nil : Detail(exact: exact, whole: exact == nil ? whole : nil, number: number)
    }

    /// An exact whole number with an estimate of it; `tracked` when a step on the way left the Double range or dropped a term.
    private init(whole value: BigInt, near estimate: WideNumber?, tracked: Bool = false) {
        if let exact = value.decimal { self.init(exact: exact); return }
        let number = estimate.flatMap { $0.relativeError < 1e-28 ? $0 : nil } ?? WideNumber(value)
        self.init(double: number.double, detail: Detail(whole: value, number: number, tracked: tracked || !number.double.isFinite))
    }

    /// A typed whole number of any length.
    init(whole value: BigInt) { self.init(whole: value, near: nil) }

    /// The result of a step outside the normal Double range.
    init(wide value: WideNumber, whole: BigInt? = nil, vanishes: Bool = false, unsized: Bool = false) {
        let nearest = value.double
        if value.isNearZero, value.isExact {
            self.init(0)
        } else if nearest.isNormal, let exact = value.exactDecimal {
            self.init(exact: exact)
        } else {
            self.init(double: nearest, detail: Detail(whole: whole, number: value, tracked: true, vanishes: vanishes && !nearest.isNormal, unsized: unsized && value.isNearZero))
        }
    }

    /// A value that cannot be computed; `bound` is a lower limit for how far its base-ten logarithm lies from 0.
    init(failure error: RangeError, sign: Int, bound: Double? = nil) {
        double = error == .tooSmall ? 0 : sign < 0 ? -.infinity : .infinity
        detail = Detail(failure: Failure(error: error, sign: sign, bound: bound.flatMap { $0 > Self.doubleLimit ? min($0, Self.endless) : nil }))
    }

    private init(double: Double, detail: Detail?) {
        self.double = double
        self.detail = detail
    }

    static let pi = MathValue(typed: Double.pi, exact: nil, number: WideNumber(DecimalFunctions.pi, radius: 1e-36))
    static let e = MathValue(typed: M_E, exact: nil, number: WideNumber(DecimalFunctions.e, radius: 1e-36))

    /// Why the value cannot be shown as a Double, or nil when it can.
    var rangeError: RangeError? {
        if let failure { return failure.error }
        guard let wide, !wide.isNearZero, double == 0 || double.isInfinite else { return nil }
        return double == 0 ? .tooSmall : .tooLarge
    }

    /// The range error of a value whose possible error, as a fraction of it, is above `tolerance`; Double rounding noise is allowed.
    func lostDigits(tolerance: Double) -> RangeError? {
        guard let wide else { return nil }
        // an error far below rounding means a tiny value of unknown size
        if isUnsized { return .tooSmall }
        if wide.isNearZero { return (1e-60...Self.noise).contains(wide.absoluteError) ? nil : wide.absoluteError >= 1 ? .tooLarge : .tooSmall }
        guard wide.relativeError > max(1e-15, tolerance) else { return nil }
        return abs(double) >= 1 ? .tooLarge : .tooSmall
    }

    /// The Double rounded to the digits its error leaves reliable.
    var reliable: Double {
        guard let wide, !wide.isNearZero, wide.relativeError > 1e-15 else { return double }
        return Double(String(format: "%.\(max(Int(-log10(wide.relativeError * 2)) - 1, 0))e", double)) ?? double
    }

    /// The value with its error bound, or nil when it could not be computed.
    var wideForm: WideNumber? { failure == nil ? number : nil }

    /// True only for a value known to be 0.
    private var isZero: Bool { double == 0 && !isTracked && failure == nil }

    /// The value as a sum sees it.
    private var addend: MathValue { vanishes && rangeError == .tooSmall ? MathValue(0) : self }

    /// -1, 0 or 1; 0 also when the sign is not known.
    private var sign: Int {
        if let failure { return failure.sign }
        return wide?.sign ?? (double < 0 ? -1 : double > 0 ? 1 : 0)
    }

    /// The wide form of a value with no failure.
    private var number: WideNumber { exact.map { WideNumber($0) } ?? detail?.number ?? WideNumber(computed: double) }

    var negated: MathValue {
        MathValue(double: -double, detail: detail.map { detail in
            Detail(exact: detail.exact.map { -$0 }, whole: detail.whole?.negated, number: detail.number?.negated, tracked: detail.tracked,
                   failure: detail.failure.map { Failure(error: $0.error, sign: -$0.sign, bound: $0.bound) }, vanishes: detail.vanishes, unsized: detail.unsized)
        })
    }

    /// A hundredth of the value; an in-range value whose hundredth underflows is 0 unless `extended`.
    func percent(extended: Bool = false) -> MathValue {
        if isZero { return self }
        if failure != nil { return self * MathValue(exact: 1 / Decimal(100)) }
        let hundredth = number / WideNumber(Decimal(100))
        if !isTracked, !extended || (double / 100).isNormal { return MathValue(double / 100, number: hundredth) }
        return MathValue(wide: hundredth, vanishes: rangeError == nil)
    }

    static func + (left: MathValue, right: MathValue) -> MathValue {
        let (lhs, rhs) = (left.addend, right.addend)
        if lhs.failure != nil || rhs.failure != nil { return failedSum(lhs, rhs) }
        if let left = lhs.exact, let right = rhs.exact, let sum = ExactDecimal.sum(left, right) { return MathValue(exact: sum) }
        if rhs.isZero { return lhs }
        if lhs.isZero { return rhs }
        let total = lhs.number + rhs.number, direct = lhs.double + rhs.double
        // a sum that drops a whole term is tracked too, so that taking the other term away again does not give 0
        let absorbs = lhs.number.isLost(in: total) || rhs.number.isLost(in: total)
        let tracked = lhs.isTracked || rhs.isTracked || absorbs
        if let left = lhs.whole, let right = rhs.whole, let sum = left.plus(right) { return MathValue(whole: sum, near: total, tracked: tracked) }
        // cancellation that leaves digits only the wide number has, though too few to rely on
        let cancels = !total.isNearZero && total.relativeError >= 1e-9 && abs(direct - total.double) > 8 * total.absoluteError
        // two different long numbers whose difference lies below their last digit
        let hides = total.isNearZero && total.absoluteError >= noise && lhs.number.isPrecise && rhs.number.isPrecise && lhs.number.mantissa != -rhs.number.mantissa
        if !tracked, !cancels, !hides, direct.isFinite { return MathValue(direct, number: total) }
        return MathValue(wide: total, unsized: lhs.isUnsized || rhs.isUnsized)
    }

    /// The sum when an operand could not be computed: the operand known to be larger decides.
    private static func failedSum(_ lhs: MathValue, _ rhs: MathValue) -> MathValue {
        let large = lhs.rangeError == .tooLarge || rhs.rangeError == .tooLarge
        guard let left = lhs.failure, let right = rhs.failure else {
            let (failed, other) = lhs.failure == nil ? (rhs, lhs) : (lhs, rhs)
            guard let failure = failed.failure, failure.bound != nil, !other.isZero else { return other.isZero ? failed : MathValue(failure: large ? .tooLarge : .tooSmall, sign: 0) }
            if failure.error == .tooLarge { return failed }
            // a term too close to 0 to hold leaves the other one, with an error far below its last digit
            return MathValue(wide: WideNumber(other.number.mantissa, exponent: other.number.exponent, radius: other.number.radius + 1e-36))
        }
        let larger = left.error == .tooLarge ? left : right
        if left.error != right.error, larger.bound != nil, (left.error == .tooLarge ? right : left).bound != nil { return MathValue(failure: .tooLarge, sign: larger.sign, bound: larger.bound) }
        guard left.error == right.error, left.sign == right.sign, left.sign != 0 else { return MathValue(failure: large ? .tooLarge : .tooSmall, sign: 0) }
        guard let first = left.bound, let second = right.bound else { return MathValue(failure: left.error, sign: left.sign) }
        return MathValue(failure: left.error, sign: left.sign, bound: large ? max(first, second) : min(first, second) - 1)
    }

    /// The bound of a failed value times a factor whose base-ten logarithm lies `shift` from 0; nil when either is unknown.
    private func bound(shiftedBy factor: MathValue) -> Double? {
        guard let failure, let bound = failure.bound else { return nil }
        if let other = factor.failure { return other.error == failure.error ? other.bound.map { $0 + bound } : nil }
        let number = factor.number
        guard !number.isNearZero else { return nil }
        return bound + (failure.error == .tooLarge ? 1 : -1) * number.log10Magnitude - 1
    }

    /// True when `value` is only known to be small and scaling it down to `result` would make it look like 0.
    private static func hidesError(of value: MathValue, in result: WideNumber) -> Bool {
        value.isUnsized || (value.number.isNearZero && value.number.absoluteError >= noise && result.absoluteError < noise)
    }

    static func * (lhs: MathValue, rhs: MathValue) -> MathValue {
        if lhs.isZero || rhs.isZero { return MathValue(0) }
        if let error = lhs.failure?.error ?? rhs.failure?.error {
            return MathValue(failure: error, sign: lhs.sign * rhs.sign, bound: lhs.failure == nil ? rhs.bound(shiftedBy: lhs) : lhs.bound(shiftedBy: rhs))
        }
        if let left = lhs.exact, let right = rhs.exact, let product = ExactDecimal.product(left, right) { return MathValue(exact: product) }
        let product = lhs.number * rhs.number, direct = lhs.double * rhs.double
        if let left = lhs.whole, let right = rhs.whole, let exact = left.times(right) { return MathValue(whole: exact, near: product, tracked: lhs.isTracked || rhs.isTracked) }
        if !lhs.isTracked, !rhs.isTracked, direct.isNormal { return MathValue(direct, number: product) }
        return MathValue(wide: product, vanishes: lhs.vanishes || rhs.vanishes, unsized: hidesError(of: lhs, in: product) || hidesError(of: rhs, in: product))
    }

    static func / (lhs: MathValue, rhs: MathValue) throws -> MathValue {
        if rhs.isZero { throw MathTool.EvalError.divisionByZero }
        if lhs.isZero { return MathValue(0) }
        if let failure = rhs.failure {
            // dividing by a number too large to represent gives one too small, and the reverse
            return lhs * MathValue(failure: failure.error == .tooLarge ? .tooSmall : .tooLarge, sign: failure.sign, bound: failure.bound)
        }
        let divisor = rhs.number
        if divisor.isNearZero { return MathValue(failure: .tooLarge, sign: 0) }
        if lhs.failure != nil { return lhs * MathValue(wide: WideNumber(1) / divisor) }
        if let left = lhs.exact, let right = rhs.exact, let quotient = ExactDecimal.quotient(left, right) { return MathValue(exact: quotient) }
        let quotient = lhs.number / divisor, direct = lhs.double / rhs.double
        if lhs.isLongWhole, let left = lhs.whole, let right = rhs.whole, let exact = left.divided(by: right), exact.remainder.isZero {
            return MathValue(whole: exact.quotient, near: quotient, tracked: lhs.isTracked || rhs.isTracked)
        }
        if !lhs.isTracked, !rhs.isTracked, direct.isNormal { return MathValue(direct, number: quotient) }
        return MathValue(wide: quotient, vanishes: lhs.vanishes, unsized: hidesError(of: lhs, in: quotient))
    }

    static func % (lhs: MathValue, rhs: MathValue) throws -> MathValue {
        if rhs.isZero { throw MathTool.EvalError.divisionByZero }
        if lhs.isZero { return lhs }
        // a modulus known to be past any computed value leaves the dividend as it is
        if let failure = rhs.failure, failure.error == .tooLarge, let bound = failure.bound, lhs.failure == nil,
           lhs.number.isNearZero || lhs.number.log10Magnitude < bound { return lhs }
        let unknown = MathValue(failure: lhs.rangeError ?? rhs.rangeError ?? .tooLarge, sign: lhs.sign)
        if lhs.failure != nil || rhs.failure != nil { return unknown }
        if let left = lhs.exact, let right = rhs.exact, let rest = ExactDecimal.remainder(left, right) { return MathValue(exact: rest) }
        if lhs.number.isSmaller(than: rhs.number) { return lhs }
        if let rest = exactRemainder(lhs, rhs) { return rest }
        let rest = lhs.number.remainder(rhs.number)
        // an error that is not small next to the modulus leaves a remainder near 0 or the modulus unknown
        let isClose = rest.map { $0.absoluteError < 1e-7 * abs(rhs.double) } ?? false
        if !lhs.isTracked, !rhs.isTracked, let rest, isClose, rest.absoluteError < 1e-4 {
            let precise = lhs.number.isPrecise && rhs.number.isPrecise
            return precise ? MathValue(rest.double, number: rest) : MathValue(MathRemainder.remainder(lhs.double, rhs.double), number: rest)
        }
        if let rest, !rest.isNearZero || isClose { return MathValue(wide: rest) }
        // a remainder with lost digits is still smaller than the modulus, which a tiny modulus would pass off as 0
        let range = WideNumber(0, exponent: rhs.number.exponent, radius: 10)
        return MathValue(wide: range, unsized: range.absoluteError < noise)
    }

    /// The remainder of two numbers whose every digit is known, or nil when one is not or they are too long.
    private static func exactRemainder(_ lhs: MathValue, _ rhs: MathValue) -> MathValue? {
        /// The value as a whole number of units of a power of ten.
        func units(_ value: MathValue) -> (count: BigInt, power: Int)? {
            if let whole = value.whole { return (whole, 0) }
            let number = value.number
            guard number.isExact else { return nil }
            return BigInt(decimal: Decimal(sign: number.mantissa.sign, exponent: 0, significand: Decimal(sign: .plus, exponent: -number.mantissa.exponent, significand: number.mantissa.magnitude)))
                .map { ($0, number.exponent + number.mantissa.exponent) }
        }
        guard rhs.rangeError != .tooSmall, let top = units(lhs), let bottom = units(rhs) else { return nil }
        let low = min(top.power, bottom.power, 0)
        func scaled(_ side: (count: BigInt, power: Int)) -> BigInt? { side.power == low ? side.count : BigInt(10).power(side.power - low).flatMap(side.count.times) }
        guard let dividend = scaled(top), let divisor = scaled(bottom), let rest = dividend.divided(by: divisor)?.remainder else { return nil }
        if low == 0 { return MathValue(whole: rest) }
        let size = WideNumber(rest)
        return MathValue(wide: WideNumber(size.mantissa, exponent: size.exponent + low, radius: size.radius))
    }

    /// This value to the power `power`; NaN is a domain error and 0 to a negative power divides by zero.
    func raised(to power: MathValue) throws -> MathValue {
        if isZero {
            if power.sign < 0 { throw MathTool.EvalError.divisionByZero }
            if power.failure != nil || power.rangeError != nil { return power.sign == 0 ? MathValue(failure: .tooSmall, sign: 0) : self }
        }
        if power.isZero { return MathValue(1) }
        if exact == 1 { return self }
        if sign < 0, !power.mayBeWhole { throw MathTool.EvalError.domain }
        if failure != nil || power.failure != nil { return raisedOutOfReach(to: power) }
        if power.exact == 1 / Decimal(2), let root = longRoot { return root }
        if let base = exact, let count = power.exact, let result = ExactDecimal.power(base, count) { return MathValue(exact: result) }
        if sign < 0 {
            let result = try negated.raised(to: power)
            // the parity of a whole power beyond 2^53 is known only from its exact digits
            guard power.exact != nil || power.isLongWhole || abs(power.double) < 9e15 else { return result.failure.map { MathValue(failure: $0.error, sign: 0) } ?? MathValue(failure: .tooLarge, sign: 0) }
            return power.isOdd ? result.negated : result
        }
        if let base = whole, let count = power.exact, count > 0, count < 1_000_000, ExactDecimal.isWhole(count), let result = base.power(Int(DecimalFunctions.double(count))) {
            return MathValue(whole: result, near: number.raised(to: power.number), tracked: isTracked)
        }
        if !isTracked, !power.isTracked {
            let direct = pow(double, power.double)
            if direct.isNaN { throw MathTool.EvalError.domain }
            if isZero { return MathValue(direct) }
            if direct.isNormal { return MathValue(direct, number: number.raised(to: power.number)) }
        }
        let base = number
        if base.isNearZero { return try rootOfNearZero(power) }
        return base.raised(to: power.number).map { MathValue(wide: $0) } ?? raisedOutOfReach(to: power)
    }

    /// The exact square root of a perfect square of 2^53 or more, else nil.
    private var longRoot: MathValue? {
        guard double >= 9_007_199_254_740_992, let whole, let root = whole.exactSquareRoot else { return nil }
        return MathValue(whole: root)
    }

    /// A number that cannot be told from 0, to a power: near 0 for a positive one.
    private func rootOfNearZero(_ power: MathValue) throws -> MathValue {
        guard power.sign > 0, let wide else { return MathValue(failure: .tooLarge, sign: 0) }
        let limit = pow(wide.absoluteError, power.double)
        return limit.isFinite ? MathValue(wide: WideNumber(0, radius: max(limit, .leastNormalMagnitude)), unsized: isUnsized) : MathValue(failure: .tooLarge, sign: 0)
    }

    private var isWhole: Bool { isLongWhole || (exact.map(ExactDecimal.isWhole) ?? (rangeError != .tooSmall && double == double.rounded())) }
    private var isOdd: Bool { exact.map(ExactDecimal.isOdd) ?? detail?.whole?.isOdd ?? (fmod(double, 2) != 0) }
    /// False for a value known not to be whole.
    private var mayBeWhole: Bool { failure.map { $0.error == .tooLarge || $0.sign == 0 } ?? isWhole }

    /// A power whose digits cannot be computed: the direction it leaves in, with a bound for its logarithm where one is known.
    private func raisedOutOfReach(to power: MathValue) -> MathValue {
        /// The direction and size of a base-ten logarithm.
        func logarithm() -> (direction: Int, size: Double)? {
            if let failure { return failure.bound.map { (failure.error == .tooLarge ? 1 : -1, $0) } }
            let base = number
            guard !base.isNearZero else { return nil }
            let value = (sign < 0 ? base.negated : base).logarithm
            return value.isNearZero ? nil : (value.sign, max(abs(value.double) - value.absoluteError, 0))
        }
        let direction = failure?.error == .tooSmall || (failure == nil && abs(double) < 1) ? -1 : 1
        let grows = direction * (power.sign == 0 ? 1 : power.sign) > 0
        let unknown = MathValue(failure: grows ? .tooLarge : .tooSmall, sign: sign > 0 ? 1 : 0)
        guard let logarithm = logarithm(), power.sign != 0 else { return power.failure == nil ? unknown : MathValue(failure: power.rangeError ?? .tooLarge, sign: 0) }
        var factor = 0.0
        if let failed = power.failure {
            guard let bound = failed.bound else { return unknown }
            if failed.error == .tooSmall {
                // a computed positive number to a power this close to 0 rounds to 1
                return failure == nil && sign > 0 ? MathValue(wide: WideNumber(1, radius: 1e-36)) : MathValue(failure: failure?.error ?? .tooSmall, sign: 0)
            }
            factor = pow(10, min(bound, 300))
        } else {
            let number = power.number
            factor = pow(10, min(number.log10Magnitude, 300)) * max(1 - 2 * number.relativeError, 0)
        }
        let bound = min(logarithm.size * factor, Self.endless) * 0.999
        let known = logarithm.direction * power.sign > 0
        return MathValue(failure: known ? .tooLarge : .tooSmall, sign: sign > 0 ? 1 : 0, bound: bound)
    }

    /// The value after floor, ceil or round on its exact digits, if known; a computed value that may be whole counts as whole.
    func rounded(by function: String) -> MathValue? {
        if let exact { return ExactDecimal.rounded(exact, by: function).map { MathValue(exact: $0) } }
        guard ["floor", "ceil", "round"].contains(function) else { return nil }
        if isLongWhole { return self }
        guard let wide, !isTiny, double.isFinite else { return nil }
        let nearest = double.rounded(), error = wide.absoluteError
        if abs(double) >= 9e15 { return self }
        guard error < 1e15 else { return MathValue(failure: .tooLarge, sign: 0) }
        if (wide + WideNumber(-Decimal(Int(nearest)))).isNearZero, error < 1e-9 { return MathValue(nearest) }
        let rule: FloatingPointRoundingRule = function == "floor" ? .down : function == "ceil" ? .up : .toNearestOrAwayFromZero
        let first = (double - error).rounded(rule)
        guard first == (double + error).rounded(rule) else { return MathValue(failure: abs(double) < 1 ? .tooSmall : .tooLarge, sign: 0) }
        return MathValue(first)
    }

    /// n! for a whole n of 0 or more; anything else is a domain error.
    func factorial() throws -> MathValue {
        guard sign >= 0, isWhole, rangeError != .tooSmall else { throw MathTool.EvalError.domain }
        if let failure { return MathValue(failure: .tooLarge, sign: 1, bound: failure.bound) }
        if let wide, wide.absoluteError > 1e-9 { return MathValue(failure: .tooLarge, sign: 0) }
        // log10(n!) is above n from 25 on
        guard let result = WideNumber.factorial(double) else { return MathValue(failure: .tooLarge, sign: 1, bound: min(double, Self.endless)) }
        if let whole = BigInt.factorial(Int(min(double, 1e6))) { return MathValue(whole: whole, near: result) }
        guard double <= 170 else { return MathValue(wide: result) }
        return MathValue(double < 2 ? 1 : (2...Int(double)).reduce(1.0) { $0 * Double($1) }, number: result)
    }

    /// True for a value closer to 0 than a normal Double holds.
    private var isTiny: Bool { rangeError == .tooSmall || (wide.map { !$0.isNearZero } == true && double.isSubnormal) }

    /// The function `key`, computed on Doubles by `function`, at this value; domains are checked by the caller for ordinary values.
    func applying(_ key: String, _ function: (Double) throws -> Double) throws -> MathValue {
        if failure != nil { return try failedResult(of: key) }
        if let whole = rounded(by: key) { return whole }
        if key == "abs" { return sign < 0 ? negated : self }
        if key == "sqrt", let root = longRoot { return root }
        if ["sin", "cos", "tan"].contains(key), rangeError == nil, !isTiny, let result = try trigonometric(key, function) { return result }
        if isTracked { return try trackedResult(of: key, function) }
        let result = try function(double)
        if key == "exp" {
            let wide = WideNumber.exponential(number)
            if result.isNormal { return MathValue(result, number: wide) }
            return wide.map { MathValue(wide: $0) } ?? exponentialOutOfReach
        }
        if !isZero, ["sqrt", "log", "ln"].contains(key), let wide = try trackedResult(of: key, function).wideForm { return MathValue(result, number: wide) }
        return MathValue(result, number: exact == nil ? spread(of: key, around: result, function) : nil)
    }

    /// sin, cos or tan where the Double is not close enough to the value: at the remainder by a full turn, or too large when that has lost its digits.
    ///
    /// Nil when the Double serves.
    private func trigonometric(_ key: String, _ function: (Double) throws -> Double) throws -> MathValue? {
        let gap = double.ulp / 2 + number.absoluteError
        if gap < 1e-10 { return nil }
        if let whole, whole == BigInt(double: double) { return MathValue(try function(double)) }
        let turn = WideNumber(DecimalFunctions.pi, radius: 1e-36) * WideNumber(2)
        guard let angle = number.remainder(turn), angle.absoluteError < 1e-3 else { return MathValue(failure: .tooLarge, sign: 0) }
        let result = try function(angle.double)
        let error = (angle.absoluteError + 1e-15) * (key == "tan" ? 1 + result * result : 1)
        if error < 1e-10 { return MathValue(result) }
        return error < 1e-3 ? MathValue(wide: WideNumber(computed: result) + WideNumber(0, radius: error)) : MathValue(failure: .tooLarge, sign: 0)
    }

    /// `key` applied to a value that has left the Double range on the way.
    private func trackedResult(of key: String, _ function: (Double) throws -> Double) throws -> MathValue {
        let number = self.number
        if number.sign < 0, ["sqrt", "log", "ln"].contains(key) { throw MathTool.EvalError.domain }
        switch key {
        case "exp": return WideNumber.exponential(number).map { MathValue(wide: $0) } ?? exponentialOutOfReach
        case "sqrt": return try raised(to: MathValue(exact: 1 / Decimal(2)))
        case "log", "ln":
            if number.isNearZero { return MathValue(failure: .tooLarge, sign: 0) }
            return MathValue(wide: key == "log" ? number.logarithm : number.logarithm * WideNumber(DecimalFunctions.ln10, radius: 1e-36))
        case "floor" where isTiny: return MathValue(sign < 0 ? -1 : 0)
        case "ceil" where isTiny: return MathValue(sign > 0 ? 1 : 0)
        case "round" where isTiny: return MathValue(0)
        case "floor", "ceil", "round": return self
        case "sin", "tan", "asin", "atan":
            if isTiny { return MathValue(wide: WideNumber(number.mantissa, exponent: number.exponent, radius: number.radius + 1e-36)) }
        default: break
        }
        if rangeError == .tooLarge {
            if key == "atan" { return MathValue(Double(sign) * Double.pi / 2) }
            if key == "asin" || key == "acos" { throw MathTool.EvalError.domain }
            return MathValue(failure: .tooLarge, sign: 0)
        }
        return spread(of: key, around: try function(double), function).map { MathValue(wide: $0) } ?? MathValue(failure: .tooLarge, sign: 0)
    }

    /// `result` with an error that covers `function` over this value's own error; nil when that is unbounded.
    private func spread(of key: String, around result: Double, _ function: (Double) throws -> Double) -> WideNumber? {
        let error = number.absoluteError
        guard error.isFinite, result.isFinite, key != "tan" || error < 0.1 else { return nil }
        let ends = [double - error, double + error].compactMap { try? function($0) }.filter { !$0.isNaN }
        var reach = ends.map { abs($0 - result) }.max() ?? .infinity
        if key == "sin" || key == "cos" { reach = max(reach, min(error, 2)) }
        guard reach.isFinite else { return nil }
        let center = result == 0 ? WideNumber(0, radius: .leastNormalMagnitude) : WideNumber(computed: result)
        return center + WideNumber(0, radius: reach)
    }

    /// e to a power too far from 0 to compute, or known too roughly.
    private var exponentialOutOfReach: MathValue {
        let number = self.number
        guard number.sign != 0 else { return MathValue(failure: .tooLarge, sign: 1) }
        let size = pow(10, min(number.log10Magnitude, 300)) * max(1 - 2 * number.relativeError, 0) * 0.43
        return MathValue(failure: number.sign < 0 ? .tooSmall : .tooLarge, sign: 1, bound: size)
    }

    /// `key` applied to a value that could not be computed; where nothing is known the range error stays.
    private func failedResult(of key: String) throws -> MathValue {
        let error = failure?.error ?? .tooLarge, bound = failure?.bound
        if sign < 0, ["sqrt", "log", "ln"].contains(key) { throw MathTool.EvalError.domain }
        let unknown = MathValue(failure: error, sign: 0)
        if key == "abs" { return sign < 0 ? negated : self }
        guard let bound, sign != 0 else { return key == "sqrt" ? MathValue(failure: error, sign: sign) : unknown }
        if error == .tooSmall {
            switch key {
            case "sin", "tan", "asin", "atan": return self
            case "cos", "exp": return MathValue(wide: WideNumber(1, radius: 1e-36))
            case "acos": return MathValue(Double.pi / 2)
            case "round": return MathValue(0)
            case "floor": return MathValue(sign < 0 ? -1 : 0)
            case "ceil": return MathValue(sign > 0 ? 1 : 0)
            default: break
            }
        }
        switch key {
        case "asin", "acos": throw MathTool.EvalError.domain
        case "atan": return MathValue(Double(sign) * Double.pi / 2)
        case "floor", "ceil", "round": return self
        case "exp": return MathValue(failure: sign < 0 ? .tooSmall : .tooLarge, sign: 1, bound: pow(10, min(bound, 300)) * 0.43)
        case "sqrt": return MathValue(failure: error, sign: 1, bound: bound / 2)
        default: return unknown
        }
    }
}
