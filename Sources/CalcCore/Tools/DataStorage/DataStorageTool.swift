import Foundation

/// Converts between storage sizes: decimal SI (kB, MB, ...) and binary (KiB, MiB, ...), plus bits.
public struct DataStorageTool: Tool {
    public let name = "datastorage"
    public init() {}

    private struct Unit { let label: String; let bytes: Double }

    private static let units: [String: Unit] = {
        var u: [String: Unit] = [
            "b": Unit(label: "B", bytes: 1),
            "bit": Unit(label: "bit", bytes: 0.125),
        ]
        let si = [("k", "kilo", "kB"), ("m", "mega", "MB"), ("g", "giga", "GB"), ("t", "tera", "TB"),
                  ("p", "peta", "PB"), ("e", "exa", "EB"), ("z", "zetta", "ZB"), ("y", "yotta", "YB")]
        let bin = [("ki", "kibi", "KiB"), ("mi", "mebi", "MiB"), ("gi", "gibi", "GiB"), ("ti", "tebi", "TiB"),
                   ("pi", "pebi", "PiB"), ("ei", "exbi", "EiB"), ("zi", "zebi", "ZiB"), ("yi", "yobi", "YiB")]
        let siBits = ["kbit", "Mbit", "Gbit", "Tbit", "Pbit", "Ebit", "Zbit", "Ybit"]
        let binBits = ["Kibit", "Mibit", "Gibit", "Tibit", "Pibit", "Eibit", "Zibit", "Yibit"]
        for (i, (sym, word, label)) in si.enumerated() {
            let bits = Unit(label: siBits[i], bytes: pow(1000, Double(i + 1)) / 8)
            u[sym + "bit"] = bits; u[word + "bit"] = bits; u[word + "bits"] = bits
            // lowercase "mb" is always megabyte; "mbit" is the unambiguous megabit

            let unit = Unit(label: label, bytes: pow(1000, Double(i + 1)))
            u[sym + "b"] = unit; u[word + "byte"] = unit; u[word + "bytes"] = unit
            u[word + "s"] = unit; u[word] = unit
        }
        for (i, (sym, word, label)) in bin.enumerated() {
            let bits = Unit(label: binBits[i], bytes: pow(1024, Double(i + 1)) / 8)
            u[sym + "bit"] = bits; u[word + "bit"] = bits; u[word + "bits"] = bits
            let unit = Unit(label: label, bytes: pow(1024, Double(i + 1)))
            u[sym + "b"] = unit; u[word + "byte"] = unit; u[word + "bytes"] = unit
            u[word + "s"] = unit; u[word] = unit
        }
        u["byte"] = u["b"]; u["bytes"] = u["b"]; u["bits"] = u["bit"]
        return u
    }()

    /// Case-exact spellings: Mb, Gb, Tb, Kb are bits; MB, GB, TB, kB, KB are bytes. All-lowercase "kb", "mb", "gb" stay bytes.
    private static let caseExact: [String: Unit] = {
        var d: [String: Unit] = [:]
        for (i, p) in ["k", "M", "G", "T", "P", "E", "Z", "Y"].enumerated() {
            let bits = Unit(label: ["kbit", "Mbit", "Gbit", "Tbit", "Pbit", "Ebit", "Zbit", "Ybit"][i], bytes: pow(1000, Double(i + 1)) / 8)
            let bytes = Unit(label: ["kB", "MB", "GB", "TB", "PB", "EB", "ZB", "YB"][i], bytes: pow(1000, Double(i + 1)))
            if p != "k" { d[p + "b"] = bits }
            d[p + "B"] = bytes
        }
        d["Kb"] = Unit(label: "kbit", bytes: 125); d["KB"] = d["kB"]
        for (i, p) in ["Ki", "Mi", "Gi", "Ti", "Pi", "Ei", "Zi", "Yi"].enumerated() {
            let size = pow(1024, Double(i + 1))
            d[p + "b"] = Unit(label: p + "bit", bytes: size / 8)
            d[p + "B"] = Unit(label: p + "B", bytes: size)
        }
        return d
    }()

    /// True for a case-explicit bit spelling (Mb, Gb, Tb, Kb and the binary Kib...Yib).
    private static func isCasedBits(_ key: String) -> Bool { caseExact[key]?.label.hasSuffix("bit") ?? false }

    /// Resolves one side; an all-lowercase "kb"/"mb"/... reads as bits when the other side is explicitly bits.
    private static func resolve(_ key: String, otherIsBits: Bool) -> Unit? {
        if let exact = caseExact[key] { return exact }
        let lower = key.lowercased()
        if otherIsBits, key == lower, key.count == 2, key.hasSuffix("b"), let bits = units[lower.dropLast() + "bit"] { return bits }
        return units[lower]
    }

    public func evaluate(_ query: String, context: Context) async -> [AlfredItem]? {
        let verdict = ScaleFormat.check(query)
        if verdict == .skip { return nil }
        let q = query.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let pattern = "(\(ToolSupport.signedNumber))\\s*([a-z]+)\\s*(?:(?:to|in|as|=)\\s*)?([a-z]+)"
        guard let g = ToolSupport.match(pattern, in: q),
              let from = Self.resolve(g[1], otherIsBits: Self.isCasedBits(g[2])), let to = Self.resolve(g[2], otherIsBits: Self.isCasedBits(g[1])) else { return nil }
        guard verdict == .ok, let amount = NumberFormat.parse(g[0], settings: context.settings) else {
            return verdict == .overflow || ScaleFormat.overflowing(g[0]) ? [ScaleFormat.invalid(context.strings)] : nil
        }
        var value = amount * from.bytes / to.bytes
        if !value.isFinite { value = amount * (from.bytes / to.bytes) }
        guard value.isFinite else { return [ScaleFormat.invalid(context.strings)] }
        var st = context.settings; st.decimals = max(st.decimals, 8)
        let shown = ScaleFormat.show(value, st)
        return [.value(title: "\(shown) \(to.label)", copy: shown, raw: ScaleFormat.raw(value, decimals: st.decimals), withUnit: "\(shown) \(to.label)", strings: context.strings)]
    }
}
