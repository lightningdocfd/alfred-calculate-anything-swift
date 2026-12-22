import Foundation

/// Translatable UI strings, loaded from a language pack (JSON); falls back to the key.
public struct Strings: Sendable {
    private let table: [String: String]
    public init(_ table: [String: String]) { self.table = table }
    public subscript(key: String) -> String { table[key] ?? key }

    public static let en = Strings(LanguagePacks.en)

    /// Pack for a code such as "es_ES", "es-es" or "es"; missing keys and unknown languages fall back to English.
    public static func load(_ code: String) -> Strings {
        let wanted = code.lowercased().replacingOccurrences(of: "-", with: "_")
        // English has no JSON pack, so it and unknown codes miss the lookup below
        let codes = (["en_EN"] + LanguagePacks.json.keys).sorted()
        let key = codes.first { $0.lowercased() == wanted }
            ?? codes.first { $0.lowercased().hasPrefix(wanted + "_") && !wanted.isEmpty }
        guard let key, let json = LanguagePacks.json[key] else { return .en }
        return Strings(LanguagePacks.en.merging(decode(json)) { _, new in new })
    }

    static func decode(_ json: String) -> [String: String] {
        (try? JSONDecoder().decode([String: String].self, from: Data(json.utf8))) ?? [:]
    }
}
