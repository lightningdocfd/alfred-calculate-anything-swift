/// Byte checks that rule out work a query cannot need.
extension String {
    var isPlainASCII: Bool { utf8.allSatisfy { $0 < 0x80 } }

    /// False only for ASCII text with no letter, quote or "$", which names no unit, coin or currency.
    var mayNameUnit: Bool {
        utf8.contains { $0 >= 0x80 || (UInt8(ascii: "a")...UInt8(ascii: "z")).contains($0 | 0x20) || $0 == UInt8(ascii: "\"") || $0 == UInt8(ascii: "'") || $0 == UInt8(ascii: "$") }
    }

    /// False only for ASCII text that cannot spell lakh, lac or crore.
    var mayNameIndianMultiplier: Bool {
        guard isPlainASCII else { return true }
        let lower = utf8.map { $0 | 0x20 }
        return lower.indices.dropLast(2).contains { i in
            (lower[i] == UInt8(ascii: "l") && lower[i + 1] == UInt8(ascii: "a") && (lower[i + 2] == UInt8(ascii: "c") || lower[i + 2] == UInt8(ascii: "k")))
                || (lower[i] == UInt8(ascii: "r") && lower[i + 1] == UInt8(ascii: "o") && lower[i + 2] == UInt8(ascii: "r"))
        }
    }

    /// False only for ASCII text that holds none of the lower-case `words` in any letter case.
    func mayContain(_ words: StaticString...) -> Bool {
        guard isPlainASCII else { return true }
        let text = utf8.map { (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains($0) ? $0 | 0x20 : $0 }
        return words.contains { word in
            word.withUTF8Buffer { needle in
                text.count >= needle.count && (0...(text.count - needle.count)).contains { start in
                    needle.indices.allSatisfy { text[start + $0] == needle[$0] }
                }
            }
        }
    }

    /// False only for ASCII text with no letter that holds an arithmetic sign no date or timestamp uses.
    var mayBeTime: Bool {
        utf8.contains { $0 >= 0x80 || (UInt8(ascii: "a")...UInt8(ascii: "z")).contains($0 | 0x20) } || !mayContain("*", "(", ")", "^", "%", "=", "!")
    }
}
