import Foundation

/// Safe arithmetic evaluator: + - * / ^ %, " x ", "√", space-grouped thousands, parentheses, implicit multiplication, hex literals, unary minus, common functions (trig in radians), pi/e and k/M/B/T suffixes.
struct MathTool: Tool {
    let name = "math"
    init() {}

    enum EvalError: Error { case syntax, divisionByZero, domain }

    func evaluate(_ query: String, context: Context) async -> [AlfredItem]? { result(for: query, context: context) }

    /// The synchronous evaluation behind `evaluate`.
    func result(for query: String, context: Context) -> [AlfredItem]? {
        // "15% of 80 + 1": a percent followed by "of" multiplies; a lone "15% of 80" is the percentage tool's
        if query.mayContain("of"), query.range(of: #"^\s*[-+]?[0-9.,]+\s*%\s*of\s+[-+]?[0-9.,]+\s*$"#, options: [.regularExpression, .caseInsensitive]) != nil { return nil }
        var text = Self.joinThousands(ToolSupport.expandIndianMultipliers(query, settings: context.settings))
        if text.mayContain("of") { text = text.replacingOccurrences(of: #"(?<=[0-9.)])(\s*%)\s*of\s+"#, with: "$1 * ", options: [.regularExpression, .caseInsensitive]) }
        var parser = MathParser(Array(text), settings: context.settings)
        let result: MathValue
        do {
            result = try parser.parseAll()
        } catch EvalError.divisionByZero {
            return parser.sawOperation ? [ToolSupport.divisionByZero(context.strings)] : nil
        } catch EvalError.domain {
            return parser.sawOperation ? [.error(ToolSupport.tr(context.strings, "error_math_domain", "Invalid input"))] : nil
        } catch {
            return parser.strandedNumber ? [ToolSupport.invalidInput(context.strings)] : nil
        }
        guard parser.sawOperation else { return nil }
        if let error = result.rangeError { return [Self.outOfRange(context.strings, large: error == .tooLarge)] }
        let value = result.double
        guard value.isFinite else { return [Self.nonFinite(value, context.strings)] }
        let scientific = ToolSupport.usesScientific(value, context.settings)
        // the last of the ten digits of scientific form, or of the decimals shown
        let tolerance = scientific ? 5e-11 : 0.5 * pow(10, -Double(ToolSupport.displaySettings([value], context.settings).decimals)) / abs(value)
        if let error = result.lostDigits(tolerance: tolerance) { return [Self.outOfRange(context.strings, large: error == .tooLarge)] }
        if let hex = Self.exactHexSum(query) {
            let shown = ToolSupport.show(NSDecimalNumber(decimal: hex).doubleValue, context.settings)
            return [.value(title: shown, copy: shown, raw: NSDecimalNumber(decimal: hex).stringValue, strings: context.strings)]
        }
        var shown = ToolSupport.show(value, context.settings)
        var raw = ToolSupport.rawValue(result.reliable, context.settings)
        // a subnormal Double has lost digits that the scaled form keeps
        if let wide = result.wide, value.isSubnormal {
            let text = wide.scientific(digits: 9)
            shown = context.settings.decimalSeparator == "." ? text : text.replacingOccurrences(of: ".", with: String(context.settings.decimalSeparator))
            raw = wide.scientific(digits: 15)
        }
        // digits a Double cannot hold come from the exact value; the raw copy turns plain only when scientific form would drop some
        if let exact = result.exact, abs(value) < 1e38, abs(value) >= 1e13 || (!scientific && ExactDecimal.exceedsDouble(exact, value)) {
            if !scientific { shown = NumberFormat.display(exact: exact, settings: ToolSupport.displaySettings([value], context.settings)) }
            if Decimal(string: raw) != exact { raw = NumberFormat.plain(exact: exact) }
        }
        return [.value(title: shown, copy: shown, raw: raw, strings: context.strings)]
    }

    /// "1 000 000" as "1000000" (plain or non-breaking spaces). Text shaped like a phone number or date ("555 123-4567", "12/24 100", "(800) 123 456") is left alone.
    static func joinThousands(_ query: String) -> String {
        let spaces = "[ \u{00A0}\u{202F}]"
        guard query.range(of: "[0-9]\(spaces)[0-9]{3}", options: .regularExpression) != nil,
              query.range(of: "[0-9]-[0-9]|/[0-9]+\(spaces)[0-9]{3}|\\)\(spaces)*[0-9]{1,3}\(spaces)[0-9]{3}", options: .regularExpression) == nil,
              let group = try? NSRegularExpression(pattern: "(?<![\\w.,])[1-9][0-9]{0,2}(?:\(spaces)[0-9]{3})+(?![0-9])") else { return query }
        var out = query
        for m in group.matches(in: query, range: NSRange(query.startIndex..., in: query)).reversed() {
            guard let r = Range(m.range, in: out) else { continue }
            out.replaceSubrange(r, with: out[r].filter(\.isNumber))
        }
        return out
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
        guard query.mayContain("0x"), query.range(of: pattern, options: .regularExpression) != nil else { return nil }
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
    private var lastPercent: (end: Int, raw: Double)?
    private static let maxDepth = 64

    init(_ chars: [Character], settings: Settings) { self.chars = chars; self.settings = settings }

    private static let functions: [String: @Sendable (Double) -> Double] = [
        "sqrt": { $0.squareRoot() }, "abs": { abs($0) }, "round": { $0.rounded() }, "floor": { floor($0) },
        "ceil": { ceil($0) }, "ln": { log($0) }, "log": { log10($0) }, "sin": { sin($0) },
        "cos": { cos($0) }, "tan": { tan($0) }, "exp": { exp($0) }, "asin": { asin($0) }, "acos": { acos($0) }, "atan": { atan($0) },
    ]
    private static let suffixes: [Character: Double] = ["k": 1e3, "K": 1e3, "M": 1e6, "B": 1e9, "T": 1e12]

    /// True when the parse stopped at a bare number left over after a ")", as in "(2) (3) 0"; a lone group and a number, as in "(555) 1234", is not one.
    var strandedNumber: Bool {
        guard sawOperation, pos < chars.count, chars[..<pos].last(where: { !$0.isWhitespace }) == ")", !isLoneGroup(chars[..<pos]) else { return false }
        return ToolSupport.match(ToolSupport.number, in: String(chars[pos...]).trimmingCharacters(in: .whitespaces)) != nil
    }

    /// True when `text` is a single parenthesized group.
    private func isLoneGroup(_ text: ArraySlice<Character>) -> Bool {
        let group = String(text).trimmingCharacters(in: .whitespaces)
        var open = 0
        for (index, c) in group.enumerated() {
            if c == "(" { open += 1 } else if c == ")" { open -= 1 }
            if open == 0 { return index == group.count - 1 && group.first == "(" }
        }
        return false
    }

    mutating func parseAll() throws -> MathValue {
        let v = try expression()
        skipSpaces()
        guard pos == chars.count else { throw MathTool.EvalError.syntax }
        return v
    }

    private mutating func skipSpaces() { while pos < chars.count, chars[pos].isWhitespace { pos += 1 } }

    private mutating func peek() -> Character? { skipSpaces(); return pos < chars.count ? chars[pos] : nil }

    private mutating func expression() throws -> MathValue {
        var v = try term()
        while let c = peek(), c == "+" || c == "-" { v = try addTerm(c, to: v) }
        return v
    }

    /// Consumes the `+`/`-` at `pos` and its term.
    @inline(never)
    private mutating func addTerm(_ c: Character, to v: MathValue) throws -> MathValue {
        pos += 1; sawOperation = true
        let r = try term(percentOf: v)
        return v + (c == "+" ? r : r.negated)
    }

    /// True when the "%" at `pos` is a postfix percent rather than modulo: nothing that starts an operand follows it.
    static func percentFollows(_ chars: [Character], at pos: Int) -> Bool {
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
        return isTimesWord(chars, at: i) || !(n.isNumber || n == "." || n == "," || n == "π" || n == "√" || n.isLetter)
    }

    /// True when the "x" at `i` stands alone between spaces, meaning times.
    private static func isTimesWord(_ chars: [Character], at i: Int) -> Bool {
        i > 0 && i + 1 < chars.count && (chars[i] == "x" || chars[i] == "X") && chars[i - 1].isWhitespace && chars[i + 1].isWhitespace
    }

    /// True when the leading "N%" at `pos` is followed by a binary operator: "20% + 100" means 0.2 + 100.
    private func percentThenOperator() -> Bool {
        guard Self.percentFollows(chars, at: pos) else { return false }
        var i = pos + 1
        while i < chars.count, chars[i].isWhitespace { i += 1 }
        return i < chars.count && ("+-*/×÷()%".contains(chars[i]) || Self.isTimesWord(chars, at: i))
    }

    /// True when nothing multiplicative follows the "%" just consumed: "100 + 20%" is 20% of 100, "100 + 20% * 50" is 0.2 * 50.
    private func percentEndsTerm() -> Bool {
        var i = pos
        while i < chars.count, chars[i].isWhitespace { i += 1 }
        return i >= chars.count || !("*/×÷%(".contains(chars[i]) || Self.isTimesWord(chars, at: i))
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
    private mutating func percentBeforePower(_ base: MathValue) -> MathValue {
        guard peek() == "%" else { return base }
        var i = pos + 1
        while i < chars.count, chars[i].isWhitespace { i += 1 }
        guard i < chars.count, chars[i] == "^" || (chars[i] == "*" && i + 1 < chars.count && chars[i + 1] == "*") else { return base }
        pos += 1; sawOperation = true
        return base.percent()
    }

    /// Applies a postfix "%" to the first factor: N percent of `base` after + or -, else N / 100 before an operator.
    @inline(never)
    private mutating func percentSuffix(_ value: MathValue, base: MathValue?) -> MathValue {
        guard peek() == "%" else { return value }
        guard base == nil ? percentThenOperator() : Self.percentFollows(chars, at: pos) else { return value }
        pos += 1; sawOperation = true
        if let base, percentEndsTerm() { return Self.percentage(value, of: base) }
        if value.rangeError == nil, !value.isTracked { lastPercent = (pos, value.double) }
        // before * or / a tiny N keeps its value; before + or - it is 0
        return value.percent(extended: !percentEndsTerm())
    }

    /// `value` percent of `base`; one that underflows is 0, so it leaves a sum unchanged.
    private static func percentage(_ value: MathValue, of base: MathValue) -> MathValue {
        let direct = value.double / 100 * base.double
        let plain = value.rangeError == nil && base.rangeError == nil && !value.isTracked && !base.isTracked
        return plain && direct.isFinite ? MathValue(direct, number: (value.percent() * base).wideForm) : value.percent() * base
    }

    /// A product/quotient chain; with `percentOf` set (right of + or -), a leading "N%" means N percent of that base.
    private mutating func term(percentOf base: MathValue? = nil) throws -> MathValue {
        var v = percentSuffix(try unary(), base: base)
        while let c = peek() {
            if Self.isTimesWord(chars, at: pos) {
                v = try applyOperator("×", to: v)
                continue
            }
            if startsImplicitOperand(c) {
                sawOperation = true
                v = v * (try unary())
                continue
            }
            guard "*/%×÷".contains(c), !(c == "*" && pos + 1 < chars.count && chars[pos + 1] == "*") else { break }
            v = try applyOperator(c, to: v)
        }
        return v
    }

    /// Consumes the operator `c` and its right operand, returning `v` combined with it; kept out of line so `term` keeps a small stack frame.
    @inline(never)
    private mutating func applyOperator(_ c: Character, to v: MathValue) throws -> MathValue {
        let operatorPos = pos
        pos += 1; sawOperation = true
        var r = try unary()
        if peek() == "%", Self.percentFollows(chars, at: pos) { pos += 1; r = r.percent(extended: true) }
        switch c {
        case "*", "×":
            if let percent = lastPercent, percent.end <= operatorPos,
               chars[percent.end..<operatorPos].allSatisfy(\.isWhitespace) {
                // N% * M multiplies before dividing by 100 so a tiny N survives
                let direct = percent.raw * r.double / 100
                if !r.isTracked, direct.isNormal { return MathValue(direct, number: (v * r).wideForm) }
            }
            return v * r
        case "/", "÷": return try v / r
        default: return try v % r
        }
    }

    /// True when `c` (already past whitespace) starts a factor that follows another with no operator: "(", a letter or π.
    private func startsImplicitOperand(_ c: Character) -> Bool {
        // a bare "e" glued to a number ("2e") stays unclaimed rather than reading as 2 * e
        if c == "e" || c == "E", !(pos + 1 < chars.count && chars[pos + 1].isLetter), pos > 0, !chars[pos - 1].isWhitespace, chars[pos - 1] != ")" { return false }
        return c == "(" || c == "π" || c == "√" || c.isLetter
    }

    private mutating func unary() throws -> MathValue {
        depth += 1
        defer { depth -= 1 }
        guard depth < Self.maxDepth else { throw MathTool.EvalError.syntax }
        if let c = peek(), c == "-" || c == "+" {
            pos += 1
            let v = try unary()
            return c == "-" ? v.negated : v
        }
        return try power()
    }

    private mutating func power() throws -> MathValue {
        var base = try atom()
        while pos < chars.count, peek() == "!", !(pos + 1 < chars.count && chars[pos + 1] == "=") {
            pos += 1; sawOperation = true
            base = try base.factorial()
        }
        // "20%^2": a percent sign directly before a power applies to the base
        base = percentBeforePower(base)
        guard let c = peek() else { return base }
        if c == "^" || (c == "*" && pos + 1 < chars.count && chars[pos + 1] == "*") {
            pos += c == "^" ? 1 : 2; sawOperation = true
            let wasInExponent = inExponent
            inExponent = true
            defer { inExponent = wasInExponent }
            return try base.raised(to: try unary())
        }
        return base
    }

    private mutating func atom() throws -> MathValue {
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
        if c == "√" { return try squareRoot() }
        if c.isLetter || c == "π" {
            var word = ""
            while pos < chars.count, chars[pos].isLetter { word.append(chars[pos]); pos += 1 }
            let key = word.lowercased()
            if key == "pi" || word == "π" { return .pi }
            if key == "e" { return .e }
            guard let f = Self.functions[key], peek() == "(" else { throw MathTool.EvalError.syntax }
            pos += 1
            let wasInExponent = inExponent
            inExponent = false
            defer { inExponent = wasInExponent }
            let arg = try expression()
            guard peek() == ")" else { throw MathTool.EvalError.syntax }
            pos += 1; sawOperation = true
            return try Self.apply(key, f, to: arg)
        }
        throw MathTool.EvalError.syntax
    }

    /// "√" and the operand after it: "√16", "√(9+7)".
    @inline(never)
    private mutating func squareRoot() throws -> MathValue {
        pos += 1; sawOperation = true
        return try Self.apply("sqrt", { $0.squareRoot() }, to: try unary())
    }

    /// The function `f` named `key` at `operand`.
    @inline(never)
    private static func apply(_ key: String, _ f: (Double) -> Double, to operand: MathValue) throws -> MathValue {
        let arg = operand.double
        if operand.rangeError == nil {
            if (key == "asin" || key == "acos") && abs(arg) > 1 { throw MathTool.EvalError.domain }
            if !operand.isTracked, (key == "sqrt" && arg < 0) || ((key == "ln" || key == "log") && arg <= 0) { throw MathTool.EvalError.domain }
        }
        return try operand.applying(key) { try snapTrigNoise(key, $0, f($0)) }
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

    /// 0x-prefixed hex digits (ASCII only) as a number.
    @inline(never)
    private mutating func hexLiteral() -> MathValue {
        pos += 2
        let start = pos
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
        return exact.map { MathValue(exact: Decimal($0)) } ?? BigInt(hex: String(chars[start..<pos])).map { MathValue(whole: $0) } ?? MathValue(approx)
    }

    private mutating func numberLiteral() throws -> MathValue {
        var v = try plainNumber()
        if pos < chars.count, let mult = Self.suffixes[chars[pos]],
           pos + 1 >= chars.count || !chars[pos + 1].isLetter {
            v = v * MathValue(mult); pos += 1; sawOperation = true
        }
        // a constant or function glued to the number ("2pi", "2sin(0)") binds tighter than * and /, but is not part of an exponent
        if !inExponent, pos < chars.count, !chars[pos].isWhitespace, chars[pos].isLetter || chars[pos] == "π" || chars[pos] == "√", startsImplicitOperand(chars[pos]) {
            sawOperation = true
            v = v * (try power())
        }
        return v
    }

    /// Consumes typed digits with their separators and optional exponent; a value outside the Double range keeps its scaled form.
    @inline(never)
    private mutating func plainNumber() throws -> MathValue {
        var text = ""
        while pos < chars.count, chars[pos].isASCII, chars[pos].isNumber || chars[pos] == "." || chars[pos] == "," {
            text.append(chars[pos]); pos += 1
        }
        guard text.contains(where: { $0.isNumber }), let mantissa = NumberFormat.parse(text, settings: settings),
              let digits = NumberFormat.normalizedDigits(text, settings: settings) else { throw MathTool.EvalError.syntax }
        let exact = NumberFormat.exactDecimal(text, settings: settings)
        let nonZero = digits.contains(where: { $0.isNumber && $0 != "0" })
        guard let exponent = scientificExponent() else {
            let number = exact == nil && nonZero ? WideNumber(digits: digits, exponent: 0) : nil
            if let number, !mantissa.isNormal { return MathValue(wide: number) }
            return MathValue(typed: mantissa, exact: exact, whole: number.flatMap { _ in Self.whole(digits, exponent: 0) }, number: number)
        }
        sawOperation = true
        // a value a normal Double cannot hold keeps its typed digits in scaled form
        if let scaled = NumberFormat.parse(text + "e\(exponent)", settings: settings), scaled.isNormal || !nonZero {
            let decimal = exact.flatMap { ExactDecimal.scaled($0, power: exponent) }
            let number = decimal == nil && nonZero ? WideNumber(digits: digits, exponent: exponent) : nil
            return MathValue(typed: scaled, exact: decimal, whole: number.flatMap { _ in Self.whole(digits, exponent: exponent) }, number: number)
        }
        return MathValue(wide: WideNumber(digits: digits, exponent: exponent), whole: Self.whole(digits, exponent: exponent))
    }

    /// Typed digits · 10^`exponent` when that is a whole number of a size that can be kept exactly.
    private static func whole(_ digits: String, exponent: Int) -> BigInt? {
        let parts = digits.split(separator: ".", omittingEmptySubsequences: false)
        var places = parts.count == 2 ? String(parts[1]) : ""
        while places.hasSuffix("0") { places.removeLast() }
        return BigInt(digits: parts[0] + places, power: exponent - places.count)
    }
}
