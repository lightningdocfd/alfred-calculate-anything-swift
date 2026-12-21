import Foundation

/// A typed number such as 1e-400 whose exponent puts it outside the Double range: mantissa · 10^exponent.
struct WideLiteral {
    let start: Int
    let end: Int
    let mantissa: Double
    let exponent: Int
}

extension MathParser {
    /// `value` times or divided by the out-of-range literal that is the whole right operand, or nil when it is not.
    func wideScaled(
        _ value: Double, by literal: WideLiteral?, divides: Bool, operandStart: Int, chars: [Character]
    ) throws -> Double? {
        guard let literal, literal.start == operandStart, value.isFinite else { return nil }
        guard Self.endsOperand(chars, at: literal.end) else { return nil }
        if value == 0 { return 0 }
        let ratio = divides ? value / literal.mantissa : value * literal.mantissa
        let power = divides ? -literal.exponent : literal.exponent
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
        return result
    }

    /// True when nothing that binds tighter than * and / follows position `end`: end of input, + - * / × ÷ or ")".
    private static func endsOperand(_ chars: [Character], at end: Int) -> Bool {
        var index = end
        while index < chars.count, chars[index].isWhitespace { index += 1 }
        guard index < chars.count else { return true }
        if chars[index] == "*", index + 1 < chars.count, chars[index + 1] == "*" { return false }
        return "+-*/×÷)".contains(chars[index])
    }
}
