import Foundation

/// Rewrites a fraction query the exact parser cannot take so the math tool divides whole fractions: "1/2 / 1/4 + 1k" becomes "(1/2) / (1/4) + 1k".
struct FractionGrouping {
    private enum Kind: Equatable {
        case whole, fraction, mixed, operand, word, op, open
        /// `call` is true when the parentheses hold a function's argument.
        case close(call: Bool)
    }
    /// A piece of the query with the spaces before it.
    private struct Item { var kind: Kind, text: String, spaces: String }

    private let chars: [Character]
    private let settings: Settings
    private let ofMultiplies: Bool
    private var pos = 0
    private var items: [Item] = []
    private var calls: [Bool] = []
    private var multipliesWithX = false

    /// The query for the math tool, or nil when it reads the original the same way.
    static func rewrite(_ query: String, settings: Settings, ofMultiplies: Bool) -> String? {
        var grouping = FractionGrouping(query, settings, ofMultiplies)
        return grouping.rewritten(spacedDivision: query.range(of: #"\s/\s|÷"#, options: .regularExpression) != nil)
    }

    private init(_ query: String, _ settings: Settings, _ ofMultiplies: Bool) {
        chars = Array(query)
        self.settings = settings
        self.ofMultiplies = ofMultiplies
    }

    private mutating func rewritten(spacedDivision: Bool) -> String? {
        while scanItem() {}
        guard items.contains(where: { $0.kind == .fraction || $0.kind == .mixed }) else { return nil }
        let divides = items.indices.contains(where: dividesFractions)
        // a term with a spaced division and one plain side reads left to right, but a mixed number is always one value
        let leftToRight = divides || !spacedDivision ? [] : termsWithSpacedDivision()
        guard multipliesWithX || divides || items.contains(where: { $0.kind == .mixed }) else { return nil }
        var out = ""
        for (i, item) in items.enumerated() {
            let isFraction = item.kind == .fraction || item.kind == .mixed
            // a fraction straight after another operand is not a product
            if isFraction, i > 0, endsOperand(items[i - 1].kind) { return nil }
            out += item.spaces
            if item.kind == .mixed || (isFraction && !leftToRight.contains(i)) {
                // "5% 1/2" is modulo, while "5% (1/2)" would be a percent
                let head = out.trimmingCharacters(in: .whitespaces)
                if head.hasSuffix("%") { out = head.dropLast() + " % " }
                out += "(" + item.text + ")"
            } else { out += item.text }
        }
        return out
    }

    /// The items of every sum term, within its parentheses, that holds a spaced division.
    private func termsWithSpacedDivision() -> Set<Int> {
        var terms: [[Int]] = [[]], open = [0], divided: Set<Int> = []
        for (i, item) in items.enumerated() {
            if case .close = item.kind {
                if open.count > 1 { open.removeLast() }
                continue
            }
            if item.kind == .op, item.text == "+" || item.text == "-", i > 0, endsOperand(items[i - 1].kind) || items[i - 1].text == "%" {
                terms.append([])
                open[open.count - 1] = terms.count - 1
                continue
            }
            let term = open[open.count - 1]
            terms[term].append(i)
            let spaced = item.text == "/" && !item.spaces.isEmpty && i + 1 < items.count && !items[i + 1].spaces.isEmpty
            if item.kind == .op, spaced || item.text == "÷" { divided.insert(term) }
            if item.kind == .open {
                terms.append([])
                open.append(terms.count - 1)
            }
        }
        return Set(divided.flatMap { terms[$0] })
    }

    private func endsOperand(_ kind: Kind) -> Bool {
        switch kind {
        case .op, .open: return false
        default: return true
        }
    }

    /// True when the item at `index` divides a fraction by a fraction, or has a mixed number on either side.
    private func dividesFractions(at index: Int) -> Bool {
        guard items[index].kind == .op, items[index].text == "/" || items[index].text == "÷" else { return false }
        let left = items[..<index].last { $0.kind != .close(call: false) }?.kind
        let right = items[(index + 1)...].first { $0.kind != .open && $0.text != "-" && $0.text != "+" }?.kind
        return left == .mixed || right == .mixed || (left == .fraction && right == .fraction)
    }

    private func char(_ index: Int) -> Character? { chars.indices.contains(index) ? chars[index] : nil }
    private func isDigit(_ index: Int) -> Bool { char(index).map { $0.isASCII && $0.isNumber } ?? false }

    /// Appends the next item; false at the end of the query.
    private mutating func scanItem() -> Bool {
        let from = pos
        while let c = char(pos), c.isWhitespace { pos += 1 }
        let spaces = String(chars[from..<pos])
        guard let c = char(pos) else { return false }
        let start = pos
        if isDigit(pos) || c == "." || c == "," {
            scanNumber(spaces)
            return true
        }
        pos += 1
        if c.isLetter {
            while let next = char(pos), next.isLetter { pos += 1 }
            let word = String(chars[start..<pos]).lowercased()
            let spaced = !spaces.isEmpty && (char(pos)?.isWhitespace ?? false)
            if spaced, word == "x" || (word == "of" && ofMultiplies && items.last?.text != "%") {
                multipliesWithX = true
                items.append(Item(kind: .op, text: "*", spaces: spaces))
            } else {
                items.append(Item(kind: word == "of" ? .op : .word, text: String(chars[start..<pos]), spaces: spaces))
            }
            return true
        }
        if c == "*", char(pos) == "*" { pos += 1 }
        var kind = Kind.op
        if c == "(" {
            calls.append(items.last?.kind == .word)
            kind = .open
        } else if c == ")" { kind = .close(call: calls.popLast() ?? false) }
        items.append(Item(kind: kind, text: String(chars[start..<pos]), spaces: spaces))
        return true
    }

    /// Appends the number, fraction or mixed number at `pos`.
    private mutating func scanNumber(_ spaces: String) {
        let start = pos
        if char(pos) == "0", char(pos + 1) == "x" || char(pos + 1) == "X", char(pos + 2)?.isHexDigit ?? false {
            pos += 2
            while let c = char(pos), c.isASCII, c.isHexDigit { pos += 1 }
            items.append(Item(kind: .operand, text: String(chars[start..<pos]), spaces: spaces))
            return
        }
        var parts = [scanDigits()]
        while char(pos) == "/", isDigit(pos + 1) {
            pos += 1
            parts.append(scanDigits())
        }
        let isWhole = parts.allSatisfy { NumberFormat.normalizedDigits($0, settings: settings).map { !$0.contains(".") } ?? false }
        let tight = followsPower() || bindsTighter(at: pos)
        var kind = Kind.operand
        if isWhole, !tight, parts.count <= 2 { kind = parts.count == 2 ? .fraction : .whole }
        if parts.count == 1, char(pos) == "e" || char(pos) == "E" { scanExponent() }
        let text = String(chars[start..<pos])
        if kind == .fraction, let whole = items.last, whole.kind == .whole {
            items[items.count - 1] = Item(kind: .mixed, text: whole.text + "+" + text, spaces: whole.spaces)
        } else { items.append(Item(kind: kind, text: text, spaces: spaces)) }
    }

    private mutating func scanDigits() -> String {
        let start = pos
        while isDigit(pos) || char(pos) == "." || char(pos) == "," { pos += 1 }
        return String(chars[start..<pos])
    }

    private mutating func scanExponent() {
        var end = pos + 1
        if char(end) == "+" || char(end) == "-" { end += 1 }
        guard isDigit(end) else { return }
        while isDigit(end) { end += 1 }
        pos = end
    }

    /// True when the operand at the end of `items` is a power's exponent, signed or not.
    private func followsPower() -> Bool {
        let before = items.last { $0.text != "-" && $0.text != "+" }?.text
        return before == "^" || before == "**"
    }

    /// True when what follows a number applies to it before a division does: a glued letter, a power, a factorial or a percent.
    private func bindsTighter(at index: Int) -> Bool {
        if char(index)?.isLetter ?? false { return true }
        var next = index
        while let c = char(next), c.isWhitespace { next += 1 }
        guard let c = char(next) else { return false }
        return c == "^" || c == "!" || (c == "*" && char(next + 1) == "*") || MathParser.percentFollows(chars, at: next)
    }
}
