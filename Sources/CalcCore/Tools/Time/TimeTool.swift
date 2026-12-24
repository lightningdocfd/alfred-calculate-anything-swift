import Foundation

/// Settings for the time tool: the zone dates are read and shown in, and the date pattern letters (j F, Y, g:i a) for result rows.
struct TimeOptions: Sendable {
    var zone: TimeZone
    var formats: [String]
    /// The timezone setting when it names no known zone; results then carry a warning row.
    var invalidZone: String?
    /// True when the timezone setting is a US standard abbreviation.
    var prefersStandard = false
    /// The shipped format, replaced by the language pack's own long date format when a pack defines one.
    static let defaultFormat = "F jS, Y, g:i:s a"
    init(zone: TimeZone = .current, formats: [String] = [TimeOptions.defaultFormat]) {
        self.zone = zone; self.formats = formats
    }
}

/// Dates and time zones: "next friday", "2024-01-05 + 30 days", "1700000000", "3pm EST in Tokyo", "time in paris".
struct TimeTool: Tool {
    let name = "time"
    let options: TimeOptions
    init(options: TimeOptions = TimeOptions()) { self.options = options }

    /// Longest query worth parsing; longer input is never a date and would only cost quadratic parsing time.
    private static let maxQueryLength = 200
    /// Delimiter positions tried when splitting a query into two halves.
    private static let maxSplits = 6

    private struct Env {
        let context: Context
        let parser: DateParser
        let zone: TimeZone
        /// The clock truncated to whole seconds, so relative phrases never show a 59-second remainder.
        let now: Date
        var strings: Strings { context.strings }
    }

    func evaluate(_ query: String, context: Context) async -> [AlfredItem]? {
        guard query.mayBeTime else { return nil }
        guard let items = run(query, context: context) else { return nil }
        guard let bad = options.invalidZone else { return items }
        let warning = AlfredItem(title: ToolSupport.tr(context.strings, "zone_setting_invalid", "Invalid time zone setting"),
                                 subtitle: String(format: ToolSupport.tr(context.strings, "zone_setting_invalid_sub", "'%@' is not a known time zone; using %@. Fix it in the workflow configuration."), bad, options.zone.identifier),
                                 arg: "", valid: false)
        return [warning] + items
    }

    private func run(_ query: String, context: Context) -> [AlfredItem]? {
        let now = Date(timeIntervalSince1970: context.now.timeIntervalSince1970.rounded(.down))
        let x = Env(context: context, parser: DateParser(zone: options.zone, now: now, decimalSeparator: context.settings.decimalSeparator, prefersStandard: options.prefersStandard), zone: options.zone, now: now)
        let q0 = TimeLocale.normalize(ToolSupport.normalize(query), language: context.settings.language)
        let explicit = q0 == "time" || q0.hasPrefix("time ")
        guard q0.count <= Self.maxQueryLength else { return explicit ? [invalid(x)] : nil }

        let q = explicit ? String(q0.dropFirst(4)).trimmingCharacters(in: .whitespaces) : q0
        if let r = timestampQuery(q, explicit: explicit, x) { return r }
        if let r = zoneQuery(q0, x) { return r }
        if q.isEmpty || q == "now" { return dateRows(x.now, isNow: true, x) }
        if Self.impossibleDatePart(q, slashes: explicit) { return [invalid(x)] }
        if let base = x.parser.arithmeticBase(q), !base.isEmpty, Self.impossibleDatePart(base, slashes: explicit) { return [invalid(x)] }
        if let r = boundaryQuery(q, x) { return r }
        if let r = calendarQuery(q, x) { return r }
        if let r = businessDaysQuery(q, x) { return r }
        if let r = untilQuery(q, x) { return r }
        if let p = x.parser.parse(q, explicit: explicit) { return dateRows(p.date, isNow: false, x, note: wallNote(p, x)) }
        if let r = differenceQuery(q, explicit: explicit, x) { return r }
        return explicit ? [invalid(x)] : nil
    }

    // MARK: rows

    private func invalid(_ x: Env) -> AlfredItem {
        AlfredItem(title: "...", subtitle: ToolSupport.tr(x.strings, "notvalid_subtitle", "Enter a valid date"), arg: "", valid: false)
    }

    private func row(_ title: String, _ subtitle: String, copy: String? = nil, raw: String, alt: String? = nil, _ x: Env) -> AlfredItem {
        var item = AlfredItem.value(title: title, copy: copy ?? title, raw: raw, withUnit: alt, strings: x.strings)
        item.subtitle = subtitle
        return item
    }

    private func plural(_ n: Int, _ unit: String, _ x: Env) -> String {
        "\(n) \(x.strings["unit_\(unit)" + (abs(n) == 1 ? "" : "s")])"
    }

    private func agoText(_ text: String, _ x: Env) -> String {
        String(format: ToolSupport.tr(x.strings, "time_ago", "%@ ago"), text)
    }

    private func aheadText(_ text: String, _ x: Env) -> String {
        String(format: ToolSupport.tr(x.strings, "time_in", "in %@"), text)
    }

    /// "1 month, 25 days" between two instants, calendar-aware.
    private func span(_ a: Date, _ b: Date, _ x: Env) -> String {
        let (s, e) = a <= b ? (a, b) : (b, a)
        let c = TimeCal.diff(s, e, x.zone, standard: x.parser.prefersStandard)
        let parts: [(Int?, String)] = [(c.y, "year"), (c.mo, "month"), (c.d, "day"), (c.h, "hour"), (c.mi, "minute"), (c.s, "second")]
        let text = parts.compactMap { n, u in n.flatMap { $0 != 0 ? plural($0, u, x) : nil } }
        return text.isEmpty ? plural(0, "second", x) : text.joined(separator: ", ")
    }

    private func stamp(_ d: Date) -> Int { Int(d.timeIntervalSince1970.rounded(.down)) }

    /// Formatted dates, the timespan from now, and the unix timestamp.
    private func dateRows(_ date: Date, isNow: Bool, _ x: Env, note: String? = nil) -> [AlfredItem] {
        guard TimeCal.inRange(date) else { return [invalid(x)] }
        let iso = TimeCal.iso(date, x.zone)
        var items: [AlfredItem] = []
        for f in options.formats {
            var pattern = f.trimmingCharacters(in: .whitespaces)
            if pattern == TimeOptions.defaultFormat { pattern = ToolSupport.tr(x.strings, "date_long_format", pattern) }
            let text = DatePattern.format(pattern, date, x.zone, x.strings)
            let sub = String(format: ToolSupport.tr(x.strings, "format_subtitle", "Format %@"), pattern)
            items.append(row(text, note.map { sub + "; " + $0 } ?? sub, raw: iso, x))
        }
        if !isNow {
            let s = span(x.now, date, x)
            let text = date < x.now ? agoText(s, x) : s
            items.append(row(text, ToolSupport.tr(x.strings, "timespan", "Timespan"), raw: iso, x))
        }
        let ts = String(stamp(date))
        items.append(row(ts, ToolSupport.tr(x.strings, "timestamp", "Timestamp"), raw: ts, x))
        return items
    }

    /// The gap or repeat note for a typed wall time that does not map one-to-one onto the zone's clock.
    private func wallNote(_ p: ParsedDate, _ x: Env) -> String? {
        guard let w = p.wall else { return nil }
        let got = TimeCal.civil(p.date, x.zone)
        if (got.y, got.m, got.d) != (w.y, w.m, w.d), TimeCal.daysFromCivil(got.y, got.m, got.d) - TimeCal.daysFromCivil(w.y, w.m, w.d) == 1,
           TimeCal.civil(TimeCal.resolve(w.y, w.m, w.d, 0, 0, 0, in: x.zone), x.zone).d != w.d {
            let typed = String(format: "%04d-%02d-%02d", w.y, w.m, w.d)
            return String(format: ToolSupport.tr(x.strings, "skipped_day_note", "%@ was skipped in this time zone; shown as %@"), typed, plainDate(p.date, x))
        }
        let day = TimeCal.resolve(w.y, w.m, w.d, 12, 0, 0, in: x.zone)
        return wallClockNote(p.date, requested: (w.h, w.mi, 0), day: day, zone: ResolvedZone(zone: x.zone), x)
    }

    /// True for a whole calendar date whose month or day does not exist: "2026-02-30", "2026-02-29T12:00:00.5Z", "feb 30", "29/02/2026" when `slashes`.
    private static func impossibleDate(_ text: String, slashes: Bool) -> Bool {
        let s = text.trimmingCharacters(in: .whitespaces).lowercased()
        func bad(_ y: Int?, _ m: Int, _ d: Int) -> Bool { !(1...12).contains(m) || d < 1 || d > TimeCal.daysInMonth(y ?? 2000, m) }
        if let g = ToolSupport.match(DateParser.isoPattern, in: s), let y = Int(g[0]), let m = Int(g[1]), let d = Int(g[2]) { return bad(y, m, d) }
        if slashes, let g = ToolSupport.match(#"([0-9]{1,2})([/.-])([0-9]{1,2})\2([0-9]{4})"#, in: s),
           let a = Int(g[0]), let b = Int(g[2]), let y = Int(g[3]) { return bad(y, b, a) && bad(y, a, b) }
        let ord = #"(?:st|nd|rd|th)?"#, year = #"(?:,?\s*([0-9]{4}))?"#
        let named = ToolSupport.match("([0-9]{1,2})\(ord)\\s+(?:of\\s+)?(\(DateParser.monthAlt))\\.?" + year, in: s)
            ?? ToolSupport.match("(\(DateParser.monthAlt))\\.?\\s+([0-9]{1,2})\(ord)" + year, in: s).map { [$0[1], $0[0], $0[2]] }
        // a day outside 1-31 ("40 oct", "may 0") is not a date at all, so it is left to other tools
        guard let g = named, let m = DateParser.monthNames[g[1]], let d = Int(g[0]), (1...31).contains(d) else { return false }
        return bad(Int(g[2]), m, d)
    }

    /// `impossibleDate` for a date with a clock before or after it: "3pm on 2026-02-30", "2026-02-29 3pm", "feb 30 at noon".
    private static func impossibleDatePart(_ text: String, slashes: Bool) -> Bool {
        var s = text.trimmingCharacters(in: .whitespaces).lowercased()
        if s.hasPrefix("on ") { s = String(s.dropFirst(3)) }
        if impossibleDate(s, slashes: slashes) { return true }
        let clock = DateParser.clockPattern
        if let g = ToolSupport.match("(?:at\\s+)?\(clock)\\s+(?:on\\s+)?(.+)", in: s), impossibleDate(g[0], slashes: slashes) { return true }
        if let g = ToolSupport.match("(.+?),?\\s+(?:at\\s+)?\(clock)", in: s), impossibleDate(g[0], slashes: slashes) { return true }
        return false
    }

    private func plainDate(_ d: Date, _ x: Env) -> String { DatePattern.format("Y-m-d H:i:s", d, x.zone) }

    // MARK: unix timestamps

    private func timestampQuery(_ q: String, explicit: Bool, _ x: Env) -> [AlfredItem]? {
        if let g = ToolSupport.match(#"@?([+-]?[0-9]+(?:\.[0-9]+)?e[+-]?[0-9]{1,2})"#, in: q), q.hasPrefix("@") || explicit,
           let n = Double(g[0]), n == n.rounded(), abs(n) < 1e14 {
            return dateRows(Date(timeIntervalSince1970: String(Int(abs(n))).count == 13 ? n / 1000 : n), isNow: false, x)
        }
        if let g = ToolSupport.match(#"@?(-?[0-9]+)"#, in: q) {
            let digits = g[0].replacingOccurrences(of: "-", with: "")
            let isBare = q.hasPrefix("@") || explicit || digits.count == 10 || digits.count == 13
            guard isBare, let n = Double(g[0]), abs(n) < 1e14 else { return nil }
            let seconds = digits.count == 13 ? n / 1000 : n
            return dateRows(Date(timeIntervalSince1970: seconds), isNow: false, x)
        }
        if let g = ToolSupport.match(#"([+-]?[0-9]+(?:\.[0-9]+)?(?:e[+-]?[0-9]{1,2})?)\s+(?:to|in|as)\s+(?:a\s+)?date"#, in: q), let n = Double(g[0]), n == n.rounded(), abs(n) < 1e11 {
            return dateRows(Date(timeIntervalSince1970: n), isNow: false, x)
        }
        var source: String?
        if let g = ToolSupport.match(#"(?:unix\s+)?(?:timestamp|epoch|unix)\s+(?:of\s+)?(.+)"#, in: q) { source = g[0] }
        else if let g = ToolSupport.match(#"(.+?)\s+(?:to|in|as)\s+(?:a\s+)?(?:unix\s+)?(?:timestamp|epoch|unix|ts)"#, in: q) { source = g[0] }
        guard let text = source else { return nil }
        guard let d = text == "now" ? x.now : x.parser.parse(text, explicit: true)?.date, TimeCal.inRange(d) else { return nil }
        let ts = String(stamp(d))
        let sub = String(format: ToolSupport.tr(x.strings, "unix_timestamp_of", "Unix timestamp of %@"), plainDate(d, x))
        let millis = String(Int64((d.timeIntervalSince1970 * 1000).rounded()))
        return [row(ts, sub, raw: ts, x), row(millis, ToolSupport.tr(x.strings, "milliseconds", "Milliseconds"), raw: millis, x)]
    }

    // MARK: start / end of

    private func boundaryQuery(_ q: String, _ x: Env) -> [AlfredItem]? {
        guard let g = ToolSupport.match(#"(start|beginning|end)\s+of\s+(.+)"#, in: q) else { return nil }
        let start = g[0] != "end"
        let what = g[1]
        let zone = x.zone
        var interval: (Date, Date)?
        // first instant of a civil day number, even when its midnight is skipped
        func dayStart(_ days: Int) -> Date {
            let n = TimeCal.civilFromDays(days)
            return TimeCal.startOfDay(TimeCal.resolve(n.y, n.m, n.d, 12, 0, 0, in: zone), zone)
        }
        func bounds(_ from: Date, _ unit: String) -> (Date, Date)? {
            let c = TimeCal.civil(from, zone)
            switch unit {
            case "year": return (TimeCal.resolve(c.y, 1, 1, 0, 0, 0, in: zone), TimeCal.resolve(c.y + 1, 1, 1, 0, 0, 0, in: zone))
            case "month":
                let (ny, nm) = c.m == 12 ? (c.y + 1, 1) : (c.y, c.m + 1)
                return (TimeCal.resolve(c.y, c.m, 1, 0, 0, 0, in: zone), TimeCal.resolve(ny, nm, 1, 0, 0, 0, in: zone))
            case "week":
                let monday = TimeCal.daysFromCivil(c.y, c.m, c.d) - (c.weekday + 6) % 7
                return (dayStart(monday), dayStart(monday + 7))
            case "day":
                let today = TimeCal.daysFromCivil(c.y, c.m, c.d)
                return (TimeCal.startOfDay(from, zone), dayStart(today + 1))
            case "hour":
                let t = from.timeIntervalSince1970
                var s = Date(timeIntervalSince1970: t - Double(c.mi * 60 + c.s) - (t - t.rounded(.down)))
                var e = s.addingTimeInterval(3600)
                // a half-hour offset change inside the local hour bounds it (Lord Howe)
                if let shift = zone.nextDaylightSavingTimeTransition(after: s), shift < e { if shift <= from { s = shift } else { e = shift } }
                return (s, e)
            case "minute":
                let t = from.timeIntervalSince1970
                let s = Date(timeIntervalSince1970: t - Double(c.s) - (t - t.rounded(.down)))
                return (s, s.addingTimeInterval(60))
            case "second":
                let s = Date(timeIntervalSince1970: from.timeIntervalSince1970.rounded(.down))
                return (s, s.addingTimeInterval(1))
            default: return nil
            }
        }
        let periods = "second|minute|hour|day|week|month|year"
        let monthYear = ToolSupport.match("(" + DateParser.monthAlt + #")\.?,?\s*([0-9]{4})?"#, in: what)
        if let y = ToolSupport.match(#"([0-9]{4})"#, in: what).flatMap({ Int($0[0]) }) {
            interval = x.parser.makeDate(y, 1, 1).flatMap { bounds($0, "year") }
        } else if let g = monthYear, let m = DateParser.monthNames[g[0]] {
            let y = Int(g[1]) ?? TimeCal.civil(x.now, zone).y
            interval = x.parser.makeDate(y, m, 1).flatMap { bounds($0, "month") }
        } else if let g = ToolSupport.match("(this|next|last|previous)\\s+(" + periods + ")", in: what), let unit = DateParser.unitMap[g[1]] {
            let step = g[0] == "this" ? 0 : g[0] == "next" ? 1 : -1
            interval = x.parser.apply([TimeTerm(amount: Double(step), unit: unit)], to: x.now).flatMap { bounds($0, g[1]) }
        } else if ToolSupport.match("(" + periods + ")", in: what) != nil {
            interval = bounds(x.now, what)
        } else if let p = x.parser.parse(what, explicit: true) {
            interval = bounds(p.date, "day")
        }
        guard let i = interval else { return nil }
        let date = start ? i.0 : i.1.addingTimeInterval(-1)
        return dateRows(date, isNow: false, x)
    }

    // MARK: until / since

    private func untilQuery(_ q: String, _ x: Env) -> [AlfredItem]? {
        guard let g = ToolSupport.match(#"(?:(weeks?|days?|hours?|minutes?|seconds?|months?|years?)\s+)?(until|till|since)\s+(.+)"#, in: q) else { return nil }
        if Self.impossibleDatePart(g[2], slashes: true) { return [invalid(x)] }
        let bareYear = ToolSupport.match(#"([0-9]{4})"#, in: g[2]).flatMap { Int($0[0]) }
        let until = g[1] != "since"
        guard var target = bareYear.flatMap({ y in x.parser.makeDate(y, 1, 1).map { ParsedDate(date: $0, hasTime: false) } })
                ?? wholeDay(g[2], x) ?? x.parser.parse(g[2], explicit: true) ?? leapDay(g[2], until: until, x) else { return nil }
        let dayOf: (Date) -> Int = { let c = TimeCal.civil($0, x.zone); return TimeCal.daysFromCivil(c.y, c.m, c.d) }
        let targetCivil = TimeCal.civil(target.date, x.zone)
        if target.yearImplicit, targetCivil.m == 2, targetCivil.d == 29, let leap = leapDay(g[2], until: until, x) {
            target = leap
        } else if target.yearImplicit {
            // a date without a time is "past" only once its whole day has gone
            let before = target.hasTime ? target.date < x.now : dayOf(target.date) < dayOf(x.now)
            let after = target.hasTime ? target.date > x.now : dayOf(target.date) > dayOf(x.now)
            if let shifted = x.parser.add(.year, until ? (before ? 1 : 0) : (after ? -1 : 0), to: target.date) {
                target.date = shifted
            }
        }
        let clockOnly = ToolSupport.match("^" + DateParser.clockPattern + "$", in: g[2].trimmingCharacters(in: .whitespaces)) != nil
        if clockOnly {
            // a bare clock time is its next occurrence for until and its latest past one for since
            if until, target.date < x.now { target.date = x.parser.add(.day, 1, to: target.date) ?? target.date }
            if !until, target.date > x.now { target.date = x.parser.add(.day, -1, to: target.date) ?? target.date }
        }
        let dateOnlyToday = !target.hasTime && dayOf(target.date) == dayOf(x.now)
        let diff = target.date.timeIntervalSince(x.now)
        // a date-only today is "0 days", not "ago", but clock units still count the hours already gone
        let clockUnit = ["hour", "hours", "minute", "minutes", "second", "seconds"].contains(g[0])
        let ago = until && diff < 0 && (!dateOnlyToday || clockUnit)
        let ahead = !until && diff > 0
        let unitWord = g[0].isEmpty ? "" : x.strings["unit_\(g[0].hasSuffix("s") ? g[0] : g[0] + "s")"]
        let dateOnly = x.strings["date_only_format"]
        let echo = dateOnly.isEmpty || dateOnly == "date_only_format" ? g[2] : DatePattern.format(dateOnly, target.date, x.zone, x.strings)
        let sub = until
            ? String(format: ToolSupport.tr(x.strings, "until_subtitle", "%@ until %@"), unitWord, echo)
            : String(format: ToolSupport.tr(x.strings, "since_subtitle", "%@ since %@"), unitWord, echo)
        if g[0].isEmpty { return untilSpan(target, ago: ago, ahead: ahead, subtitle: sub.trimmingCharacters(in: .whitespaces), x) }
        let hours = Int(abs(diff) / 3600)
        let requested = g[0].hasSuffix("s") ? String(g[0].dropLast()) : g[0]
        var unit = requested
        var n: Int
        switch unit {
        case "year", "month":
            let (s, e) = x.now <= target.date ? (x.now, target.date) : (target.date, x.now)
            let c = TimeCal.diff(s, e, x.zone, standard: x.parser.prefersStandard)
            n = unit == "year" ? c.y : c.y * 12 + c.mo
        case "week": n = Int(abs(diff) / 604_800)
        case "day":
            let (a, b) = (TimeCal.civil(target.date, x.zone), TimeCal.civil(x.now, x.zone))
            n = abs(TimeCal.daysFromCivil(a.y, a.m, a.d) - TimeCal.daysFromCivil(b.y, b.m, b.d))
            // a target with a clock time counts whole elapsed days, as the "until" Total days row does
            let (early, late) = x.now <= target.date ? (x.now, target.date) : (target.date, x.now)
            if target.hasTime { n = TimeCal.totalDays(early, late, x.zone, standard: x.parser.prefersStandard) }
            if n == 0 && !dateOnlyToday { (n, unit) = hours > 0 ? (hours, "hour") : (Int(abs(diff) / 60), "minute") }
        case "hour": n = hours
        case "minute": n = Int(abs(diff) / 60)
        default: n = Int(abs(diff))
        }
        let title = ago ? agoText(plural(n, unit, x), x) : ahead ? aheadText(plural(n, unit, x), x) : plural(n, unit, x)
        return [row(title, sub, copy: String(n), raw: String(n), x)]
    }

    /// "1 month, 2 days" and the total days between now and a date, for "until christmas".
    private func untilSpan(_ target: ParsedDate, ago: Bool, ahead: Bool, subtitle: String, _ x: Env) -> [AlfredItem] {
        let date = target.date
        let (s, e) = x.now <= date ? (x.now, date) : (date, x.now)
        let civil: (Date) -> Int = { let c = TimeCal.civil($0, x.zone); return TimeCal.daysFromCivil(c.y, c.m, c.d) }
        // a date without a time counts civil days, so "until christmas" and "days until christmas" agree
        let days = target.hasTime ? TimeCal.totalDays(s, e, x.zone, standard: x.parser.prefersStandard) : abs(civil(date) - civil(x.now))
        let text = days == 0 && !target.hasTime ? plural(0, "day", x) : span(s, e, x)
        let marked = ago ? agoText(text, x) : ahead ? aheadText(text, x) : text
        return [row(marked, subtitle, raw: String(Int(e.timeIntervalSince(s))), x),
                row(plural(days, "day", x), ToolSupport.tr(x.strings, "total_days", "Total days"), copy: String(days), raw: String(days), x)]
    }

    /// "feb 29" (optionally with a clock time) without a year: the next leap day for until, the latest past one for since.
    private func leapDay(_ text: String, until: Bool, _ x: Env) -> ParsedDate? {
        let m = #"(?:feb|february)\.?"#
        let day = "(?:29(?:st|nd|rd|th)?\\s+(?:of\\s+)?\(m)|\(m)\\s+29(?:st|nd|rd|th)?)"
        guard let g = ToolSupport.match("^\(day)(?:,?\\s+(?:at\\s+)?(\(DateParser.clockPattern)))?$", in: text.trimmingCharacters(in: .whitespaces)) else { return nil }
        let clock = g[0].isEmpty ? nil : DateParser.parseClock(g[0])
        if !g[0].isEmpty, clock == nil { return nil }
        let now = TimeCal.civil(x.now, x.zone)
        let today = TimeCal.daysFromCivil(now.y, now.m, now.d)
        let years = until ? Array(now.y...(now.y + 8)) : Array(stride(from: now.y, through: now.y - 8, by: -1))
        for y in years where TimeCal.isLeap(y) {
            guard let d = x.parser.makeDate(y, 2, 29), let at = clock.map({ x.parser.setClock(d, $0) }) ?? d else { continue }
            let ok = clock == nil ? (until ? TimeCal.daysFromCivil(y, 2, 29) >= today : TimeCal.daysFromCivil(y, 2, 29) <= today)
                                  : (until ? at >= x.now : at <= x.now)
            if ok { return ParsedDate(date: at, hasTime: clock != nil) }
        }
        return nil
    }

    // MARK: calendar facts

    /// Weekday, day of the year and ISO week of a date: "what day is 2027-03-14", "week number of dec 25".
    private func calendarQuery(_ q: String, _ x: Env) -> [AlfredItem]? {
        let tail = #"\s+(?:is|was|of|for|on)\s+(.+)"#
        var kind = "dow"
        var text: String
        if let g = ToolSupport.match(#"(?:what\s+)?(?:day\s+of\s+(?:the\s+)?year|day\s+number)"# + tail, in: q) { kind = "doy"; text = g[0] }
        else if let g = ToolSupport.match(#"(?:what\s+)?(?:week\s+number|week\s+of\s+(?:the\s+)?year|iso\s+week)"# + tail, in: q) { kind = "week"; text = g[0] }
        else if let g = ToolSupport.match(#"(?:what\s+)?(?:(?:week)?day(?:\s+of\s+(?:the\s+)?week)?)"# + tail, in: q) { text = g[0] }
        else { return nil }
        if text == "it" { text = "today" }
        guard let date = x.parser.parse(text, explicit: true)?.date, TimeCal.inRange(date) else {
            // a date that does not exist ("2026-02-29", "feb 30") is an invalid date, not someone else's query
            return Self.impossibleDatePart(text, slashes: true) ? [invalid(x)] : nil
        }
        let c = TimeCal.civil(date, x.zone)
        let doy = TimeCal.daysFromCivil(c.y, c.m, c.d) - TimeCal.daysFromCivil(c.y, 1, 1) + 1
        let yearLength = TimeCal.isLeap(c.y) ? 366 : 365
        let day = TimeCal.fmt("l", date, x.zone, x.strings)
        let when = TimeCal.fmt("Y-m-d", date, x.zone, x.strings)
        let week = TimeCal.fmt("W", date, x.zone, x.strings), weekYear = TimeCal.fmt("o", date, x.zone, x.strings)
        let rows: [String: AlfredItem] = [
            "dow": row(day, String(format: ToolSupport.tr(x.strings, "cal_weekday", "Day of the week for %@"), when), raw: day, x),
            "doy": row("\(ToolSupport.tr(x.strings, "cal_day", "Day")) \(doy) / \(yearLength)", String(format: ToolSupport.tr(x.strings, "cal_doy", "Day of the year for %@"), when), copy: String(doy), raw: String(doy), x),
            "week": row("\(ToolSupport.tr(x.strings, "cal_week", "Week")) \(Int(week) ?? 0)", String(format: ToolSupport.tr(x.strings, "cal_isoweek", "ISO week %@-W%@ for %@"), weekYear, week, when), copy: String(Int(week) ?? 0), raw: String(Int(week) ?? 0), x),
        ]
        let order = [kind] + ["dow", "doy", "week"].filter { $0 != kind }
        return order.compactMap { rows[$0] }
    }

    // MARK: business days

    /// Weekdays after the start day up to and including the end day; day 0 (1970-01-01) was a Thursday.
    private func weekdayCount(from a: Date, to b: Date, _ x: Env) -> Int {
        func upTo(_ c: Civil) -> Int {
            let days = TimeCal.daysFromCivil(c.y, c.m, c.d) + 3   // Monday-based: 0 = Monday of week zero
            let n = days + 1
            return TimeCal.floorDiv(n, 7) * 5 + min(((n % 7) + 7) % 7, 5)
        }
        return max(0, upTo(TimeCal.civil(b, x.zone)) - upTo(TimeCal.civil(a, x.zone)) - skippedWeekdays(from: a, to: b, x))
    }

    /// Weekdays after a's day up to b's day that the zone skipped (Samoa's Friday 2011-12-30); transitions after 2100 are not scanned.
    private func skippedWeekdays(from a: Date, to b: Date, _ x: Env) -> Int {
        let dayOf: (Date) -> Int = { let c = TimeCal.civil($0, x.zone); return TimeCal.daysFromCivil(c.y, c.m, c.d) }
        let lower = dayOf(a), upper = dayOf(b)
        let stop = min(b, Date(timeIntervalSince1970: 4_102_444_800))
        var count = 0, cursor = a, steps = 4000
        while steps > 0, let next = x.zone.nextDaylightSavingTimeTransition(after: cursor), next <= stop {
            steps -= 1
            cursor = next
            let jump = x.zone.secondsFromGMT(for: next) - x.zone.secondsFromGMT(for: next.addingTimeInterval(-1))
            guard jump >= 12 * 3600 else { continue }
            let before = dayOf(next.addingTimeInterval(-1)), after = dayOf(next)
            guard after - before > 1 else { continue }
            for day in (before + 1)..<after where day > lower && day <= upper && ((day % 7) + 11) % 7 % 6 != 0 && !x.parser.dayExists(day) {
                count += 1
            }
        }
        return count
    }

    /// "business days until 2027-01-01", "working days since monday", "business days between a and b" (weekends only, no holidays).
    private func businessDaysQuery(_ q: String, _ x: Env) -> [AlfredItem]? {
        let unit = #"(?:business|working|work)\s+days?|weekdays?"#
        var from = x.now, to = x.now
        var showAgo = false
        if let g = ToolSupport.match("(?:" + unit + #")\s+between\s+(.+?)\s+and\s+(.+)"#, in: q) {
            if Self.impossibleDate(g[0], slashes: true) || Self.impossibleDate(g[1], slashes: true) { return [invalid(x)] }
            guard let a = x.parser.parse(g[0], explicit: true)?.date, let b = x.parser.parse(g[1], explicit: true)?.date else { return nil }
            (from, to) = a <= b ? (a, b) : (b, a)
        } else if let g = ToolSupport.match("(?:" + unit + #")\s+(until|till|since|to)\s+(.+)"#, in: q) {
            let until = g[0] != "since"
            if Self.impossibleDate(g[1], slashes: true) { return [invalid(x)] }
            guard var t = x.parser.parse(g[1], explicit: true) ?? leapDay(g[1], until: until, x) else { return nil }
            let civil = TimeCal.civil(t.date, x.zone)
            if t.yearImplicit, civil.m == 2, civil.d == 29, let leap = leapDay(g[1], until: until, x) {
                t = leap
            } else if t.yearImplicit {
                // a date without a time is past only once its whole day has gone, as in untilQuery
                let dayOf: (Date) -> Int = { let c = TimeCal.civil($0, x.zone); return TimeCal.daysFromCivil(c.y, c.m, c.d) }
                let before = t.hasTime ? t.date < x.now : dayOf(t.date) < dayOf(x.now)
                let after = t.hasTime ? t.date > x.now : dayOf(t.date) > dayOf(x.now)
                if let shifted = x.parser.add(.year, until ? (before ? 1 : 0) : (after ? -1 : 0), to: t.date) { t.date = shifted }
            }
            (from, to) = until ? (x.now, t.date) : (t.date, x.now)
            showAgo = until
        } else { return nil }
        guard TimeCal.inRange(from), TimeCal.inRange(to) else { return [invalid(x)] }
        let past = to < from
        let n = past ? weekdayCount(from: to, to: from, x) : weekdayCount(from: from, to: to, x)
        let title = past && showAgo && n > 0 ? agoText(plural(n, "day", x), x) : plural(n, "day", x)
        return [row(title, ToolSupport.tr(x.strings, "business_days_sub", "Business days (Mon-Fri, holidays not counted)"), copy: String(n), raw: String(n), x)]
    }

    // MARK: differences

    private func differenceQuery(_ q: String, explicit: Bool, _ x: Env) -> [AlfredItem]? {
        var body = q
        var isExplicit = explicit
        let hoursFirst = body.hasPrefix("hours between ")
        for prefix in ["days between ", "hours between ", "time between ", "between "] where body.hasPrefix(prefix) {
            body = String(body.dropFirst(prefix.count)); isExplicit = true; break
        }
        guard let re = try? NSRegularExpression(pattern: #"\s+(?:-|to|until|and)\s+"#, options: []) else { return nil }
        let ns = body as NSString
        for m in re.matches(in: body, range: NSRange(location: 0, length: ns.length)).prefix(Self.maxSplits) {
            let left = ns.substring(to: m.range.location), right = ns.substring(from: m.range.location + m.range.length)
            // "today - -1 days": a right side of relative terms is an offset, not a second date
            if x.parser.parseTerms(right, signed: true) != nil || x.parser.parseTerms(right, signed: false) != nil { continue }
            // one side a date that does not exist and the other a date: an invalid date, not a miss
            let (badA, badB) = (Self.impossibleDate(left, slashes: isExplicit), Self.impossibleDate(right, slashes: isExplicit))
            if badA || badB, badA || parseSide(left, explicit: isExplicit, x) != nil, badB || parseSide(right, explicit: isExplicit, x) != nil {
                return [invalid(x)]
            }
            guard var pa = parseSide(left, explicit: isExplicit, x), var pb = parseSide(right, explicit: isExplicit, x) else { continue }
            // a bare day word is a whole day unless the other side has a clock time
            let (bareA, bareB) = (Self.bareDayWord(left), Self.bareDayWord(right))
            if bareA, bareB || !pb.hasTime { pa.date = TimeCal.startOfDay(pa.date, x.zone) }
            if bareB, bareA || !pa.hasTime { pb.date = TimeCal.startOfDay(pb.date, x.zone) }
            var a = pa.date
            var b = pb.date
            let isLeapDay: (Date) -> Bool = { let c = TimeCal.civil($0, x.zone); return c.m == 2 && c.d == 29 }
            // moves `a` (or `b`) by whole years; a Feb 29 stays put and the other side moves the opposite way
            func shift(movingA: Bool, by years: Int) {
                let moveA = movingA != isLeapDay(movingA ? a : b)
                let n = moveA == movingA ? years : -years
                if moveA { a = x.parser.add(.year, n, to: a) ?? a } else { b = x.parser.add(.year, n, to: b) ?? b }
            }
            // two year-less days go into the earlier of their years, so a holiday rolled to next year comes back to this one
            if pa.yearImplicit, pb.yearImplicit {
                let gap = TimeCal.civil(a, x.zone).y - TimeCal.civil(b, x.zone).y
                if gap > 0 { shift(movingA: true, by: -gap) } else if gap < 0 { shift(movingA: false, by: gap) }
            }
            // two year-less days more than half a year backwards mean the later one's next occurrence ("christmas to new year")
            if pa.yearImplicit, pb.yearImplicit, a.timeIntervalSince(b) > 183 * 86_400 { shift(movingA: false, by: 1) }
            let (s, e) = a <= b ? (a, b) : (b, a)
            let days = TimeCal.totalDays(s, e, x.zone, standard: x.parser.prefersStandard)
            let hours = Int(e.timeIntervalSince(s) / 3600)
            let sub = String(format: ToolSupport.tr(x.strings, "difference_subtitle", "Time difference between %@ and %@"), plainDate(a, x), plainDate(b, x))
            let hoursRow = row(plural(hours, "hour", x), ToolSupport.tr(x.strings, "total_hours", "Total hours"), copy: String(hours), raw: String(hours), x)
            let rows = [row(span(a, b, x), sub, raw: String(Int(e.timeIntervalSince(s))), x),
                        row(plural(days, "day", x), ToolSupport.tr(x.strings, "total_days", "Total days"), copy: String(days), raw: String(days), x)]
            return hoursFirst ? [hoursRow] + rows : rows + [hoursRow]
        }
        return nil
    }

    /// One side of a difference; a year-less "feb 29" in a common year is the nearest leap day, still year-less.
    private func parseSide(_ text: String, explicit: Bool, _ x: Env) -> ParsedDate? {
        if let p = x.parser.parse(text, explicit: explicit) { return p }
        guard var leap = leapDay(text, until: true, x) else { return nil }
        leap.yearImplicit = true
        return leap
    }

    /// Midnight starting a bare "tomorrow" or "yesterday", so as an until/since target it is a whole day like a typed date.
    private func wholeDay(_ text: String, _ x: Env) -> ParsedDate? {
        let word = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard word == "tomorrow" || word == "yesterday",
              let day = x.parser.add(.day, word == "tomorrow" ? 1 : -1, to: x.parser.startOfDay(x.now)) else { return nil }
        return ParsedDate(date: day, hasTime: false)
    }

    /// True for a bare "today", "tomorrow" or "yesterday" with no clock time.
    private static func bareDayWord(_ text: String) -> Bool {
        ["today", "tomorrow", "yesterday"].contains(text.trimmingCharacters(in: .whitespaces).lowercased())
    }

    // MARK: time zones

    private func zoneQuery(_ q0: String, _ x: Env) -> [AlfredItem]? {
        var q = q0
        if let g = ToolSupport.match(#"(?:what(?:'s| is)?\s+(?:the\s+)?)?(?:current\s+)?time(?:\s+is\s+it)?\s+(?:in|at)\s+(.+)"#, in: q) {
            if x.parser.parseTerms(g[0], signed: false) != nil { return nil }
            var hops = Self.hopSplit(g[0])
            if hops.count == 1, let c = ToolSupport.match(#"(.+?)\s+in\s+(.+)"#, in: g[0]), ZoneResolver.resolve(c[0]) != nil { hops = [c[0], c[1]] }
            if hops.count > 1, let from = ZoneResolver.resolve(hops[0]) {
                return convert(instant: x.now, src: from, isNow: true, targets: hops.dropFirst().joined(separator: ","), explicit: true, x)
            }
            return convert(instant: x.now, src: ResolvedZone(zone: x.zone), isNow: true, targets: g[0], explicit: true, x)
        }
        if q.hasPrefix("time ") { q = String(q.dropFirst(5)) }
        // "3pm in new york to tokyo" reads as "3pm new york to tokyo"
        if let g = ToolSupport.match(#"(.+?)\s+in\s+(.+?)\s+(?:to|into|in|->)\s+(.+)"#, in: q), ZoneResolver.resolve(g[1]) != nil,
           DateParser.parseClock(g[0]) != nil || ToolSupport.match("(?:.+\\s+)?(?:at\\s+)?(\(DateParser.clockPattern))", in: g[0]) != nil {
            q = g[0] + " " + g[1] + " to " + g[2]
        }
        if let g = ToolSupport.match(#"(.+?)\s+time"#, in: q), ZoneResolver.resolve(g[0]) != nil {
            return convert(instant: x.now, src: ResolvedZone(zone: x.zone), isNow: true, targets: g[0], explicit: true, x)
        }
        guard let re = try? NSRegularExpression(pattern: #"\s+(?:in|to|into)\s+|\s*->\s*"#),
              let m = re.firstMatch(in: q, range: NSRange(location: 0, length: (q as NSString).length)) else { return nil }
        let left = (q as NSString).substring(to: m.range.location)
        let right = (q as NSString).substring(from: m.range.location + m.range.length)
        // "3pm in 5 days" is a date, not a zone conversion
        if x.parser.parseTerms(right, signed: false) != nil { return nil }

        var srcZone = ResolvedZone(zone: x.zone, standard: x.parser.prefersStandard)
        var instant = x.now
        var isNow = false
        var srcNote: String?
        // "2026-10-31 01:30 + 1 day", "1 day after 2026-10-31 01:30": a date expression in the user's zone
        let offsets = x.parser.arithmeticBase(left) != nil || left.range(of: #"\s(?:after|before|from)\s"#, options: .regularExpression) != nil
        let isArithmetic = offsets && x.parser.parse(left, explicit: true) != nil
        if left == "now" {
            isNow = true
        } else if let g = ToolSupport.match(#"now\s+(.+)"#, in: left) {
            guard let z = ZoneResolver.resolve(g[0]) else { return nil }
            srcZone = z; isNow = true
        } else if !isArithmetic, let g = ToolSupport.match("(?:(.+?)\\s+)?(?:at\\s+)?(\(DateParser.clockPattern))(?:\\s+(.+))?", in: left) {
            guard let clock = DateParser.parseClock(g[1]) else { return nil }
            var trailingDay = ""
            if !g[2].isEmpty {
                if let z = ZoneResolver.resolve(g[2]) { srcZone = z } else if g[0].isEmpty { trailingDay = g[2] } else { return nil }
                // "3pm on 2026-07-01 est": a trailing day may end in a source zone
                let words = trailingDay.split(separator: " ").map(String.init)
                for cut in words.indices.dropFirst() {
                    guard let z = ZoneResolver.resolve(words[cut...].joined(separator: " ")) else { continue }
                    srcZone = z; trailingDay = words[..<cut].joined(separator: " "); break
                }
                if trailingDay.hasPrefix("on ") { trailingDay = String(trailingDay.dropFirst(3)) }
            }
            let srcParser = DateParser(zone: srcZone.zone, now: x.now, decimalSeparator: x.parser.decimalSeparator, prefersStandard: srcZone.standard)
            var day = srcParser.startOfDay(x.now)
            let dayText = trailingDay.isEmpty ? g[0] : trailingDay
            if !dayText.isEmpty {
                guard let p = srcParser.parseBase(dayText, explicit: true) else {
                    return Self.impossibleDatePart(dayText, slashes: true) ? [invalid(x)] : nil
                }
                day = srcParser.startOfDay(p.date)
            }
            guard let d = srcParser.setClock(day, clock) else { return nil }
            instant = d
            srcNote = wallClockNote(d, requested: clock, day: day, zone: srcZone, x)
        } else if let p = x.parser.parseAbsolute(left, explicit: true), !p.hasTime,
                  Self.targetNames(right).allSatisfy({ x.parser.parse($0, explicit: true) == nil }) {
            // "2026-03-01 in tokyo": that date's midnight here, shown in each target zone; "jan 1 to christmas" stays a difference
            instant = p.date
        } else if Self.targetNames(right).allSatisfy({ x.parser.parse($0, explicit: true) == nil }),
                  let p = x.parser.parse(left, explicit: true) {
            // "tomorrow in tokyo", "2026-03-08T02:30 in tokyo": that instant shown in each target zone, with any clock-change note;
            // "halloween to christmas" stays a difference and an unknown target is reported by `convert`
            instant = p.date
            srcNote = wallNote(p, x)
        } else {
            let zonesOnly = { Self.targetNames(right).allSatisfy { ZoneResolver.resolve($0) != nil } }
            return Self.impossibleDatePart(left, slashes: true) && zonesOnly() ? [invalid(x)] : nil
        }
        return convert(instant: instant, src: srcZone, isNow: isNow, targets: right, explicit: q0.hasPrefix("time "), srcNote: srcNote, x)
    }

    /// A note when the typed wall time falls in a spring-forward gap or a fall-back repeat of its zone.
    private func wallClockNote(_ d: Date, requested: (Int, Int, Int), day: Date, zone: ResolvedZone, _ x: Env) -> String? {
        let want = TimeCal.civil(day, zone.zone), got = TimeCal.civil(d, zone.zone)
        let typed = String(format: "%02d:%02d", requested.0, requested.1)
        let label = ZoneResolver.label(zone, at: d)
        if got.h != requested.0 || got.mi != requested.1 || got.d != want.d {
            return String(format: ToolSupport.tr(x.strings, "dst_gap_note", "%@ does not exist on that day (clocks skip forward); shown as %@"), typed, "\(TimeCal.fmt("H:i", d, zone.zone, x.strings)) \(label)")
        }
        for gap in [1800.0, 3600.0] {
            let later = TimeCal.civil(d.addingTimeInterval(gap), zone.zone)
            if later.h == got.h, later.mi == got.mi, later.d == got.d {
                return String(format: ToolSupport.tr(x.strings, "dst_repeat_note", "%@ happens twice that day (clocks go back); using the first"), typed)
            }
        }
        return nil
    }

    /// Splits "a to b into c" and "a -> b" on the hop words.
    private static func hopSplit(_ text: String) -> [String] {
        text.replacingOccurrences(of: #"\s+(?:to|into)\s+|\s*->\s*"#, with: "\u{1}", options: .regularExpression)
            .components(separatedBy: "\u{1}").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// Target zone names in "tokyo, paris and utc" or "tokyo -> utc".
    private static func targetNames(_ targets: String) -> [String] {
        hopSplit(targets).joined(separator: ",").components(separatedBy: CharacterSet(charactersIn: ",&")).flatMap { $0.components(separatedBy: " and ") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private func convert(instant: Date, src: ResolvedZone, isNow: Bool, targets: String, explicit: Bool, srcNote: String? = nil, _ x: Env) -> [AlfredItem]? {
        let names = Self.targetNames(targets)
        guard !names.isEmpty, !names.contains(where: \.isEmpty) else { return nil }
        let resolved = names.compactMap { ZoneResolver.resolve($0) }
        guard resolved.count == names.count else {
            // a name that is neither a zone nor a date or clock is an unknown zone, not another tool's query
            let unknown = names.filter { ZoneResolver.resolve($0) == nil && x.parser.parse($0, explicit: true) == nil && DateParser.parseClock($0) == nil }
            let mixed = unknown.contains { $0.range(of: #"\s(?:to|in|into|until|and|-)\s|->"#, options: .regularExpression) != nil }
            guard explicit, !mixed, unknown.count == names.count - resolved.count, !unknown.isEmpty else { return nil }
            return [AlfredItem(title: ToolSupport.tr(x.strings, "zone_unknown", "Unknown time zone"),
                               subtitle: String(format: ToolSupport.tr(x.strings, "zone_unknown_sub", "'%@' is not a time zone, city or abbreviation I know"), unknown.joined(separator: ", ")),
                               arg: "", valid: false)]
        }

        let srcLabel = ZoneResolver.label(src, at: instant)
        let srcText = "\(TimeCal.fmt("H:i", instant, src.zone, x.strings)) \(srcLabel) (\(TimeCal.fmt("D j M", instant, src.zone, x.strings)))"
        return resolved.map { t in
            let label = ZoneResolver.label(t, at: instant)
            let title = "\(TimeCal.fmt("H:i", instant, t.zone, x.strings)) \(label) (\(TimeCal.fmt("D j M", instant, t.zone, x.strings)))"
            let full = "\(TimeCal.fmt("l, F j, Y H:i:s", instant, t.zone, x.strings)) \(label) (UTC\(TimeCal.offset(t.zone, instant)))"
            var sub = String(format: ToolSupport.tr(x.strings, isNow ? "zone_now" : "zone_from", isNow ? "Now: %@" : "From %@"), srcText)
            for note in [src.note, t.note, srcNote].compactMap({ $0 }) { sub += "; " + note }
            var seen = Set<String>()
            for (z, l) in [(src, srcLabel), (t, label)] where z.zone.isDaylightSavingTime(for: instant) && seen.insert(l).inserted {
                sub += "; " + String(format: ToolSupport.tr(x.strings, "dst_in_effect", "%@ is daylight saving time (UTC%@)"), l, TimeCal.offset(z.zone, instant))
            }
            return row(title, sub, raw: TimeCal.iso(instant, t.zone), alt: full, x)
        }
    }
}
