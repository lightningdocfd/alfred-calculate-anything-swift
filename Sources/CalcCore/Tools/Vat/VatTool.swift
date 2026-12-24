import Foundation

/// VAT amounts at the configured rate or one given in the query: "vat 100", "100 vat", "121 with vat", "100 + vat", "vat 100 at 21%", "100 vat 5".
struct VatTool: Tool {
    let name = "vat"
    init() {}

    private enum Mode { case all, plus, minus, inclusive, exclusive }

    /// One row for a sign or with/without; all rows for incl/excl, led by the row that fits the price.
    private static func mode(for word: String) -> Mode {
        switch word.lowercased() {
        case "+", "plus", "with": return .plus
        case "-", "minus", "without": return .minus
        case "incl", "incl.", "inc", "inc.": return .inclusive
        case "excl", "excl.", "exc", "ex": return .exclusive
        default: return .all
        }
    }

    func evaluate(_ query: String, context: Context) async -> [AlfredItem]? {
        guard query.mayContain("vat") else { return nil }
        let q = ToolSupport.normalize(query)
        var mode = Mode.all
        let n = "(\(ToolSupport.number))"
        var amountText: String?
        var rateText: String?
        // optional per-query rate: "5", "5%", "at 5%", "@ 5", "rate 5", "at -10%"
        let rate = "(?:\\s+(?:at|@|rate|rate of)?\\s*(\(ToolSupport.signedNumber))\\s*%?)?"

        if q == "vat" { return [Self.hint(context)] }
        let plusPattern = "\(n)\\s*(\\+|plus|with|incl\\.?|inc\\.?)\\s*vat\(rate)"
        let minusPattern = "\(n)\\s*(-|minus|without|excl\\.?|exc|ex)\\s*vat\(rate)"
        // "vat 100 + vat 5%" reads as "100 + vat 5%"
        var body = q.hasPrefix("vat ") ? String(q.dropFirst(4)) : q
        // a negative amount is invalid; "-0" is zero
        if q.hasPrefix("vat "), let g = ToolSupport.match("-\\s*(\(ToolSupport.number))((?:[\\s+-].*)?)", in: body) {
            guard NumberFormat.parse(g[0], settings: context.settings) == 0 else { return [ToolSupport.invalidInput(context.strings)] }
            body = g[0] + g[1]
        }
        if let g = ToolSupport.match(plusPattern, in: body) ?? ToolSupport.match(minusPattern, in: body) {
            amountText = g[0]; mode = Self.mode(for: g[1]); rateText = g[2].isEmpty ? nil : g[2]
        } else if q.hasPrefix("vat ") {
            let rest = body
            let words = "\\+|-|plus|minus|with|without|incl\\.?|excl\\.?|inc\\.?|exc|ex"
            let pattern = "\(n)(?:\\s*(\(words))?\\s*(?:of\\s+)?(?:vat)?)?"
            if let g = ToolSupport.match(pattern, in: rest) {
                amountText = g[0]
                if [.inclusive, .exclusive].contains(Self.mode(for: g[1])) { mode = Self.mode(for: g[1]) }
            } else if let g = ToolSupport.match("\(n)(?:\\s*(\(words))(\\s*)|\\s+)(?:(?:at|@|rate|rate of)\\s*)?(\(ToolSupport.signedNumber))\\s*%?", in: rest), !g[3].isEmpty {
                amountText = g[0]; rateText = g[3]
                // "vat 100 - 21%" picks one direction, as "vat 100 - vat 21%" does; a sign glued to the rate ("-21%") is the rate's sign
                let glued = (g[1] == "+" || g[1] == "-") && g[2].isEmpty
                if glued { rateText = g[1] == "-" ? "-" + g[3] : g[3] } else if !g[1].isEmpty { mode = Self.mode(for: g[1]) }
            } else { return nil }
        } else if let g = ToolSupport.match("\(n)\\s*vat\(rate)", in: q) {
            amountText = g[0]; rateText = g[1].isEmpty ? nil : g[1]
        }
        guard let text = amountText, let amount = NumberFormat.parse(text, settings: context.settings) else { return nil }

        let str = context.strings
        var p = context.settings.vatPercentage.isFinite && context.settings.vatPercentage > -100 ? context.settings.vatPercentage : 16
        if let r = rateText {
            guard let v = NumberFormat.parse(r, settings: context.settings), v.isFinite, v > -100, v <= 1_000 else { return [ToolSupport.invalidInput(str)] }
            p = v
        }
        let product = amount * p
        let vat = product.isFinite ? product / 100 : amount * (p / 100)
        let plus = amount + vat
        let minus = amount / (1 + p / 100)
        // an amount that includes VAT contains rate / (100 + rate) of it
        let inclusiveVat = product.isFinite ? product / (100 + p) : amount * (p / (100 + p))
        let shownVat = mode == .inclusive ? inclusiveVat : vat
        // only the rows the query shows must be finite
        let shown: [Double] = switch mode {
        case .plus: [plus]
        case .minus: [minus]
        default: [shownVat, plus, minus]
        }
        guard shown.allSatisfy({ $0.isFinite }) else { return [ToolSupport.invalidInput(str)] }
        // one precision for every figure so the amounts agree with each other
        let s = ToolSupport.displaySettings([amount] + shown, context.settings)
        var pct = NumberFormat.plain(p, decimals: 4) + "%"
        if context.settings.decimalSeparator != "." { pct = pct.replacingOccurrences(of: ".", with: String(context.settings.decimalSeparator)) }
        let a = ToolSupport.show(amount, s)

        func row(_ title: String, _ subtitle: String, _ value: Double) -> AlfredItem {
            AlfredItem(title: title, subtitle: subtitle, arg: ToolSupport.show(value, s),
                       mods: .init(cmd: .init(arg: ToolSupport.rawValue(value, s), subtitle: ToolSupport.tr(str, "copy_raw", "Action this item to copy the amount with no format"))))
        }
        let vatRow = row(String(format: ToolSupport.tr(str, "vat_result", "VAT of %@ = %@"), a, ToolSupport.show(shownVat, s)),
                         String(format: ToolSupport.tr(str, "vat_subtitle", "VAT of %@"), pct), shownVat)
        let plusRow = row(String(format: ToolSupport.tr(str, "vat_plus", "%@ plus VAT = %@"), a, ToolSupport.show(plus, s)),
                          String(format: ToolSupport.tr(str, "vat_subtitle", "VAT of %@"), pct), plus)
        let minusRow = row(String(format: ToolSupport.tr(str, "vat_minus", "%@ minus VAT = %@"), a, ToolSupport.show(minus, s)),
                           String(format: ToolSupport.tr(str, "vat_minus_subtitle", "%@ minus %@ of VAT"), a, pct), minus)
        switch mode {
        case .all: return [vatRow, plusRow, minusRow]
        case .plus: return [plusRow]
        case .minus: return [minusRow]
        case .inclusive: return [minusRow, vatRow, plusRow]
        case .exclusive: return [plusRow, vatRow, minusRow]
        }
    }

    private static func hint(_ c: Context) -> AlfredItem {
        AlfredItem(title: "...", subtitle: ToolSupport.tr(c.strings, "vat_empty", "Enter a value to process"), arg: "", valid: false)
    }
}
