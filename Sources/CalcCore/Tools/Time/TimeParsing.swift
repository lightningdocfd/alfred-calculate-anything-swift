import Foundation

enum TimeUnit { case second, minute, hour, day, week, month, year, weekday }

struct TimeTerm { var amount: Double; var unit: TimeUnit }

/// A parsed instant; `wall` is the typed local wall-clock reading (y, m, d, h, mi) when no offset was given.
struct ParsedDate {
    var date: Date; var hasTime: Bool; var yearImplicit = false
    var wall: (y: Int, m: Int, d: Int, h: Int, mi: Int)?
}

/// Parses natural-language dates ("next friday", "2024-01-05 + 30 days", "31 December, 2021 18:00") in one zone.
struct DateParser {
    let zone: TimeZone
    let now: Date
    var decimalSeparator: Character = "."
    /// A repeated autumn time reads as its standard-time occurrence instead of the first.
    var prefersStandard = false

    init(zone: TimeZone, now: Date, decimalSeparator: Character = ".", prefersStandard: Bool = false) {
        self.zone = zone; self.now = now; self.decimalSeparator = decimalSeparator; self.prefersStandard = prefersStandard
    }

    func startOfDay(_ d: Date) -> Date { TimeCal.startOfDay(d, zone) }

    static let unitMap: [String: TimeUnit] = [
        "second": .second, "seconds": .second, "sec": .second, "secs": .second,
        "minute": .minute, "minutes": .minute, "min": .minute, "mins": .minute,
        "hour": .hour, "hours": .hour, "hr": .hour, "hrs": .hour,
        "day": .day, "days": .day, "week": .week, "weeks": .week, "wk": .week, "wks": .week,
        "month": .month, "months": .month, "year": .year, "years": .year, "yr": .year, "yrs": .year,
        "weekday": .weekday, "weekdays": .weekday, "workday": .weekday, "workdays": .weekday, "wd": .weekday,
        "business day": .weekday, "business days": .weekday, "working day": .weekday, "working days": .weekday,
    ]
    static let unitAlt = unitMap.keys.sorted { $0.count > $1.count }.joined(separator: "|")

    static let monthNames: [String: Int] = {
        let full = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
        var m: [String: Int] = [:]
        for (i, n) in full.enumerated() { m[n] = i + 1; m[String(n.prefix(3))] = i + 1 }
        m["sept"] = 9
        return m
    }()
    static let monthAlt = monthNames.keys.sorted { $0.count > $1.count }.joined(separator: "|")

    /// Fixed-date holidays as (month, day).
    static let holidays: [String: (Int, Int)] = [
        "christmas": (12, 25), "christmas day": (12, 25), "xmas": (12, 25), "christmas eve": (12, 24),
        "new year": (1, 1), "new years": (1, 1), "new year's": (1, 1), "new year's day": (1, 1), "new years day": (1, 1),
        "new year's eve": (12, 31), "new years eve": (12, 31), "halloween": (10, 31), "valentine's day": (2, 14),
        "valentines day": (2, 14),
    ]

    static let weekdayNames: [String: Int] = [
        "sunday": 1, "monday": 2, "tuesday": 3, "wednesday": 4, "thursday": 5, "friday": 6, "saturday": 7,
        "sun": 1, "mon": 2, "tue": 3, "tues": 3, "wed": 4, "thu": 5, "thur": 5, "thurs": 5, "fri": 6, "sat": 7,
    ]
    static let weekdayAlt = weekdayNames.keys.sorted { $0.count > $1.count }.joined(separator: "|")

    static let clockPattern = #"(?:[0-9]{1,2}(?::[0-9]{2}){1,2}\s*(?:am|pm|a\.m\.|p\.m\.)?|[0-9]{1,2}\s*(?:am|pm|a\.m\.|p\.m\.)|noon|midnight)"#

    /// "3pm", "15:00", "9:30 am", "noon" -> (hour, minute, second); a bare number is not a clock.
    static func parseClock(_ text: String) -> (Int, Int, Int)? {
        let t = text.trimmingCharacters(in: .whitespaces).lowercased()
        if t == "noon" { return (12, 0, 0) }
        if t == "midnight" { return (0, 0, 0) }
        guard let g = ToolSupport.match(#"([0-9]{1,2})(?::([0-9]{2}))?(?::([0-9]{2}))?\s*(am|pm|a\.m\.|p\.m\.)?"#, in: t) else { return nil }
        guard !g[3].isEmpty || !g[1].isEmpty else { return nil }
        guard var h = Int(g[0]) else { return nil }
        let m = Int(g[1]) ?? 0, s = Int(g[2]) ?? 0
        guard m < 60, s < 60 else { return nil }
        if !g[3].isEmpty {
            guard (1...12).contains(h) else { return nil }
            let pm = g[3].hasPrefix("p")
            h = (h % 12) + (pm ? 12 : 0)
        } else {
            guard !g[1].isEmpty, h < 24 else { return nil }
        }
        return (h, m, s)
    }

    func makeDate(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0, _ s: Int = 0, in z: TimeZone? = nil) -> Date? {
        guard (1...12).contains(mo), abs(y) <= 200_000, (1...TimeCal.daysInMonth(y, mo)).contains(d),
              (0..<24).contains(h), (0..<60).contains(mi), (0..<60).contains(s) else { return nil }
        var date = TimeCal.resolve(y, mo, d, h, mi, s, in: z ?? zone)
        // an ISO time without an offset passes this parser's own zone
        if prefersStandard, z == nil || z == zone { date = standardOccurrence(of: date) }
        return TimeCal.inRange(date) ? date : nil
    }

    /// The standard-time instant with the same clock reading as a daylight `date`, if the hour repeats.
    private func standardOccurrence(of date: Date) -> Date {
        let later = date.addingTimeInterval(3600)
        guard zone.isDaylightSavingTime(for: date), !zone.isDaylightSavingTime(for: later) else { return date }
        let first = TimeCal.civil(date, zone), second = TimeCal.civil(later, zone)
        return (first.d, first.h, first.mi) == (second.d, second.h, second.mi) ? later : date
    }

    func setClock(_ day: Date, _ clock: (Int, Int, Int)) -> Date? {
        let c = TimeCal.civil(day, zone)
        return makeDate(c.y, c.m, c.d, clock.0, clock.1, clock.2)
    }

    // MARK: terms

    /// A term amount: digits with an optional fraction after the decimal separator and an optional exponent.
    static func amountPattern(_ separator: Character) -> String {
        #"[0-9]+(?:"# + NSRegularExpression.escapedPattern(for: String(separator)) + #"[0-9]+)?(?:e[+-]?[0-9]{1,2})?"#
    }

    /// Compiled term regexes, one per decimal separator.
    private static let termRegexes: [Character: NSRegularExpression] = {
        var out: [Character: NSRegularExpression] = [:]
        for sep: Character in [".", ","] {
            let pattern = #"(?<![a-z0-9.])(?:(\+|-|plus|minus)\s*)?(?:((?:-\s*)?"# + amountPattern(sep) + #")\s*|(an?|one)\s+)("# + unitAlt + #")\b"#
            out[sep] = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
        }
        return out
    }()

    /// "3 days", "+2 weeks", "- 1 month", "an hour"; when `signed` the first term needs a sign and later unsigned terms take the last one, otherwise no term may have a sign.
    func parseTerms(_ text: String, signed: Bool) -> [TimeTerm]? {
        guard let re = Self.termRegexes[decimalSeparator == "," ? "," : "."] else { return nil }
        let ns = text as NSString
        let matches = re.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return nil }
        var terms: [TimeTerm] = []
        var pos = 0
        var lastSign: String?
        func gapOK(_ from: Int, _ to: Int) -> Bool {
            let gap = ns.substring(with: NSRange(location: from, length: to - from)).lowercased()
            return ToolSupport.match(#"[\s,]*(?:and[\s,]*)?"#, in: gap) != nil
        }
        for m in matches {
            guard gapOK(pos, m.range.location) else { return nil }
            pos = m.range.location + m.range.length
            func grp(_ i: Int) -> String { m.range(at: i).location == NSNotFound ? "" : ns.substring(with: m.range(at: i)).lowercased() }
            var sign = grp(1)
            if !signed, !sign.isEmpty { return nil }
            if signed, sign.isEmpty { guard let last = lastSign else { return nil }; sign = last }
            lastSign = sign
            let amount = grp(2).isEmpty ? 1.0 : Double(grp(2).filter { !$0.isWhitespace }.replacingOccurrences(of: ",", with: ".")) ?? 0
            guard let unit = Self.unitMap[grp(4)] else { return nil }
            terms.append(TimeTerm(amount: sign == "-" || sign == "minus" ? -amount : amount, unit: unit))
        }
        guard gapOK(pos, ns.length) else { return nil }
        return terms
    }

    /// True when the local civil day exists in the zone (a skipped day such as 2011-12-30 in Samoa does not).
    func dayExists(_ days: Int) -> Bool {
        let c = TimeCal.civilFromDays(days)
        let start = TimeCal.resolve(c.y, c.m, c.d, 0, 0, 0, in: zone)
        let got = TimeCal.civil(start, zone)
        return got.y == c.y && got.m == c.m && got.d == c.d
    }

    /// Moves over `count` existing weekdays (negative = backwards) on the civil calendar, keeping the clock time.
    private func addWeekdays(_ count: Int, to date: Date) -> Date? {
        if count == 0 { return date }
        let c = TimeCal.civil(date, zone)
        var days = TimeCal.daysFromCivil(c.y, c.m, c.d)
        let step = count < 0 ? -1 : 1
        var left = abs(count), guardSteps = abs(count) * 3 + 16
        while left > 0 {
            guard guardSteps > 0 else { return nil }
            guardSteps -= 1
            days += step
            if ((days % 7) + 11) % 7 % 6 != 0 && dayExists(days) { left -= 1 }
        }
        let t = TimeCal.civilFromDays(days)
        let frac = date.timeIntervalSince1970 - date.timeIntervalSince1970.rounded(.down)
        let result = TimeCal.resolve(t.y, t.m, t.d, c.h, c.mi, c.s, in: zone).addingTimeInterval(frac)
        return TimeCal.inRange(result) ? result : nil
    }

    func apply(_ terms: [TimeTerm], factor: Double = 1, to start: Date) -> Date? {
        var date = start
        for t in terms {
            let n = t.amount * factor
            guard abs(n) <= 1_000_000 else { return nil }
            let whole = n == n.rounded()
            switch t.unit {
            case .month, .year, .weekday:
                guard whole else { return nil }
            default: break
            }
            switch t.unit {
            case .second: date = date.addingTimeInterval(n)
            case .minute: date = date.addingTimeInterval(n * 60)
            case .hour: date = date.addingTimeInterval(n * 3600)
            case .day:
                if whole { guard let d = TimeCal.add(.day, Int(n), to: date, in: zone) else { return nil }; date = d }
                else { date = date.addingTimeInterval(n * 86400) }
            case .week:
                if whole { guard let d = TimeCal.add(.day, Int(n) * 7, to: date, in: zone) else { return nil }; date = d }
                else { date = date.addingTimeInterval(n * 7 * 86400) }
            case .month: guard let d = TimeCal.add(.month, Int(n), to: date, in: zone) else { return nil }; date = d
            case .year: guard let d = TimeCal.add(.year, Int(n), to: date, in: zone) else { return nil }; date = d
            case .weekday:
                guard let d = addWeekdays(Int(n), to: date) else { return nil }
                date = d
            }
            guard TimeCal.inRange(date) else { return nil }
        }
        return date
    }

    // MARK: expressions

    /// Signed amounts such as "+ 1 day - 2 hours" that may end a date expression.
    private var termPattern: String {
        // "today - -1 days": the amount after an operator may carry its own minus sign
        let term = #"(?:(?:-\s*)?"# + Self.amountPattern(decimalSeparator) + #"\s*|(?:an?|one)\s+)(?:"# + Self.unitAlt + #")\b"#
        // each later term is atomic: its gap and sign split one way only, so junk after many terms fails in linear time
        return #"\s*(?:\+|-|plus|minus)\s*"# + term + #"(?>[\s,]*(?:and[\s,]*)?(?:(?:\+|-|plus|minus)\s*)?"# + term + ")*"
    }

    /// The date text before trailing signed terms ("2026-02-30" in "2026-02-30 + 1 day"); nil without such terms.
    func arithmeticBase(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if s.hasPrefix("on ") { s = String(s.dropFirst(3)) }
        return ToolSupport.match("(.*?)(" + termPattern + ")", in: s).map { $0[0].trimmingCharacters(in: .whitespaces) }
    }

    func parse(_ raw: String, explicit: Bool) -> ParsedDate? {
        var s = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if s.hasPrefix("on ") { s = String(s.dropFirst(3)) }
        if let g = ToolSupport.match("(.*?)(" + termPattern + ")", in: s) {
            let base = g[0].trimmingCharacters(in: .whitespaces)
            guard let terms = parseTerms(g[1], signed: true) else { return nil }
            let start: ParsedDate? = base.isEmpty ? ParsedDate(date: now, hasTime: true) : parseBase(base, explicit: explicit)
            guard let b = start, let d = apply(terms, to: b.date) else { return nil }
            return ParsedDate(date: d, hasTime: true)
        }
        if let g = ToolSupport.match(#"in\s+(.+)"#, in: s), let terms = parseTerms(g[0], signed: false), let d = apply(terms, to: now) {
            return ParsedDate(date: d, hasTime: true)
        }
        if let g = ToolSupport.match(#"(.+?)\s+(ago|from now|from today|hence)"#, in: s), let terms = parseTerms(g[0], signed: false) {
            let ago = g[1] == "ago"
            let base = g[1] == "from today" ? (parseBase("today", explicit: explicit)?.date ?? now) : now
            if let d = apply(terms, factor: ago ? -1 : 1, to: base) { return ParsedDate(date: d, hasTime: true) }
            return nil
        }
        if let g = ToolSupport.match(#"(.+?)\s+(after|before|from)\s+(.+)"#, in: s), let terms = parseTerms(g[0], signed: false),
           let base = parseBase(g[2], explicit: true), let d = apply(terms, factor: g[1] == "before" ? -1 : 1, to: base.date) {
            return ParsedDate(date: d, hasTime: true)
        }
        if let g = ToolSupport.match(#"(.+?)\s+in\s+(.+)"#, in: s), let terms = parseTerms(g[1], signed: false),
           let base = parseBase(g[0], explicit: true), let d = apply(terms, to: base.date) {
            return ParsedDate(date: d, hasTime: true)
        }
        return parseBase(s, explicit: explicit)
    }

    /// True for the day phrases that may be followed by a clock: today/tomorrow/yesterday and weekday names.
    static func dayWords(_ text: String) -> Bool {
        ToolSupport.match("(?:today|tomorrow|yesterday|(?:(?:next|last|previous|this)\\s+)?(?:\(weekdayAlt)))", in: text) != nil
    }

    /// A single date: keyword, weekday phrase, "next month", or an absolute date.
    func parseBase(_ raw: String, explicit: Bool) -> ParsedDate? {
        let s = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if s == "now" { return ParsedDate(date: now, hasTime: true) }
        if explicit, Self.parseClock(s) != nil, ToolSupport.match(Self.clockPattern, in: s) != nil {
            return Self.parseClock(s).flatMap { setClock(startOfDay(now), $0) }.map { ParsedDate(date: $0, hasTime: true) }
        }
        if let g = ToolSupport.match("(\(Self.clockPattern))\\s+(?:on\\s+)?(.+)", in: s), Self.parseClock(g[0]) != nil,
           Self.dayWords(g[1]) {
            return parseBase(g[1] + " " + g[0], explicit: explicit)
        }
        if let g = ToolSupport.match(#"(today|tomorrow|yesterday)(?:\s+(?:at\s+)?(.+))?"#, in: s) {
            let offset = g[0] == "tomorrow" ? 1 : g[0] == "yesterday" ? -1 : 0
            if g[1].isEmpty {
                if g[0] == "today" { return ParsedDate(date: startOfDay(now), hasTime: false) }
                return TimeCal.add(.day, offset, to: now, in: zone).map { ParsedDate(date: $0, hasTime: true) }
            }
            guard let clock = Self.parseClock(g[1]), let day = TimeCal.add(.day, offset, to: now, in: zone),
                  let d = setClock(day, clock) else { return nil }
            return ParsedDate(date: d, hasTime: true)
        }
        if let g = ToolSupport.match("(?:(next|last|previous|this)\\s+)?(\(Self.weekdayAlt))(?:\\s+(?:at\\s+)?(.+))?", in: s) {
            let mod = g[0]
            if mod.isEmpty && !g[1].hasSuffix("day") { return nil }
            guard let target = Self.weekdayNames[g[1]] else { return nil }
            let today = startOfDay(now)
            let diff = (target - (TimeCal.civil(today, zone).weekday + 1) + 7) % 7
            let delta: Int
            switch mod {
            case "next": delta = diff == 0 ? 7 : diff
            case "last", "previous": delta = diff == 0 ? -7 : diff - 7
            default: delta = diff
            }
            guard var d = TimeCal.add(.day, delta, to: today, in: zone) else { return nil }
            if !g[2].isEmpty { guard let clock = Self.parseClock(g[2]), let withClock = setClock(d, clock) else { return nil }; d = withClock }
            return ParsedDate(date: d, hasTime: !g[2].isEmpty)
        }
        if let g = ToolSupport.match(#"(next|last|previous)\s+(second|minute|hour|day|week|month|year)"#, in: s),
           let unit = Self.unitMap[g[1]], let d = apply([TimeTerm(amount: g[0] == "next" ? 1 : -1, unit: unit)], to: now) {
            return ParsedDate(date: d, hasTime: true)
        }
        return parseAbsolute(s, explicit: explicit)
    }

    /// ISO 8601 date with optional time, fraction and offset; groups are year, month, day, hour, minute, second, fraction, offset.
    static let isoPattern = #"([0-9]{4})-([0-9]{2})-([0-9]{2})(?:[t ]\s*([0-9]{1,2}):([0-9]{2})(?::([0-9]{2}))?([.,][0-9]+)?\s*(z|[+-][0-9]{2}(?::?[0-9]{2})?)?)?"#

    func parseAbsolute(_ s: String, explicit: Bool) -> ParsedDate? {
        // ISO 8601 with optional time, fraction and offset
        if let g = ToolSupport.match(Self.isoPattern, in: s) {
            guard let y = Int(g[0]), let mo = Int(g[1]), let d = Int(g[2]) else { return nil }
            let hasTime = !g[3].isEmpty
            if g[5].isEmpty, g[6].hasPrefix(",") { return nil }
            let h = Int(g[3]) ?? 0, mi = Int(g[4]) ?? 0, sec = Int(g[5]) ?? 0
            var z = zone
            if g[7] == "z" {
                z = TimeZone(secondsFromGMT: 0) ?? zone
            } else if !g[7].isEmpty {
                let digits = g[7].dropFirst().replacingOccurrences(of: ":", with: "")
                guard let hh = Int(digits.prefix(2)), let mm = digits.count > 2 ? Int(digits.suffix(2)) : 0,
                      hh * 60 + mm <= 14 * 60, mm < 60,
                      let fixed = TimeZone(secondsFromGMT: (hh * 3600 + mm * 60) * (g[7].hasPrefix("-") ? -1 : 1)) else { return nil }
                z = fixed
            }
            guard var date = makeDate(y, mo, d, h, mi, sec, in: z) else { return nil }
            if !g[6].isEmpty, let frac = Double("0." + g[6].dropFirst()) {
                date = date.addingTimeInterval(frac * (g[5].isEmpty ? 60 : 1))
            }
            var parsed = ParsedDate(date: date, hasTime: hasTime)
            if g[7].isEmpty { parsed.wall = (y, mo, d, h, mi) }
            return parsed
        }
        var datePart = s
        var clock: (Int, Int, Int)?
        if let g = ToolSupport.match("(.+?)(?:,\\s*|\\s+)(?:at\\s+)?(\(Self.clockPattern))", in: s) {
            guard let c = Self.parseClock(g[1]) else { return nil }
            datePart = g[0]; clock = c
        }
        guard let (day, implicit) = parseDay(datePart, explicit: explicit || clock != nil) else { return nil }
        if let c = clock {
            guard let d = setClock(day, c) else { return nil }
            let civil = TimeCal.civil(day, zone)
            var parsed = ParsedDate(date: d, hasTime: true, yearImplicit: implicit)
            parsed.wall = (civil.y, civil.m, civil.d, c.0, c.1)
            return parsed
        }
        return ParsedDate(date: day, hasTime: false, yearImplicit: implicit)
    }

    /// A calendar day (start of day): ISO, numeric d/m/Y styles, or "31 December, 2021".
    func parseDay(_ s: String, explicit: Bool) -> (Date, Bool)? {
        let y0 = TimeCal.civil(now, zone).y
        if let g = ToolSupport.match(#"([0-9]{4})-([0-9]{2})-([0-9]{2})"#, in: s) {
            guard let y = Int(g[0]), let m = Int(g[1]), let d = Int(g[2]) else { return nil }
            return makeDate(y, m, d).map { ($0, false) }
        }
        if explicit, let g = ToolSupport.match(#"([0-9]{1,2})([/.-])([0-9]{1,2})\2([0-9]{4})"#, in: s) {
            guard let a = Int(g[0]), let b = Int(g[2]), let y = Int(g[3]) else { return nil }
            let dayFirst = g[1] != "/" || a > 12
            let (d, m) = dayFirst ? (a, b) : (b, a)
            if let date = makeDate(y, m, d) ?? makeDate(y, d, m) { return (date, false) }
            return nil
        }
        let holiday = s.replacingOccurrences(of: "’", with: "'")
        if let (m, d) = Self.holidays[holiday] {
            // a bare holiday that has already passed this year means the next one
            let today = TimeCal.civil(now, zone)
            let passed = m < today.m || (m == today.m && d < today.d)
            return makeDate(passed ? y0 + 1 : y0, m, d).map { ($0, true) }
        }
        if let g = ToolSupport.match(#"(.+?)\s+([0-9]{4})"#, in: holiday), let (m, d) = Self.holidays[g[0]], let y = Int(g[1]) {
            return makeDate(y, m, d).map { ($0, false) }
        }
        if explicit, let g = ToolSupport.match(#"([0-9]{1,2})/([0-9]{1,2})"#, in: s), let a = Int(g[0]), let b = Int(g[1]) {
            let (m, d) = a > 12 ? (b, a) : (a, b)
            return makeDate(y0, m, d).map { ($0, true) }
        }
        let ord = #"(?:st|nd|rd|th)?"#
        if let g = ToolSupport.match("([0-9]{1,2})\(ord)\\s+(?:of\\s+)?(\(Self.monthAlt))\\.?(?:,?\\s*([0-9]{4}))?", in: s)
            ?? ToolSupport.match("(\(Self.monthAlt))\\.?\\s+([0-9]{1,2})\(ord)(?:,?\\s*([0-9]{4}))?", in: s).map({ [$0[1], $0[0], $0[2]] }) {
            guard let m = Self.monthNames[g[1]], let d = Int(g[0]) else { return nil }
            guard g[2].isEmpty else { return makeDate(Int(g[2]) ?? y0, m, d).map { ($0, false) } }
            // a year-less Feb 29 in a common year is the next leap day
            let leapYear = m == 2 && d == 29 && !TimeCal.isLeap(y0) ? (y0...(y0 + 8)).first(where: TimeCal.isLeap) ?? y0 : y0
            return makeDate(leapYear, m, d).map { ($0, true) }
        }
        return nil
    }
}
