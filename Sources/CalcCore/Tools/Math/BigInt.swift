import Foundation

/// A whole number of up to about 20,000 digits; operations return nil past that size.
struct BigInt: Sendable, Equatable {
    /// 64-bit digits, lowest first, without leading zeros; empty for 0.
    private let limbs: [UInt64]
    let isNegative: Bool

    /// The bits of 20,000 decimal digits.
    private static let maxBits = 66_439.0

    private init(limbs: [UInt64], isNegative: Bool = false) {
        var trimmed = limbs
        while trimmed.last == 0 { trimmed.removeLast() }
        self.limbs = trimmed
        self.isNegative = isNegative && !trimmed.isEmpty
    }

    init(_ value: UInt64) { self.init(limbs: [value]) }

    /// A whole Decimal; nil for any other.
    init?(decimal value: Decimal) {
        guard ExactDecimal.isWhole(value) else { return nil }
        // a whole number written with decimal places, such as 1.0, has only zeros there
        var source = value.magnitude, whole = Decimal()
        NSDecimalRound(&whole, &source, 0, .plain)
        let digits = "\(whole.significand)", power = whole.exponent
        guard let number = power >= 0 ? BigInt(digits: digits, power: power) : BigInt(digits: String(digits.dropLast(-power)), power: 0) else { return nil }
        self.init(limbs: number.limbs, isNegative: value < 0)
    }

    /// ASCII decimal digits · 10^`power`.
    init?(digits: String, power: Int) {
        guard power >= 0, Double(digits.utf8.count) * 3.3219 < Self.maxBits else { return nil }
        var value: [UInt64] = [], chunk: UInt64 = 0, scale: UInt64 = 1
        for digit in digits.utf8 {
            chunk = chunk * 10 + UInt64(digit - 48)
            scale *= 10
            if scale == 10_000_000_000_000_000_000 {
                Self.multiply(&value, by: scale, adding: chunk)
                (chunk, scale) = (0, 1)
            }
        }
        Self.multiply(&value, by: scale, adding: chunk)
        let whole = BigInt(limbs: value)
        guard power > 0, !whole.isZero else { self = whole; return }
        guard let factor = BigInt(10).power(power), let scaled = whole.times(factor) else { return nil }
        self = scaled
    }

    /// ASCII hexadecimal digits.
    init?(hex: String) {
        guard Double(hex.utf8.count) * 4 < Self.maxBits else { return nil }
        var value: [UInt64] = []
        for digit in hex { Self.multiply(&value, by: 16, adding: UInt64(digit.hexDigitValue ?? 0)) }
        self.init(limbs: value)
    }

    /// The exact value of a whole Double.
    init?(double value: Double) {
        guard value.isFinite, value == value.rounded() else { return nil }
        let size = abs(value)
        if size < 18_446_744_073_709_551_616 { self.init(limbs: [UInt64(size)], isNegative: value < 0); return }
        let shift = Int(size.exponent) - 52, bits = shift % 64, significand = size.significandBitPattern | (1 << 52)
        self.init(limbs: Array(repeating: 0, count: shift / 64) + [significand << bits, bits == 0 ? 0 : significand >> (64 - bits)], isNegative: value < 0)
    }

    var isZero: Bool { limbs.isEmpty }
    var isOdd: Bool { (limbs.first ?? 0) & 1 == 1 }
    var negated: BigInt { BigInt(limbs: limbs, isNegative: !isNegative) }
    private var bitWidth: Int { limbs.last.map { limbs.count * 64 - $0.leadingZeroBitCount } ?? 0 }
    /// The base-two logarithm of the size of a non-zero number.
    private var log2Size: Double {
        guard let top = limbs.last else { return 0 }
        let next = limbs.count > 1 ? Double(limbs[limbs.count - 2]) / 0x1p64 : 0
        return log2(Double(top) + next) + Double(64 * (limbs.count - 1))
    }

    /// The top 126 bits as a whole Decimal and the power of two they are scaled by; exact when that power is 0.
    var leading: (value: Decimal, shift: Int) {
        let shift = max(bitWidth - 126, 0), start = shift / 64, bits = shift % 64
        func word(_ index: Int) -> UInt64 {
            func limb(_ position: Int) -> UInt64 { position < limbs.count ? limbs[position] : 0 }
            return bits == 0 ? limb(start + index) : limb(start + index) >> bits | limb(start + index + 1) << (64 - bits)
        }
        let size = Decimal(word(1)) * (Decimal(UInt64.max) + 1) + Decimal(word(0))
        return (isNegative ? -size : size, shift)
    }

    /// The value as a Decimal up to 126 bits, else nil.
    var decimal: Decimal? { leading.shift == 0 ? leading.value : nil }

    // MARK: arithmetic

    func plus(_ other: BigInt) -> BigInt? {
        guard Double(max(bitWidth, other.bitWidth)) < Self.maxBits else { return nil }
        if isNegative == other.isNegative { return BigInt(limbs: Self.sum(limbs, other.limbs), isNegative: isNegative) }
        return Self.isLess(limbs, other.limbs)
            ? BigInt(limbs: Self.difference(other.limbs, limbs), isNegative: other.isNegative)
            : BigInt(limbs: Self.difference(limbs, other.limbs), isNegative: isNegative)
    }

    func times(_ other: BigInt) -> BigInt? {
        guard Double(bitWidth + other.bitWidth) < Self.maxBits else { return nil }
        return BigInt(limbs: Self.product(limbs, other.limbs), isNegative: isNegative != other.isNegative)
    }

    /// This number to a power of 0 or more.
    func power(_ exponent: Int) -> BigInt? {
        if exponent == 0 { return BigInt(1) }
        if isZero { return self }
        if limbs == [1] { return isNegative && exponent & 1 == 0 ? negated : self }
        guard log2Size * Double(exponent) < Self.maxBits - 1 else { return nil }
        var result: [UInt64] = [1], factor = limbs, rest = exponent
        while true {
            if rest & 1 == 1 { result = Self.product(result, factor) }
            rest >>= 1
            if rest == 0 { break }
            factor = Self.trimmed(Self.product(factor, factor))
        }
        return BigInt(limbs: result, isNegative: isNegative && exponent & 1 == 1)
    }

    /// The factorials computed so far; the lock makes it safe to share between threads.
    private final class FactorialCache: @unchecked Sendable {
        private let lock = NSLock()
        private var table: [Int: BigInt] = [:]

        func value(_ n: Int, _ compute: () -> BigInt) -> BigInt {
            lock.lock(); defer { lock.unlock() }
            if let known = table[n] { return known }
            let value = compute()
            table[n] = value
            return value
        }
    }
    private static let factorials = FactorialCache()

    /// n! for n of 0 or more.
    static func factorial(_ n: Int) -> BigInt? {
        guard n < 10_000, lgamma(Double(n) + 1) / M_LN2 < maxBits - 1 else { return nil }
        return factorials.value(n) { product(through: n) }
    }

    /// n! as a balanced tree of products.
    private static func product(through n: Int) -> BigInt {
        /// The product of the whole numbers from `low` through `high`.
        func range(_ low: Int, _ high: Int) -> [UInt64] {
            if high - low < 16 {
                var value: [UInt64] = [1]
                for factor in stride(from: low, through: high, by: 1) { multiply(&value, by: UInt64(factor), adding: 0) }
                return value
            }
            let middle = (low + high) / 2
            return product(range(low, middle), range(middle + 1, high))
        }
        return BigInt(limbs: range(2, max(n, 1)))
    }

    /// The quotient cut toward zero and the remainder with the sign of this number; nil for a divisor of 0.
    func divided(by divisor: BigInt) -> (quotient: BigInt, remainder: BigInt)? {
        guard !divisor.isZero else { return nil }
        if Self.isLess(limbs, divisor.limbs) { return (BigInt(limbs: []), self) }
        let (quotient, rest) = Self.divide(limbs, divisor.limbs)
        return (BigInt(limbs: quotient, isNegative: isNegative != divisor.isNegative), BigInt(limbs: rest, isNegative: isNegative))
    }

    /// The square root of a perfect square, else nil.
    var exactSquareRoot: BigInt? {
        guard !isNegative, !isZero else { return isZero ? self : nil }
        // Newton's steps from above fall to the root cut to a whole number
        let half = (bitWidth + 1) / 2
        var root = BigInt(limbs: Array(repeating: 0, count: half / 64) + [1 << (half % 64)])
        while let quotient = divided(by: root)?.quotient, let total = root.plus(quotient),
              let next = total.divided(by: BigInt(2))?.quotient, Self.isLess(next.limbs, root.limbs) {
            root = next
        }
        return root.times(root) == self ? root : nil
    }

    // MARK: digits without sign

    private static func trimmed(_ value: [UInt64]) -> [UInt64] {
        var value = value
        while value.last == 0 { value.removeLast() }
        return value
    }

    private static func isLess(_ lhs: [UInt64], _ rhs: [UInt64]) -> Bool {
        if lhs.count != rhs.count { return lhs.count < rhs.count }
        for index in lhs.indices.reversed() where lhs[index] != rhs[index] { return lhs[index] < rhs[index] }
        return false
    }

    private static func multiply(_ value: inout [UInt64], by factor: UInt64, adding addend: UInt64) {
        var carry = addend
        for index in value.indices {
            let (high, low) = value[index].multipliedFullWidth(by: factor)
            let (total, overflow) = low.addingReportingOverflow(carry)
            value[index] = total
            carry = high &+ (overflow ? 1 : 0)
        }
        if carry > 0 { value.append(carry) }
    }

    private static func sum(_ lhs: [UInt64], _ rhs: [UInt64]) -> [UInt64] {
        var (total, small) = lhs.count >= rhs.count ? (lhs, rhs) : (rhs, lhs)
        small += Array(repeating: 0, count: total.count - small.count)
        var carry: UInt64 = 0
        for index in total.indices {
            let (part, first) = total[index].addingReportingOverflow(small[index])
            let (digit, second) = part.addingReportingOverflow(carry)
            total[index] = digit
            carry = first || second ? 1 : 0
        }
        if carry > 0 { total.append(carry) }
        return total
    }

    /// `lhs` - `rhs` for `lhs` at least as large.
    private static func difference(_ lhs: [UInt64], _ rhs: [UInt64]) -> [UInt64] {
        var rest = lhs, borrow: UInt64 = 0
        for index in rest.indices {
            let (part, first) = rest[index].subtractingReportingOverflow(index < rhs.count ? rhs[index] : 0)
            let (digit, second) = part.subtractingReportingOverflow(borrow)
            rest[index] = digit
            borrow = first || second ? 1 : 0
        }
        return rest
    }

    private static func product(_ lhs: [UInt64], _ rhs: [UInt64]) -> [UInt64] {
        guard !lhs.isEmpty, !rhs.isEmpty else { return [] }
        var result = [UInt64](repeating: 0, count: lhs.count + rhs.count)
        result.withUnsafeMutableBufferPointer { out in
            lhs.withUnsafeBufferPointer { left in
                rhs.withUnsafeBufferPointer { right in
                    for i in 0..<left.count {
                        let factor = left[i]
                        var carry: UInt64 = 0, j = 0
                        // no step overflows: a product plus two digits fits two digits
                        while j < right.count {
                            let (high, low) = factor.multipliedFullWidth(by: right[j])
                            let (part, first) = low.addingReportingOverflow(out[i &+ j])
                            let (digit, second) = part.addingReportingOverflow(carry)
                            out[i &+ j] = digit
                            carry = high &+ (first ? 1 : 0) &+ (second ? 1 : 0)
                            j &+= 1
                        }
                        out[i &+ right.count] = carry
                    }
                }
            }
        }
        return result
    }

    /// Long division (Knuth's algorithm D) for `lhs` at least as large as `rhs`, which is not 0.
    private static func divide(_ lhs: [UInt64], _ rhs: [UInt64]) -> (quotient: [UInt64], remainder: [UInt64]) {
        let count = rhs.count, shift = rhs[count - 1].leadingZeroBitCount
        if count == 1 {
            var quotient = lhs, rest: UInt64 = 0
            for index in lhs.indices.reversed() { (quotient[index], rest) = rhs[0].dividingFullWidth((rest, lhs[index])) }
            return (quotient, [rest])
        }
        // both sides shifted so that the divisor's top bit is set; Swift's >> 64 gives 0
        let divisor = rhs.indices.map { rhs[$0] << shift | ($0 > 0 ? rhs[$0 - 1] >> (64 - shift) : 0) }
        var rest = (0...lhs.count).map { ($0 < lhs.count ? lhs[$0] << shift : 0) | ($0 > 0 ? lhs[$0 - 1] >> (64 - shift) : 0) }
        let top = divisor[count - 1], next = divisor[count - 2]
        var quotient = [UInt64](repeating: 0, count: lhs.count - count + 1)
        for index in quotient.indices.reversed() {
            let high = rest[index + count], low = rest[index + count - 1]
            var guess = UInt64.max, left: UInt64 = 0, fits = true
            if high < top {
                (guess, left) = top.dividingFullWidth((high, low))
            } else {
                let (part, overflow) = low.addingReportingOverflow(top)
                (left, fits) = (part, !overflow)
            }
            while fits {
                let test = guess.multipliedFullWidth(by: next)
                guard test.high > left || (test.high == left && test.low > rest[index + count - 2]) else { break }
                guess -= 1
                let (part, overflow) = left.addingReportingOverflow(top)
                (left, fits) = (part, !overflow)
            }
            var carry: UInt64 = 0, borrow: UInt64 = 0
            for j in 0...count {
                let (up, down) = guess.multipliedFullWidth(by: j < count ? divisor[j] : 0)
                let (take, over) = down.addingReportingOverflow(carry)
                carry = up &+ (over ? 1 : 0)
                let (part, first) = rest[index + j].subtractingReportingOverflow(take)
                let (digit, second) = part.subtractingReportingOverflow(borrow)
                rest[index + j] = digit
                borrow = first || second ? 1 : 0
            }
            if borrow > 0 {
                // the guess was one too large
                guess -= 1
                var back: UInt64 = 0
                for j in 0...count {
                    let (part, first) = rest[index + j].addingReportingOverflow(j < count ? divisor[j] : 0)
                    let (digit, second) = part.addingReportingOverflow(back)
                    rest[index + j] = digit
                    back = first || second ? 1 : 0
                }
            }
            quotient[index] = guess
        }
        let remainder = (0..<count).map { rest[$0] >> shift | rest[$0 + 1] << (64 - shift) }
        return (quotient, remainder)
    }
}
