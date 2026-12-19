import Foundation

/// Day and clock words of the built-in languages, mapped to the English words the date parser understands.
enum TimeLocale {
    private static let words: [String: [String: String]] = [
        "sv": ["imorgon": "tomorrow", "igår": "yesterday", "igar": "yesterday", "idag": "today", "nu": "now"],
        "es": ["mañana": "tomorrow", "manana": "tomorrow", "ayer": "yesterday", "hoy": "today", "ahora": "now"],
    ]

    /// Replaces whole localized words in a lowercased query with their English equivalents.
    static func normalize(_ query: String, language: String) -> String {
        let code = String(language.lowercased().prefix(2))
        guard let table = words[code] else { return query }
        var out = query
        for (word, english) in table {
            let pattern = "(?<![\\p{L}\\p{M}])" + NSRegularExpression.escapedPattern(for: word) + "(?![\\p{L}\\p{M}])"
            out = out.replacingOccurrences(of: pattern, with: english, options: .regularExpression)
        }
        return out
    }
}
