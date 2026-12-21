import Foundation

/// Safe arithmetic evaluator: + - * / ^ %, parentheses, implicit multiplication, hex literals, unary minus, common functions (trig in radians), pi/e and k/M/B/T suffixes.
public struct MathTool: Tool {
    public let name = "math"
    public init() {}

    enum EvalError: Error { case syntax, divisionByZero, domain, tooLarge, tooSmall }

    public func evaluate(_ query: String, context: Context) async -> [AlfredItem]? { result(for: query, context: context) }

    /// The synchronous evaluation behind `evaluate`.
    func result(for query: String, context: Context) -> [AlfredItem]? {
        // "15% of 80 + 1": a percent followed by "of" multiplies; a lone "15% of 80" is the percentage tool's
        if query.range(of: #"^\s*[-+]?[0-9.,]+\s*%\s*of\s+[-+]?[0-9.,]+\s*$"#, options: [.regularExpression, .caseInsensitive]) != nil { return nil }
        let text = ToolSupport.expandIndianMultipliers(query, settings: context.settings)
            .replacingOccurrences(of: #"(?<=[0-9.)])(\s*%)\s*of\s+"#, with: "$1 * ", options: [.regularExpression, .caseInsensitive])
        var parser = MathParser(Array(text), settings: context.settings)
        let value: Double
        do {
            value = try parser.parseAll()
        } catch EvalError.divisionByZero {
            return parser.sawOperation ? [ToolSupport.divisionByZero(context.strings)] : nil
        } catch EvalError.domain {
            return parser.sawOperation ? [.error(ToolSupport.tr(context.strings, "error_math_domain", "Invalid input"))] : nil
        } catch EvalError.tooLarge {
            return parser.sawOperation ? [Self.outOfRange(context.strings, large: true)] : nil
        } catch EvalError.tooSmall {
            return parser.sawOperation ? [Self.outOfRange(context.strings, large: false)] : nil
        } catch { return nil }
        guard parser.sawOperation else { return nil }
        guard value.isFinite else { return [Self.nonFinite(value, context.strings)] }
        let exact = Self.exactHexSum(query)
        let shown = ToolSupport.show(exact.map { NSDecimalNumber(decimal: $0).doubleValue } ?? value, context.settings)
        let raw = exact.map { NSDecimalNumber(decimal: $0).stringValue } ?? ToolSupport.rawValue(value, context.settings)
        return [.value(title: shown, copy: shown, raw: raw, strings: context.strings)]
    }

    /// "Invalid input" with a subtitle saying the result is too large or too small to represent.
    static func outOfRange(_ strings: Strings, large: Bool) -> AlfredItem {
        .error(ToolSupport.tr(strings, "error_math_domain", "Invalid input"),
               subtitle: large ? ToolSupport.tr(strings, "error_too_large", "Result is too large")
                               : ToolSupport.tr(strings, "error_too_small", "Result is too small"))
    }

    /// The error for a non-finite result.
    static func nonFinite(_ value: Double, _ strings: Strings) -> AlfredItem {
        value.isNaN ? .error(ToolSupport.tr(strings, "error_math_domain", "Invalid input")) : outOfRange(strings, large: true)
    }

    /// The exact integer when the whole query is hex literals joined by + or - ("0x20000000000000 + 0x1"), else nil.
    static func exactHexSum(_ query: String) -> Decimal? {
        let pattern = #"^\s*0[xX][0-9a-fA-F]{1,16}(?:\s*[-+]\s*0[xX][0-9a-fA-F]{1,16})+\s*$"#
        guard query.range(of: pattern, options: .regularExpression) != nil else { return nil }
        var total = Decimal(), sign = Decimal(1)
        let scanner = String(query.filter { !$0.isWhitespace })
        for token in scanner.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "+" || $0 == "-" }) {
            guard let value = UInt64(token.dropFirst(2), radix: 16) else { return nil }
            total += sign * Decimal(value)
            let end = token.endIndex
            sign = end < scanner.endIndex && scanner[end] == "-" ? -1 : 1
        }
        return total
    }
}

/// Recursive-descent parser that evaluates as it goes; `sawOperation` is false for a bare number or constant.
struct MathParser {
    private let chars: [Character]
    private var pos = 0
    private let settings: Settings
    private(set) var sawOperation = false
    private var depth = 0
    private var inExponent = false
    private var loneHex: (start: Int, end: Int, value: Int64)?
    private static let maxDepth = 100

    init(_ chars: [Character], settings: Settings) { self.chars = chars; self.settings = settings }

    private static let functions: [String: @Sendable (Double) -> Double] = [
        "sqrt": { $0.squareRoot() }, "abs": { abs($0) }, "round": { $0.rounded() }, "floor": { floor($0) },
        "ceil": { ceil($0) }, "ln": { log($0) }, "log": { log10($0) }, "sin": { sin($0) },
        "cos": { cos($0) }, "tan": { tan($0) }, "exp": { exp($0) }, "asin": { asin($0) }, "acos": { acos($0) }, "atan": { atan($0) },
    ]
    private static let suffixes: [Character: Double] = ["k": 1e3, "K": 1e3, "M": 1e6, "B": 1e9, "T": 1e12]

    mutating func parseAll() throws -> Double {
        let v = try expression()
        skipSpaces()
        guard pos == chars.count else { throw MathTool.EvalError.syntax }
        return v
    }

    private mutating func skipSpaces() { while pos < chars.count, chars[pos].isWhitespace { pos += 1 } }

    private mutating func peek() -> Character? { skipSpaces(); return pos < chars.count ? chars[pos] : nil }

    private mutating func expression() throws -> Double {
        skipSpaces()
        let start = pos
        var v = try term()
        var exact = exactHex(from: start).map { Decimal($0) }
        while let c = peek(), c == "+" || c == "-" {
            v = try addTerm(c, to: v, exact: &exact)
        }
        return v
    }

    /// Consumes the `+`/`-` at `pos` and its term; sums of hex literals stay exact past 2^53 and through Int64 overflow (tracked in `exact`).
    @inline(never)
    private mutating func addTerm(_ c: Character, to v: Double, exact: inout Decimal?) throws -> Double {
        pos += 1; sawOperation = true
        skipSpaces()
        let start = pos
        let r = try term(percentOf: v)
        if let a = exact, let b = exactHex(from: start) {
            exact = c == "+" ? a + Decimal(b) : a - Decimal(b)
        } else { exact = nil }
        if let exact { return NSDecimalNumber(decimal: exact).doubleValue }
        return try Self.finite(c == "+" ? v + r : v - r, v, r, sum: true)
    }

    /// True when the "%" at `pos` is a postfix percent rather than modulo: nothing that starts an operand follows it.
    private func percentFollows() -> Bool {
        guard pos < chars.count, chars[pos] == "%" else { return false }
        var i = pos + 1
        while i < chars.count, chars[i].isWhitespace { i += 1 }
        guard i < chars.count else { return true }
        let n = chars[i]
        if n == "+" || n == "-" {
            // "20 % -5" (space before the %, sign glued to the operand) is modulo; "20% + 100" is a percent
            let spacedBefore = pos > 0 && chars[pos - 1].isWhitespace
            let signAttached = i + 1 < chars.count && !chars[i + 1].isWhitespace
            return !(spacedBefore && signAttached)
        }
        // "20% (5)" with the % glued to a number literal multiplies; "20 % (5)" and "(100)%(7)" are modulo
        if n == "(" { return pos > 0 && (chars[pos - 1].isNumber || chars[pos - 1] == ".") }
        return !(n.isNumber || n == "." || n == "," || n == "π" || n.isLetter)
    }

    /// True when the leading "N%" at `pos` is followed by a binary operator: "20% + 100" means 0.2 + 100.
    private func percentThenOperator() -> Bool {
        guard percentFollows() else { return false }
        var i = pos + 1
        while i < chars.count, chars[i].isWhitespace { i += 1 }
        return i < chars.count && "+-*/×÷()%".contains(chars[i])
    }

    /// True when nothing multiplicative follows the "%" just consumed: "100 + 20%" is 20% of 100, "100 + 20% * 50" is 0.2 * 50.
    private func percentEndsTerm() -> Bool {
        var i = pos
        while i < chars.count, chars[i].isWhitespace { i += 1 }
        return i >= chars.count || !"*/×÷%(".contains(chars[i])
    }

    /// sin(pi), cos(pi/2), tan(pi): float noise at a non-zero root is zero, and tan(pi/2) is a domain error, for arguments below 1e9.
    @inline(never)
    private static func snapTrigNoise(_ key: String, _ arg: Double, _ result: Double) throws -> Double {
        let trig = key == "sin" || key == "cos" || key == "tan"
        if key == "tan", abs(arg) >= 0.5, abs(arg) < 1e9, abs(cos(arg)) < 1e-15 * abs(arg) { throw MathTool.EvalError.domain }
        return trig && abs(arg) >= 0.5 && abs(arg) < 1e9 && abs(result) < 1e-15 * abs(arg) ? 0 : result
    }

    /// `base` / 100 after consuming a "%" that is followed by "^" or "**"; `base` unchanged otherwise.
    @inline(never)
    private mutating func percentBeforePower(_ base: Double) -> Double {
        guard peek() == "%" else { return base }
        var i = pos + 1
        while i < chars.count, chars[i].isWhitespace { i += 1 }
        guard i < chars.count, chars[i] == "^" || (chars[i] == "*" && i + 1 < chars.count && chars[i + 1] == "*") else { return base }
        pos += 1; sawOperation = true
        return base / 100
    }

    /// Applies a postfix "%" to the first factor: N percent of `base` after + or -, else N / 100 before an operator.
    @inline(never)
    private mutating func percentSuffix(_ value: Double, base: Double?) -> Double {
        guard peek() == "%" else { return value }
        if let base, percentFollows() {
            pos += 1; sawOperation = true
            return percentEndsTerm() ? value / 100 * base : value / 100
        }
        if base == nil, percentThenOperator() {
            pos += 1; sawOperation = true
            return value / 100
        }
        return value
    }

    /// A product/quotient chain; with `percentOf` set (right of + or -), a leading "N%" means N percent of that base.
    private mutating func term(percentOf base: Double? = nil) throws -> Double {
        var v = percentSuffix(try unary(), base: base)
        while let c = peek() {
            if startsImplicitOperand(c) { sawOperation = true; v *= try unary(); continue }
            guard "*/%×÷".contains(c), !(c == "*" && pos + 1 < chars.count && chars[pos + 1] == "*") else { break }
            v = try applyOperator(c, to: v)
        }
        return v
    }

    /// Consumes the operator `c` and its right operand, returning `v` combined with it; kept out of line so `term` keeps a small stack frame.
    @inline(never)
    private mutating func applyOperator(_ c: Character, to v: Double) throws -> Double {
        pos += 1; sawOperation = true
        let divides = c == "/" || c == "÷"
        var r: Double
        // dividing by a number too large to represent gives one too small, and the reverse
        do { r = try unary() } catch MathTool.EvalError.tooLarge where divides {
            throw MathTool.EvalError.tooSmall
        } catch MathTool.EvalError.tooSmall where divides { throw MathTool.EvalError.tooLarge }
        if "*/×÷%".contains(c), peek() == "%", percentFollows() { pos += 1; r /= 100 }
        switch c {
        case "*", "×": return try Self.finite(v * r, v, r)
        case "/", "÷":
            if r == 0 { throw MathTool.EvalError.divisionByZero }
            return try Self.finite(v / r, v, r)
        default:
            if r == 0 { throw MathTool.EvalError.divisionByZero }
            return Self.remainder(v, r)
        }
    }

    /// Remainder: whole numbers up to 2^53, or whose shortest digits exceed 15 significant figures, use the exact float remainder; others are computed in Decimal on shortest round-trip digits so 0.3 % 0.1 is 0 and 1e15 % 0.3 is 0.1.
    private static func remainder(_ v: Double, _ r: Double) -> Double {
        let rem = v.truncatingRemainder(dividingBy: r)
        let exactLimit = 9_007_199_254_740_992.0
        if v == v.rounded(), r == r.rounded(), (abs(v) <= exactLimit && abs(r) <= exactLimit) || longDigits(v) || longDigits(r) { return rem }
        if v == 0 { return 0 }
        guard let dv = decimal15(abs(v)), let dr = decimal15(abs(r)), dv / dr < Decimal(sign: .plus, exponent: 27, significand: 1) else {
            return modularRemainder(abs(v), abs(r)).map { v < 0 ? -$0 : $0 } ?? rem
        }
        let q = dv / dr
        var whole = Decimal()
        var qq = q
        NSDecimalRound(&whole, &qq, 0, .down)
        let result = NSDecimalNumber(decimal: dv - dr * whole).doubleValue
        return v < 0 ? -result : result
    }

    /// a % b for a huge quotient from the shortest decimal digits: a = m1·10^e1, b = m2·10^e2 with e1 ≥ e2 gives (m1·10^(e1−e2) mod m2)·10^e2.
    private static func modularRemainder(_ a: Double, _ b: Double) -> Double? {
        guard let (m1, e1) = decimalDigits(a), let (m2, e2) = decimalDigits(b), e1 >= e2, m2 > 0 else { return nil }
        func mulMod(_ x: UInt64, _ y: UInt64) -> UInt64 {
            let wide = x.multipliedFullWidth(by: y)
            return m2.dividingFullWidth((high: wide.high, low: wide.low)).remainder
        }
        var power: UInt64 = 1, base: UInt64 = 10 % m2, exp = e1 - e2
        while exp > 0 {
            if exp & 1 == 1 { power = mulMod(power, base) }
            base = mulMod(base, base); exp >>= 1
        }
        let r = mulMod(m1 % m2, power)
        return Double("\(r)e\(e2)")
    }

    /// Positive finite `x` as integer significand and power of ten from its shortest round-trip digits ("1.5e-07" is (15, -8)).
    private static func decimalDigits(_ x: Double) -> (UInt64, Int)? {
        guard x.isFinite, x > 0 else { return nil }
        let text = "\(x)".lowercased()
        let parts = text.split(separator: "e")
        guard let mantissa = parts.first, parts.count <= 2 else { return nil }
        var exp = parts.count == 2 ? Int(parts[1]) ?? 0 : 0
        var digits = mantissa
        if let dot = digits.firstIndex(of: ".") {
            exp -= digits.distance(from: dot, to: digits.endIndex) - 1
            digits.remove(at: dot)
        }
        while digits.count > 1, digits.hasSuffix("0") { digits.removeLast(); exp += 1 }
        guard let m = UInt64(digits) else { return nil }
        return (m, exp)
    }

    /// True when the shortest round-trip digits of `x` have more than 15 significant figures, so its decimal reading is not what was typed.
    private static func longDigits(_ x: Double) -> Bool {
        guard x != 0, let (m, _) = decimalDigits(abs(x)) else { return false }
        return m >= 1_000_000_000_000_000
    }

    /// `x` as the Decimal of its shortest round-trip digits, or nil outside Decimal's comfortable range.
    private static func decimal15(_ x: Double) -> Decimal? {
        guard x.isFinite, x >= 1e-100, x <= 1e100 else { return nil }
        return Decimal(string: "\(x)", locale: Locale(identifier: "en_US_POSIX"))
    }

    /// True when `c` (already past whitespace) starts a factor that follows another with no operator: "(", a letter or π.
    private func startsImplicitOperand(_ c: Character) -> Bool {
        // a bare "e" glued to a number ("2e") stays unclaimed rather than reading as 2 * e
        if c == "e" || c == "E", !(pos + 1 < chars.count && chars[pos + 1].isLetter), pos > 0, !chars[pos - 1].isWhitespace, chars[pos - 1] != ")" { return false }
        return c == "(" || c == "π" || c.isLetter
    }

    private mutating func unary() throws -> Double {
        depth += 1
        defer { depth -= 1 }
        guard depth < Self.maxDepth else { throw MathTool.EvalError.syntax }
        if let c = peek(), c == "-" || c == "+" {
            pos += 1
            let v = try unary()
            return c == "-" ? -v : v
        }
        return try power()
    }

    private mutating func power() throws -> Double {
        var base = try atom()
        while pos < chars.count, peek() == "!", !(pos + 1 < chars.count && chars[pos + 1] == "=") {
            pos += 1; sawOperation = true
            base = try Self.factorial(base)
        }
        // "20%^2": a percent sign directly before a power applies to the base
        base = percentBeforePower(base)
        guard let c = peek() else { return base }
        if c == "^" || (c == "*" && pos + 1 < chars.count && chars[pos + 1] == "*") {
            pos += c == "^" ? 1 : 2; sawOperation = true
            let wasInExponent = inExponent
            inExponent = true
            defer { inExponent = wasInExponent }
            return try Self.checkedPower(base, try unary())
        }
        return base
    }

    /// base ^ e; NaN is a domain error, an overflow to infinity is too large, an underflow to 0 too small and 0 to a negative power divides by zero.
    private static func checkedPower(_ base: Double, _ e: Double) throws -> Double {
        if base == 0, e < 0 { throw MathTool.EvalError.divisionByZero }
        let r = pow(base, e)
        if r.isNaN { throw MathTool.EvalError.domain }
        if r == 0, base != 0, base.isFinite, e.isFinite { throw MathTool.EvalError.tooSmall }
        return try finite(r, base, e)
    }

    /// `r`, or too large when finite operands overflowed to infinity; a product or quotient of non-zero finite operands that underflowed to 0 is too small.
    private static func finite(_ r: Double, _ a: Double, _ b: Double, sum: Bool = false) throws -> Double {
        guard a.isFinite, b.isFinite else { return r }
        if r.isInfinite { throw MathTool.EvalError.tooLarge }
        if !sum, r == 0, a != 0, b != 0 { throw MathTool.EvalError.tooSmall }
        return r
    }

    private mutating func atom() throws -> Double {
        guard let c = peek() else { throw MathTool.EvalError.syntax }
        if c == "(" {
            pos += 1
            let wasInExponent = inExponent
            inExponent = false
            defer { inExponent = wasInExponent }
            let v = try expression()
            guard peek() == ")" else { throw MathTool.EvalError.syntax }
            pos += 1
            return v
        }
        if c == "0", pos + 2 < chars.count, chars[pos + 1] == "x" || chars[pos + 1] == "X", chars[pos + 2].isASCII, chars[pos + 2].isHexDigit { return hexLiteral() }
        if c.isNumber || c == "." || c == "," { return try numberLiteral() }
        if c.isLetter || c == "π" {
            var word = ""
            while pos < chars.count, chars[pos].isLetter { word.append(chars[pos]); pos += 1 }
            let key = word.lowercased()
            if key == "pi" || word == "π" { return Double.pi }
            if key == "e" { return M_E }
            guard let f = Self.functions[key], peek() == "(" else { throw MathTool.EvalError.syntax }
            pos += 1
            let wasInExponent = inExponent
            inExponent = false
            defer { inExponent = wasInExponent }
            let arg = try expression()
            guard peek() == ")" else { throw MathTool.EvalError.syntax }
            pos += 1; sawOperation = true
            if ((key == "asin" || key == "acos") && abs(arg) > 1) || (key == "sqrt" && arg < 0) || ((key == "ln" || key == "log") && arg <= 0) { throw MathTool.EvalError.domain }
            let r = f(arg)
            // exp past the Double range is too large, or too small when it underflows to 0
            if key == "exp", arg.isFinite, r.isInfinite || r == 0 { throw r == 0 ? MathTool.EvalError.tooSmall : MathTool.EvalError.tooLarge }
            return try Self.snapTrigNoise(key, arg, r)
        }
        throw MathTool.EvalError.syntax
    }

    /// Consumes an exponent like e3, E-2 or e+5 right after a number; leaves `2e` and `2exp(` alone.
    private mutating func scientificExponent() -> Int? {
        guard pos < chars.count, chars[pos] == "e" || chars[pos] == "E" else { return nil }
        var i = pos + 1
        var sign = 1
        if i < chars.count, chars[i] == "+" || chars[i] == "-" { sign = chars[i] == "-" ? -1 : 1; i += 1 }
        let start = i
        while i < chars.count, chars[i].isASCII, chars[i].isNumber { i += 1 }
        guard i > start, i - start <= 4, !(i < chars.count && chars[i].isLetter), let n = Int(String(chars[start..<i])) else { return nil }
        pos = i
        return sign * n
    }

    /// n! for whole n in 0...170; a larger whole n is too large and anything else is a domain error.
    private static func factorial(_ n: Double) throws -> Double {
        guard n >= 0, n == n.rounded() else { throw MathTool.EvalError.domain }
        guard n <= 170 else { throw MathTool.EvalError.tooLarge }
        return n < 2 ? 1 : (2...Int(n)).reduce(1.0) { $0 * Double($1) }
    }

    /// 0x-prefixed hex digits (ASCII only) as a number.
    private mutating func hexLiteral() -> Double {
        let start = pos
        pos += 2
        var exact: UInt64? = 0
        var approx = 0.0
        while pos < chars.count, chars[pos].isASCII, let d = chars[pos].hexDigitValue {
            approx = approx * 16 + Double(d)
            if let e = exact {
                let (m, o1) = e.multipliedReportingOverflow(by: 16)
                let (a, o2) = m.addingReportingOverflow(UInt64(d))
                exact = o1 || o2 ? nil : a
            }
            pos += 1
        }
        loneHex = exact.flatMap { $0 <= UInt64(Int64.max) ? (start, pos, Int64($0)) : nil }
        return exact.map { Double($0) } ?? approx
    }

    /// The exact integer when the term just parsed (from `start`) is a single hex literal, else nil.
    private func exactHex(from start: Int) -> Int64? {
        guard let h = loneHex, h.start == start, chars[h.end..<pos].allSatisfy(\.isWhitespace) else { return nil }
        return h.value
    }

    private mutating func numberLiteral() throws -> Double {
        var text = ""
        while pos < chars.count, chars[pos].isASCII, chars[pos].isNumber || chars[pos] == "." || chars[pos] == "," {
            text.append(chars[pos]); pos += 1
        }
        guard text.contains(where: { $0.isNumber }), var v = NumberFormat.parse(text, settings: settings) else { throw MathTool.EvalError.syntax }
        if let exp = scientificExponent() {
            // a mantissa that parses but overflows with its exponent is out of range, not a typo
            guard let scaled = NumberFormat.parse(text + "e\(exp)", settings: settings) else { sawOperation = true; throw MathTool.EvalError.tooLarge }
            // a non-zero mantissa that underflows to 0 with its exponent is too small to represent
            if scaled == 0, v != 0 { sawOperation = true; throw MathTool.EvalError.tooSmall }
            v = scaled; sawOperation = true
        }
        if pos < chars.count, let mult = Self.suffixes[chars[pos]],
           pos + 1 >= chars.count || !chars[pos + 1].isLetter {
            v *= mult; pos += 1; sawOperation = true
        }
        // a constant or function glued to the number ("2pi", "2sin(0)") binds tighter than * and /, but is not part of an exponent
        if !inExponent, pos < chars.count, !chars[pos].isWhitespace, chars[pos].isLetter || chars[pos] == "π", startsImplicitOperand(chars[pos]) {
            sawOperation = true
            v *= try power()
        }
        return v
    }
}
