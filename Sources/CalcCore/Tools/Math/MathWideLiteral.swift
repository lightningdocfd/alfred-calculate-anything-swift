import Foundation

/// A typed number such as 1e-400 whose exponent puts it outside the Double range: mantissa · 10^exponent.
struct WideLiteral {
    let start: Int
    let end: Int
    let mantissa: Double
    let exponent: Int
}

extension MathParser {
    /// The scaled result and the end of its right operand, if that operand is an out-of-range literal.
    func wideScaled(
        _ value: Double, by literal: WideLiteral?, divides: Bool, operandStart: Int, chars: [Character]
    ) throws -> (value: Double, end: Int)? {
        guard let literal, value.isFinite, operandStart <= literal.start else { return nil }
        let prefix = chars[operandStart]
        var start = operandStart
        if "+-(".contains(prefix) {
            start += 1
            while start < chars.count, chars[start].isWhitespace { start += 1 }
        }
        guard literal.start == start else { return nil }
        var end = literal.end
        if prefix == "(" {
            while end < chars.count, chars[end].isWhitespace { end += 1 }
            guard end < chars.count, chars[end] == ")" else { return nil }
            end += 1
        }
        // a postfix % after the literal moves its exponent down two places
        var percent = false
        var next = end
        while next < chars.count, chars[next].isWhitespace { next += 1 }
        if next < chars.count, chars[next] == "%", Self.percentFollows(chars, at: next) { percent = true; end = next + 1 }
        guard Self.endsOperand(chars, at: end) else { return nil }
        if value == 0 { return (0, end) }
        var mantissa = literal.mantissa
        var power = divides ? -literal.exponent : literal.exponent
        if percent { power += divides ? 2 : -2 }
        var ratio = divides ? value / mantissa : value * mantissa
        if !ratio.isFinite || ratio == 0 {
            // fold the mantissa's own power of ten into the exponent so the significands never overflow or underflow
            let k = Int(floor(log10(abs(mantissa))))
            mantissa /= pow(10, Double(k))
            power += divides ? -k : k
            ratio = divides ? value / mantissa : value * mantissa
        }
        let magnitude = log10(abs(ratio)) + Double(power)
        if magnitude > 310 { throw MathTool.EvalError.tooLarge }
        if magnitude < -330 { throw MathTool.EvalError.tooSmall }
        // steps of at most 10^300 move monotonically from ratio to the in-range result, so no step overflows
        var result = ratio, rest = power
        while rest != 0 {
            let step = max(-300, min(300, rest))
            result *= pow(10, Double(step))
            rest -= step
        }
        if result.isInfinite { throw MathTool.EvalError.tooLarge }
        if result == 0 { throw MathTool.EvalError.tooSmall }
        return (prefix == "-" ? -result : result, end)
    }

    /// True when nothing that binds tighter than * and / follows position `end`.
    private static func endsOperand(_ chars: [Character], at end: Int) -> Bool {
        var index = end
        while index < chars.count, chars[index].isWhitespace { index += 1 }
        guard index < chars.count else { return true }
        if chars[index] == "*", index + 1 < chars.count, chars[index + 1] == "*" { return false }
        if chars[index] == "%" { return !percentFollows(chars, at: index) }
        return "+-*/×÷)(".contains(chars[index])
    }
}
