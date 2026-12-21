import Foundation

/// Exact fraction arithmetic: "1/3 + 1/4", "1 1/2 * 3", "0.75 to fraction", "simplify 6/8".
public struct FractionTool: Tool {
    public let name = "fraction"
    public init() {}

    struct Frac: Equatable {
        var n: Int, d: Int
        init?(_ n: Int, _ d: Int) {
            guard d != 0, n != Int.min, d != Int.min else { return nil }
            let g = Self.gcd(abs(n), abs(d))
            let sign = d < 0 ? -1 : 1
            self.n = sign * n / g; self.d = abs(d) / g
        }
        static func gcd(_ a: Int, _ b: Int) -> Int { b == 0 ? max(a, 1) : gcd(b, a % b) }
        var value: Double { Double(n) / Double(d) }
        /// Sum over the least common denominator so large coprime-free denominators do not overflow.
        func add(_ o: Frac, _ sign: Int) -> Frac? {
            let g = Self.gcd(d, o.d)
            let (da, o1) = (o.d / g).multipliedReportingOverflow(by: n), (db, o2) = (d / g).multipliedReportingOverflow(by: sign * o.n)
            let (num, o3) = da.addingReportingOverflow(db)
            guard !o1, !o2, !o3, num != Int.min else { return nil }
            // gcd(num, den) divides g, so cancelling it first keeps the denominator in range
            let g2 = Self.gcd(abs(num), g)
            let (den, o4) = (d / g).multipliedReportingOverflow(by: o.d / g2)
            return o4 ? nil : Frac(num / g2, den)
        }
        /// Product with cross-cancelled factors.
        func mul(_ o: Frac) -> Frac? {
            let g1 = Self.gcd(abs(n), o.d), g2 = Self.gcd(abs(o.n), d)
            let (num, o1) = (n / g1).multipliedReportingOverflow(by: o.n / g2), (den, o2) = (d / g2).multipliedReportingOverflow(by: o.d / g1)
            return o1 || o2 ? nil : Frac(num, den)
        }
        func div(_ o: Frac) -> Frac? { o.n == 0 ? nil : Frac(o.d, o.n).flatMap { mul($0) } }
        var text: String { d == 1 ? "\(n)" : "\(n)/\(d)" }
        var mixed: String? {
            guard d != 1, abs(n) > d else { return nil }
            return "\(n / d) \(abs(n % d))/\(d)"
        }
    }

    private enum Tok: Equatable {
        case int(Int), dec(Int, Int), frac(Int, Int), op(Character), open, close, overflow
        /// An integer, a decimal or a fraction literal with more digits than the exact parser takes.
        case wideInt, wideDec, wideFrac

        var isInt: Bool { if case .int = self { return true }; return self == .wideInt }
        var isFrac: Bool { if case .frac = self { return true }; return self == .wideFrac }
        var isWide: Bool { self == .wideInt || self == .wideDec || self == .wideFrac }
        var isOperator: Bool { if case .op = self { return true }; return false }
    }
    private struct Lexeme { let tok: Tok, text: String }
    private enum Fail: Error { case bad, zero, overflow }

    public func evaluate(_ query: String, context: Context) async -> [AlfredItem]? {
        var q = ToolSupport.normalize(query)
        var explicit = false
        for prefix in ["fraction ", "frac ", "simplify ", "reduce "] where q.hasPrefix(prefix) { q = String(q.dropFirst(prefix.count)); explicit = true }
        for suffix in [" to a fraction", " as a fraction", " to fraction", " as fraction", " in fractions", " in fraction", " to fractions"] where q.hasSuffix(suffix) {
            q = String(q.dropLast(suffix.count)); explicit = true
        }
        if q.range(of: #"^\(?\d+/\d+ of "#, options: .regularExpression) != nil { q = q.replacingOccurrences(of: " of ", with: " * "); explicit = true }
        // spaced division keeps the math tool's left-to-right reading unless both sides are (signed) fractions or one is a mixed number
        if !explicit, q.contains(" / ") || q.contains("÷"),
           q.range(of: #"(?<![\d/])\(?(?:- ?)?(?:\d+ )?\d+/\d+\)? ?[/÷] ?\(?(?:- ?)?(?:\d+ )?\d+/\d+\)?(?![\d/])"#, options: .regularExpression) == nil,
           q.range(of: #"(?<![\d/])\(?(?:- ?)?\d+ \d+/\d+\)? ?[/÷]|[/÷] ?\(?(?:- ?)?\d+ \d+/\d+(?![\d/])"#, options: .regularExpression) == nil { return nil }
        let wantsDecimalInput = explicit
        if context.settings.decimalSeparator == "," {
            guard !q.contains(".") else { return nil }   // "." is a thousands separator here; leave it to the math tool
            q = q.replacingOccurrences(of: ",", with: ".")
        }
        guard q.count <= 200, let lexemes = Self.lex(q), !lexemes.isEmpty else { return nil }
        let toks = lexemes.map(\.tok)
        if explicit, toks.contains(where: \.isWide) { return nil }
        let fracLiterals = toks.filter(\.isFrac).count
        guard explicit || fracLiterals >= 2 || (fracLiterals >= 1 && Self.hasMixed(toks)) else { return nil }
        let s = context.settings, str = context.strings
        do {
            var parser = Parser(toks: toks)
            let result = try parser.parseAll()
            // a sum with a decimal or scientific-notation operand shows the plain number, with its fractions still grouped
            if !explicit, !Self.hasMixed(toks), Self.isSumWithDecimal(toks) {
                let shown = ToolSupport.show(result.value, s)
                return [.value(title: shown, copy: shown, raw: ToolSupport.rawValue(result.value, s), strings: str)]
            }
            return Self.rows(result, toks, wantsDecimalInput, s, str)
        } catch Fail.zero { return [ToolSupport.divisionByZero(str)] }
        catch Fail.overflow {
            if explicit { return [ToolSupport.invalidInput(str)] }
            // without a division between terms, an "x" or a mixed number, the math tool reads the query the same way ungrouped
            guard q.contains(" x ") || toks.contains(.op("/")) || Self.hasMixed(toks) else { return nil }
            return Self.groupedMathText(lexemes, s).flatMap { MathTool().result(for: $0, context: context) }
        }
        catch { return nil }
    }

    /// The query for the math tool with every fraction and mixed number in parentheses and `x` as `*`; nil when it is not in the fraction grammar.
    private static func groupedMathText(_ lexemes: [Lexeme], _ s: Settings) -> String? {
        var out = "", previous: Tok?
        for (i, lexeme) in lexemes.enumerated() {
            let tok = lexeme.tok
            let afterOperand = previous.map { !$0.isOperator && $0 != .open } ?? false
            let completesMixed = tok.isFrac && (previous?.isInt ?? false)
            switch tok {
            case .op(let o):
                guard afterOperand || o == "-" else { return nil }
                out.append(o)
            case .close:
                guard afterOperand else { return nil }
                out.append(")")
            default:
                guard !afterOperand || completesMixed else { return nil }
                if tok == .open { out.append("(") }
                else if completesMixed { out += "+\(lexeme.text))" }
                else if tok.isFrac { out += "(\(lexeme.text))" }
                else if tok.isInt, i + 1 < lexemes.count, lexemes[i + 1].tok.isFrac { out += "(\(lexeme.text)" }
                else { out += lexeme.text }
            }
            previous = tok
        }
        return s.decimalSeparator == "," ? out.replacingOccurrences(of: ".", with: ",") : out
    }

    private static func rows(_ f: Frac, _ toks: [Tok], _ decimalInput: Bool, _ s: Settings, _ str: Strings) -> [AlfredItem] {
        func item(_ title: String, _ sub: String, copy: String, raw: String) -> AlfredItem {
            var i = AlfredItem.value(title: title, copy: copy, raw: raw, strings: str); i.subtitle = sub; return i
        }
        var items = [item(f.text, ToolSupport.tr(str, "frac_simplest", "Simplest form"), copy: f.text, raw: f.text)]
        if let m = f.mixed { items.append(item(m, ToolSupport.tr(str, "frac_mixed", "Mixed number"), copy: m, raw: m)) }
        if f.d != 1 {
            let v = f.value
            items.append(item(ToolSupport.show(v, s), ToolSupport.tr(str, "frac_decimal", "Decimal"), copy: ToolSupport.show(v, s), raw: ToolSupport.rawValue(v, s)))
        }
        let signed = toks.count == 2 && toks[0] == .op("-")
        let lone = signed ? toks[1] : toks.first
        if decimalInput, toks.count == (signed ? 2 : 1), case .dec? = lone, let a = approximate(f.value, maxDen: 1_000), a != f, a.d != 1 {
            items.append(item("≈ " + a.text, ToolSupport.tr(str, "frac_approx", "Closest simple fraction"), copy: a.text, raw: a.text))
        }
        return items
    }

    /// Best rational approximation with a denominator up to maxDen, within a relative error of 1e-5.
    static func approximate(_ x: Double, maxDen: Int) -> Frac? {
        guard x.isFinite, x != 0 else { return nil }
        var (h0, h1, k0, k1) = (0.0, 1.0, 1.0, 0.0)
        var r = abs(x)
        for _ in 0..<32 {
            let a = r.rounded(.down)
            let h2 = a * h1 + h0, k2 = a * k1 + k0
            guard k2 <= Double(maxDen), h2 < 9e15 else { break }
            (h0, h1, k0, k1) = (h1, h2, k1, k2)
            if abs(abs(x) - h1 / k1) <= abs(x) * 1e-5 { return Frac(Int(h1) * (x < 0 ? -1 : 1), Int(k1)) }
            let frac = r - a
            if frac < 1e-12 { break }
            r = 1 / frac
        }
        return nil
    }

    private static func hasMixed(_ t: [Tok]) -> Bool {
        for i in 0..<max(t.count - 1, 0) where t[i].isInt && t[i + 1].isFrac { return true }
        return false
    }

    /// True when the tokens hold a decimal or scientific-notation number and a binary + or -.
    private static func isSumWithDecimal(_ toks: [Tok]) -> Bool {
        let hasDecimal = toks.contains { if case .dec = $0 { return true }; return $0 == .overflow }
        return hasDecimal && zip(toks, toks.dropFirst()).contains { left, right in
            guard right == .op("+") || right == .op("-") else { return false }
            if case .op = left { return false }
            return left != .open
        }
    }

    /// Splits into numbers, adjacent "a/b" fraction literals (no spaces), operators and parentheses; nil on anything else.
    private static func lex(_ q: String) -> [Lexeme]? {
        let c = Array(q)
        var i = 0, start = 0, out: [Lexeme] = []
        func emit(_ tok: Tok) { out.append(Lexeme(tok: tok, text: String(c[start..<i]))) }
        func digits() -> String { var t = ""; while i < c.count, c[i].isASCII, c[i].isNumber { t.append(c[i]); i += 1 }; return t }
        // a trailing "e-5" scales n/d by a power of ten; a result past Int is an overflow token
        func exponent(_ n: Int, _ d: Int) -> Tok? {
            guard i + 1 < c.count, c[i] == "e" else { return nil }
            var j = i + 1, negative = false
            if j < c.count, c[j] == "-" || c[j] == "+" { negative = c[j] == "-"; j += 1 }
            let start = j
            while j < c.count, c[j].isASCII, c[j].isNumber { j += 1 }
            guard j > start else { return nil }
            if j - start > 4 { i = j; return .overflow }
            guard let e = Int(String(c[start..<j])) else { return nil }
            i = j
            if n == 0 { return .dec(0, 1) }
            let common = Frac.gcd(n, d)
            var (scaled, opposite) = negative ? (d / common, n / common) : (n / common, d / common)
            for factor in [2, 5] {
                var power = e
                while power > 0, opposite.isMultiple(of: factor) {
                    opposite /= factor
                    power -= 1
                }
                for _ in 0..<power {
                    let (value, overflow) = scaled.multipliedReportingOverflow(by: factor)
                    if overflow { return .overflow }
                    scaled = value
                }
            }
            return negative ? .dec(opposite, scaled) : .dec(scaled, opposite)
        }
        while i < c.count {
            let ch = c[i]
            if ch == " " { i += 1; continue }
            start = i
            if ch.isASCII, ch.isNumber || ch == "." {
                let whole = digits()
                if i < c.count, c[i] == "." {
                    i += 1
                    let frac = digits()
                    guard !(whole.isEmpty && frac.isEmpty) else { return nil }
                    guard (whole + frac).drop(while: { $0 == "0" }).count <= 15, frac.count <= 18, let n = Int(whole + frac), let d = Int("1" + String(repeating: "0", count: frac.count)) else {
                        _ = exponent(1, 1)
                        emit(.wideDec); continue
                    }
                    let tok = exponent(n, d) ?? .dec(n, d)
                    emit(tok); continue
                }
                let n = whole.count <= 15 ? Int(whole) : nil
                if let scaled = exponent(n ?? 1, 1) { emit(n == nil ? .wideDec : scaled); continue }
                if i + 1 < c.count, c[i] == "/", c[i + 1].isASCII, c[i + 1].isNumber {
                    i += 1
                    let d = Int(digits())
                    if i + 1 < c.count, c[i] == "/", c[i + 1].isASCII, c[i + 1].isNumber { return nil }   // a date such as 1/2/2026
                    if let n, let d { emit(.frac(n, d)) } else { emit(.wideFrac) }
                } else { emit(n.map { .int($0) } ?? .wideInt) }
                continue
            }
            switch ch {
            case "x" where !(i > 0 && c[i - 1] == " " && i + 1 < c.count && c[i + 1] == " "): return nil   // "0x10" is not a product
            case "+", "-", "*", "x", "×", "÷", "/": emit(.op(ch == "x" || ch == "×" ? "*" : ch == "÷" ? "/" : ch))
            case "(": emit(.open)
            case ")": emit(.close)
            default: return nil
            }
            i += 1
        }
        return out
    }

    private struct Parser {
        let toks: [Tok]
        var pos = 0
        var depth = 0
        init(toks: [Tok]) { self.toks = toks }

        mutating func parseAll() throws -> Frac {
            let v = try expr()
            guard pos == toks.count else { throw Fail.bad }
            return v
        }
        mutating func expr() throws -> Frac {
            var v = try term()
            while pos < toks.count, case .op(let o) = toks[pos], o == "+" || o == "-" {
                pos += 1
                guard let r = v.add(try term(), o == "+" ? 1 : -1) else { throw Fail.overflow }
                v = r
            }
            return v
        }
        mutating func term() throws -> Frac {
            var v = try unary()
            while pos < toks.count, case .op(let o) = toks[pos], o == "*" || o == "/" {
                pos += 1
                let rhs = try unary()
                if o == "/" {
                    if rhs.n == 0 { throw Fail.zero }
                    guard let r = v.div(rhs) else { throw Fail.overflow }
                    v = r
                } else {
                    guard let r = v.mul(rhs) else { throw Fail.overflow }
                    v = r
                }
            }
            return v
        }
        mutating func unary() throws -> Frac {
            depth += 1; defer { depth -= 1 }
            guard depth < 64 else { throw Fail.bad }
            if pos < toks.count, case .op("-") = toks[pos] {
                pos += 1
                let v = try unary()
                guard let r = Frac(-v.n, v.d) else { throw Fail.overflow }
                return r
            }
            return try primary()
        }
        mutating func primary() throws -> Frac {
            guard pos < toks.count else { throw Fail.bad }
            let t = toks[pos]; pos += 1
            switch t {
            case .int(let n):
                if pos < toks.count, toks[pos] == .wideFrac { throw Fail.overflow }
                if pos < toks.count, case .frac(let a, let b) = toks[pos] {
                    pos += 1
                    guard b != 0 else { throw Fail.zero }
                    let (w, o1) = n.multipliedReportingOverflow(by: b), (num, o2) = w.addingReportingOverflow(a)
                    guard !o1, !o2, let f = Frac(num, b) else { throw Fail.overflow }
                    return f
                }
                guard let f = Frac(n, 1) else { throw Fail.overflow }
                return f
            case .dec(let n, let d): guard let f = Frac(n, d) else { throw Fail.overflow }; return f
            case .overflow, .wideInt, .wideDec, .wideFrac: throw Fail.overflow
            case .frac(let a, let b): guard b != 0 else { throw Fail.zero }; guard let f = Frac(a, b) else { throw Fail.overflow }; return f
            case .open:
                depth += 1; defer { depth -= 1 }
                guard depth < 64 else { throw Fail.bad }
                let v = try expr()
                guard pos < toks.count, toks[pos] == .close else { throw Fail.bad }
                pos += 1
                return v
            default: throw Fail.bad
            }
        }
    }
}
