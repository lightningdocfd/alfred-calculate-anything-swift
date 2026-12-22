import XCTest
@testable import CalcCore

/// Timestamps, formats and clock times against fixed clocks.
final class TimeTests: XCTestCase {
    private let ny = TimeZone(identifier: "America/New_York")!
    private final class Box: @unchecked Sendable { var value: [AlfredItem]? }
    private func eval(_ tool: Tool, _ q: String, lang: String = "en_EN", now: Date = Date(timeIntervalSince1970: 1_795_447_845)) -> [AlfredItem]? {
        let ctx = Context(strings: Strings.load(lang), now: now, dataDir: URL(fileURLWithPath: "/tmp"))
        let box = Box(), done = DispatchSemaphore(value: 0)
        Task.detached { box.value = await tool.evaluate(q, context: ctx); done.signal() }
        done.wait()
        return box.value
    }
    private func timeLocalised(_ q: String, lang: String = "en_EN", formats: [String]? = nil, now: Date = Date(timeIntervalSince1970: 1_795_447_845)) -> [AlfredItem]? {
        var o = TimeOptions(zone: ny)
        if let f = formats { o.formats = f }
        return eval(TimeTool(options: o), q, lang: lang, now: now)
    }
    private func timeIso(_ query: String) -> [AlfredItem]? {
        var opts = TimeOptions(zone: TimeZone(identifier: "America/New_York")!)
        opts.formats = ["Y-m-d H:i:s P"]
        let now = ISO8601DateFormatter().date(from: "2026-12-19T10:22:00-05:00")!
        let ctx = Context(now: now, dataDir: URL(fileURLWithPath: "/tmp"))
        final class Box: @unchecked Sendable { var value: [AlfredItem]? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let tool = TimeTool(options: opts)
        Task.detached { box.value = await tool.evaluate(query, context: ctx); done.signal() }
        done.wait()
        return box.value
    }
    private func isInvalidDate(_ items: [AlfredItem]?) -> Bool {
        items?.count == 1 && items?.first?.title == "..." && items?.first?.valid == false
    }
    // 2026-11-23 15:30:45 UTC (Monday 10:30:45 in New York)
    private let nowAmounts: TimeInterval = 1_795_447_845
    private func runAmounts(_ query: String, zone: String = "America/New_York", comma: Bool = false,
                            nowAt: TimeInterval? = nil) -> [AlfredItem]? {
        var opts = TimeOptions(zone: TimeZone(identifier: zone) ?? .current)
        opts.formats = ["Y-m-d H:i:s"]
        var settings = Settings()
        if comma { settings.decimalSeparator = ","; settings.thousandsSeparator = "." }
        let ctx = Context(settings: settings, now: Date(timeIntervalSince1970: nowAt ?? nowAmounts),
                          dataDir: URL(fileURLWithPath: "/tmp"))
        final class Box: @unchecked Sendable { var value: [AlfredItem]? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let tool = TimeTool(options: opts)
        Task.detached { box.value = await tool.evaluate(query, context: ctx); done.signal() }
        done.wait()
        return box.value
    }
    private func firstAmounts(_ query: String, zone: String = "America/New_York", comma: Bool = false,
                              nowAt: TimeInterval? = nil) -> String? {
        runAmounts(query, zone: zone, comma: comma, nowAt: nowAt)?.first?.title
    }
    private func titlesHoliday(
        _ query: String, now iso: String = "2026-12-19T10:22:00-05:00", zone: String = "America/New_York",
        format: String = "Y-m-d H:i:s P"
    ) -> [String] {
        guard let tzone = TimeZone(identifier: zone), let now = ISO8601DateFormatter().date(from: iso) else { return [] }
        var options = TimeOptions(zone: tzone)
        options.formats = [format]
        let ctx = Context(now: now, dataDir: URL(fileURLWithPath: "/tmp"))
        final class Box: @unchecked Sendable { var value: [AlfredItem]? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let tool = TimeTool(options: options)
        Task.detached { box.value = await tool.evaluate(query, context: ctx); done.signal() }
        done.wait()
        return box.value?.map(\.title) ?? []
    }
    private func itemsBounded(
        _ query: String, now iso: String = "2026-12-20T10:22:00-05:00", zone: String = "America/New_York"
    ) -> [AlfredItem] {
        guard let tzone = TimeZone(identifier: zone), let now = ISO8601DateFormatter().date(from: iso) else {
            return []
        }
        var options = TimeOptions(zone: tzone)
        options.formats = ["Y-m-d H:i:s P"]
        let ctx = Context(now: now, dataDir: URL(fileURLWithPath: "/tmp"))
        final class Box: @unchecked Sendable { var value: [AlfredItem]? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let tool = TimeTool(options: options)
        Task.detached { box.value = await tool.evaluate(query, context: ctx); done.signal() }
        done.wait()
        return box.value ?? []
    }
    private func titlesBounded(_ query: String, now iso: String = "2026-12-20T10:22:00-05:00") -> [String] {
        itemsBounded(query, now: iso).map(\.title)
    }
    private func itemsDayWord(_ query: String, now iso: String = "2026-12-20T10:22:00-05:00") -> [AlfredItem] {
        guard let tzone = TimeZone(identifier: "America/New_York"), let now = ISO8601DateFormatter().date(from: iso) else { return [] }
        var options = TimeOptions(zone: tzone)
        options.formats = ["Y-m-d H:i:s P"]
        let ctx = Context(now: now, dataDir: URL(fileURLWithPath: "/tmp"))
        final class Box: @unchecked Sendable { var value: [AlfredItem]? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let tool = TimeTool(options: options)
        Task.detached { box.value = await tool.evaluate(query, context: ctx); done.signal() }
        done.wait()
        return box.value ?? []
    }
    private func at(_ iso: String) -> TimeInterval { ISO8601DateFormatter().date(from: iso)!.timeIntervalSince1970 }
    private func timeBoundary(_ query: String, now iso: String = "2026-12-19T10:22:00-05:00") -> [AlfredItem]? {
        var opts = TimeOptions(zone: TimeZone(identifier: "America/New_York")!)
        opts.formats = ["Y-m-d H:i:s P"]
        let ctx = Context(now: Date(timeIntervalSince1970: at(iso)), dataDir: URL(fileURLWithPath: "/tmp"))
        final class Box: @unchecked Sendable { var value: [AlfredItem]? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let tool = TimeTool(options: opts)
        Task.detached { box.value = await tool.evaluate(query, context: ctx); done.signal() }
        done.wait()
        return box.value
    }
    private func t1(_ query: String, now: String = "2026-12-19T10:22:00-05:00") -> String? {
        timeBoundary(query, now: now)?.first?.title
    }
    private func runHours(_ q: String, now iso: String = "2026-12-19T10:22:00-05:00", zone: String = "America/New_York") -> [AlfredItem]? {
        var o = TimeOptions(zone: TimeZone(identifier: zone)!)
        o.formats = ["Y-m-d H:i:s P"]
        let ctx = Context(now: Date(timeIntervalSince1970: at(iso)), dataDir: URL(fileURLWithPath: "/tmp"))
        final class Box: @unchecked Sendable { var value: [AlfredItem]? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let tool = TimeTool(options: o)
        Task.detached { box.value = await tool.evaluate(q, context: ctx); done.signal() }
        done.wait()
        return box.value
    }
    private func titlesHours(_ q: String, now: String = "2026-12-19T10:22:00-05:00") -> [String] { runHours(q, now: now)?.map(\.title) ?? [] }
    private func titlesMillis(_ q: String, now iso: String = "2026-12-19T10:22:00-05:00", zone: String = "America/New_York") -> [String] {
        var o = TimeOptions(zone: TimeZone(identifier: zone)!)
        o.formats = ["Y-m-d H:i:s P"]
        let ctx = Context(now: Date(timeIntervalSince1970: at(iso)), dataDir: URL(fileURLWithPath: "/tmp"))
        final class Box: @unchecked Sendable { var value: [AlfredItem]? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let tool = TimeTool(options: o)
        Task.detached { box.value = await tool.evaluate(q, context: ctx); done.signal() }
        done.wait()
        return box.value?.map(\.title) ?? []
    }
    private func runLocalised(_ query: String, zone: String = "America/New_York", language: String = "en_EN") -> [AlfredItem]? {
        var opts = TimeOptions(zone: TimeZone(identifier: zone)!)
        opts.formats = ["Y-m-d H:i:s P"]
        var settings = Settings(); settings.language = language
        let ctx = Context(settings: settings, strings: Strings.load(language), now: Date(timeIntervalSince1970: nowAmounts),
                          dataDir: URL(fileURLWithPath: "/tmp"))
        final class Box: @unchecked Sendable { var value: [AlfredItem]? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let tool = TimeTool(options: opts)
        Task.detached { box.value = await tool.evaluate(query, context: ctx); done.signal() }
        done.wait()
        return box.value
    }
    private func firstLocalised(_ query: String, zone: String = "America/New_York", language: String = "en_EN") -> String? {
        runLocalised(query, zone: zone, language: language)?.first?.title
    }
    private func runGregorian(_ q: String, zone: String = "America/New_York", now: TimeInterval = 1_795_447_845,
                              formats: [String] = ["Y-m-d H:i:s P"]) -> [AlfredItem]? {
        var o = TimeOptions(zone: TimeZone(identifier: zone)!)
        o.formats = formats
        let ctx = Context(now: Date(timeIntervalSince1970: now), dataDir: URL(fileURLWithPath: "/tmp"))
        final class Box: @unchecked Sendable { var value: [AlfredItem]? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let tool = TimeTool(options: o)
        Task.detached { box.value = await tool.evaluate(q, context: ctx); done.signal() }
        done.wait()
        return box.value
    }
    private func firstGregorian(_ q: String, zone: String = "America/New_York", now: TimeInterval = 1_795_447_845) -> String? {
        runGregorian(q, zone: zone, now: now)?.first?.title
    }
    private let nowClock = Date(timeIntervalSince1970: 1_795_447_845)
    private func runClock(_ q: String, formats: [String]? = nil) -> [AlfredItem]? {
        var o = TimeOptions(zone: ny)
        if let f = formats { o.formats = f }
        let ctx = Context(now: nowClock, dataDir: URL(fileURLWithPath: "/tmp"))
        final class Box: @unchecked Sendable { var value: [AlfredItem]? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let tool = TimeTool(options: o)
        Task.detached { box.value = await tool.evaluate(q, context: ctx); done.signal() }
        done.wait()
        return box.value
    }
    private func titlesClock(_ q: String) -> [String]? { runClock(q)?.map(\.title) }
    private func firstClock(_ q: String) -> String? { runClock(q)?.first?.title }
    private let isoFormat = ["Y-m-d H:i:s"]
    private func runVerified(_ query: String, zone: String = "America/New_York", lang: String = "en_EN",
                             formats: [String]? = nil) -> [AlfredItem]? {
        var options = TimeOptions(zone: TimeZone(identifier: zone) ?? .current)
        options.formats = formats ?? isoFormat
        let ctx = Context(strings: Strings.load(lang), now: Date(timeIntervalSince1970: nowAmounts),
                          dataDir: URL(fileURLWithPath: "/tmp"))
        let box = Box(), done = DispatchSemaphore(value: 0)
        let tool = TimeTool(options: options)
        Task.detached { box.value = await tool.evaluate(query, context: ctx); done.signal() }
        done.wait()
        return box.value
    }
    private func firstVerified(_ query: String, zone: String = "America/New_York", formats: [String]? = nil) -> String? {
        runVerified(query, zone: zone, formats: formats)?.first?.title
    }

    func testTimeScientific() {
        XCTAssertEqual(timeLocalised("time 1e9")?.last?.title, "1000000000")
        XCTAssertEqual(timeLocalised("time +1e3 seconds")?.last?.title, "1795448845")
        XCTAssertEqual(timeLocalised("1e9 to date")?.last?.title, "1000000000")
        XCTAssertEqual(timeLocalised("in 1e3 seconds")?.last?.title, "1795448845")
    }

    func testImpossibleIsoDateWithFractionalMinutes() {
        XCTAssertTrue(isInvalidDate(timeIso("2026-02-29T12:00.5Z")), String(describing: timeIso("2026-02-29T12:00.5Z")))
        XCTAssertEqual(timeIso("2026-02-28T12:00.5Z")?.first?.valid, true)
    }

    func testExplicitUnixConversion() {
        XCTAssertEqual(round2Run("time 2026-05-01T12:00:00Z to unix").map(\.title), ["1777636800", "1777636800000"])
    }

    func testIsoFractionWithoutSecondsMeasuresMinutes() {
        XCTAssertEqual(round2Run("2026-02-28T12:00.5Z").last?.title, "1772280030")
    }

    func testIsoCommaFraction() {
        let invalid = round2Run("2026-02-29T12:00:00,5Z").first
        XCTAssertEqual(invalid?.subtitle, "Enter a valid date")
        XCTAssertEqual(invalid?.valid, false)
        XCTAssertEqual(round2Run("unix 2026-02-28T12:00:00,5Z").map(\.title), ["1772280000", "1772280000500"])
    }

    func testEndOfDayOnMidnightDSTStart() {
        XCTAssertEqual(firstAmounts("end of 2018-11-04", zone: "America/Sao_Paulo"), "2018-11-04 23:59:59")
        XCTAssertEqual(firstAmounts("start of 2018-11-04", zone: "America/Sao_Paulo"), "2018-11-04 01:00:00")
        XCTAssertEqual(firstAmounts("end of 2026-11-23"), "2026-11-23 23:59:59")
    }

    func testSkippedLocalDateIsFlagged() {
        let sub = runAmounts("2011-12-30 12:00", zone: "Pacific/Apia")?.first?.subtitle ?? ""
        XCTAssertTrue(sub.contains("2011-12-30"), sub)
        XCTAssertFalse(runAmounts("2011-12-31 12:00", zone: "Pacific/Apia")?.first?.subtitle.contains("skipped") ?? true)
    }

    func testFractionalSecondLetters() {
        XCTAssertEqual(titlesHoliday("2024-01-01T00:00:00.999Z", zone: "UTC", format: "Y-m-d H:i:s.v").first, "2024-01-01 00:00:00.999")
        XCTAssertEqual(titlesHoliday("2024-01-01T00:00:00.25Z", zone: "UTC", format: "s.u").first, "00.250000")
    }

    func testStartOfSecondAndMinute() {
        XCTAssertEqual(titlesBounded("start of minute").first, "2026-12-20 10:22:00 -05:00")
        XCTAssertEqual(titlesBounded("end of minute").first, "2026-12-20 10:22:59 -05:00")
        XCTAssertEqual(titlesBounded("start of second", now: "2026-12-20T10:22:07-05:00").first, "2026-12-20 10:22:07 -05:00")
    }

    func testCalendarFactOfInvalidDate() {
        XCTAssertEqual(itemsDayWord("what day is 2026-02-29").first?.subtitle, "Enter a valid date")
        XCTAssertEqual(itemsDayWord("time week number of 2026-02-30").first?.subtitle, "Enter a valid date")
    }

    func testMinuteAndSecondBoundaries() {
        XCTAssertEqual(t1("start of next minute"), "2026-12-19 10:23:00 -05:00")
        XCTAssertEqual(t1("end of next minute"), "2026-12-19 10:23:59 -05:00")
        XCTAssertEqual(t1("end of last minute"), "2026-12-19 10:21:59 -05:00")
        XCTAssertEqual(t1("start of this minute"), "2026-12-19 10:22:00 -05:00")
        XCTAssertEqual(t1("start of this second"), "2026-12-19 10:22:00 -05:00")
        XCTAssertEqual(t1("end of this second"), "2026-12-19 10:22:00 -05:00")
        XCTAssertEqual(t1("start of next second"), "2026-12-19 10:22:01 -05:00")
        XCTAssertEqual(t1("start of next hour"), "2026-12-19 11:00:00 -05:00")
    }

    func testOutOfRangeDayWithMonthWordIsNotClaimed() {
        for query in ["40 oct", "32 dec", "0 dec", "99 may", "may 0", "oct 40"] {
            XCTAssertNil(timeIso(query), query)
        }
        XCTAssertTrue(isInvalidDate(timeIso("31 nov")))
        XCTAssertTrue(isInvalidDate(timeIso("feb 30")))
    }

    func testImpossibleIsoDateWithFractionOrOffset() {
        for query in ["2026-02-29T12:00:00Z", "2026-02-29T12:00:00.5+02:00", "2026-02-30T12:00:00.123Z",
                      "2026-04-31T08:00:00-05:00", "2026-02-29 12:00:00+0100"] {
            XCTAssertTrue(isInvalidDate(timeIso(query)), "\(query): \(String(describing: timeIso(query)))")
        }
        XCTAssertEqual(timeIso("2026-02-28T12:00:00Z")?.first?.valid, true)
        XCTAssertEqual(timeIso("2026-02-28T12:00:00.5+02:00")?.first?.valid, true)
    }

    func testHourBoundariesStepAnHour() {
        XCTAssertEqual(titlesHours("start of next hour").first, "2026-12-19 11:00:00 -05:00")
        XCTAssertEqual(titlesHours("start of last hour").first, "2026-12-19 09:00:00 -05:00")
        XCTAssertEqual(titlesHours("end of next hour").first, "2026-12-19 11:59:59 -05:00")
        XCTAssertEqual(titlesHours("start of this hour").first, "2026-12-19 10:00:00 -05:00")
        XCTAssertEqual(titlesHours("start of next day").first, "2026-12-20 00:00:00 -05:00")
    }

    func testClockOnlyTargetRollsToNextOrPreviousDay() {
        XCTAssertEqual(titlesHours("until midnight").first, "13 hours, 38 minutes")
        XCTAssertEqual(titlesHours("hours until midnight").first, "13 hours")
        XCTAssertEqual(titlesHours("hours since midnight").first, "10 hours")
        XCTAssertEqual(titlesHours("hours until 11pm").first, "12 hours")
        XCTAssertEqual(titlesHours("hours until 9am").first, "22 hours")
        XCTAssertEqual(titlesHours("hours since 11pm").first, "11 hours")
    }

    func testDayCountsAgreeForDateOnlyTargets() {
        XCTAssertEqual(titlesHours("days until christmas").first, "6 days")
        XCTAssertEqual(titlesHours("until christmas")[1], "6 days")
    }

    func testFractionalTimestampKeepsMilliseconds() {
        XCTAssertEqual(runHours("timestamp of 9999-01-01T00:00:00.123Z")?.map(\.title), ["253370764800", "253370764800123"])
        XCTAssertEqual(runHours("timestamp of 2024-01-01T00:00:00.5Z")?.last?.title, "1704067200500")
        XCTAssertEqual(runHours("timestamp of 2024-01-01T00:00:00Z")?.last?.title, "1704067200000")
    }

    func testMillisecondsFollowTheFinalInstant() {
        XCTAssertEqual(titlesMillis("1969-12-31T23:59:59.500Z to unix"), ["-1", "-500"])
        XCTAssertEqual(titlesMillis("1970-01-01T00:00:00.500Z + 0.5 seconds to unix"), ["1", "1000"])
        XCTAssertEqual(titlesMillis("2024-01-01T00:00:00.250Z + 0.9 seconds to unix"), ["1704067201", "1704067201150"])
        XCTAssertEqual(titlesMillis("timestamp of 9999-01-01T00:00:00.123Z"), ["253370764800", "253370764800123"])
    }

    // MARK: 1 non-ASCII digits

    func testNonAsciiDigitsGiveInvalidRow() {
        for query in ["time ٢٠٢٦-١٢-٢٥", "time ٢٥/١٢/٢٠٢٦", "time ٣pm", "time ٢٠٢٦-12-25"] {
            XCTAssertEqual(firstLocalised(query), "...", query)
        }
    }

    // MARK: 4 fractional seconds

    func testTimestampKeepsMilliseconds() {
        let rows = runLocalised("timestamp of 2026-01-01T00:00:00.123Z")
        XCTAssertEqual(rows?.first?.title, "1767225600")
        XCTAssertEqual(rows?.dropFirst().first?.title, "1767225600123")
        XCTAssertEqual(runLocalised("timestamp of 2026-01-01T00:00:00Z")?.dropFirst().first?.title, "1767225600000")
    }

    // MARK: 5 time in N days

    func testTimeInDurationIsADate() {
        let title = firstLocalised("time in 5 days")
        XCTAssertEqual(title, firstLocalised("time 5 days from now"))
        XCTAssertEqual(title?.prefix(10), "2026-11-28")
    }

    // MARK: 9 start / end of

    func testStartEndOfDatesAndRelativePeriods() {
        XCTAssertEqual(firstLocalised("end of february 2028"), "2028-02-29 23:59:59 -05:00")
        XCTAssertEqual(firstLocalised("start of march 2027"), "2027-03-01 00:00:00 -05:00")
        XCTAssertEqual(firstLocalised("end of 2026-06-15"), "2026-06-15 23:59:59 -04:00")
        XCTAssertEqual(firstLocalised("start of next month"), "2026-12-01 00:00:00 -05:00")
        XCTAssertEqual(firstLocalised("end of next month"), "2026-12-31 23:59:59 -05:00")
        XCTAssertEqual(firstLocalised("end of month"), "2026-11-30 23:59:59 -05:00")
        XCTAssertEqual(firstLocalised("end of 2026"), "2026-12-31 23:59:59 -05:00")
    }

    // MARK: 10 localized words

    func testLocalizedDayWords() {
        let tomorrow = firstLocalised("time tomorrow")
        XCTAssertEqual(firstLocalised("time imorgon", language: "sv_SE"), tomorrow)
        XCTAssertEqual(firstLocalised("time igår", language: "sv_SE"), firstLocalised("time yesterday"))
        XCTAssertEqual(firstLocalised("time idag", language: "sv_SE"), firstLocalised("time today"))
        XCTAssertEqual(firstLocalised("time mañana", language: "es_ES"), tomorrow)
        XCTAssertEqual(firstLocalised("time ayer", language: "es_ES"), firstLocalised("time yesterday"))
        XCTAssertEqual(firstLocalised("time hoy", language: "es_ES"), firstLocalised("time today"))
    }

    // MARK: 11 bare DST gap note

    func testBareGapTimeShowsNote() {
        let rows = runLocalised("time 2026-03-08 02:30")
        XCTAssertEqual(rows?.first?.title, "2026-03-08 03:30:00 -04:00")
        XCTAssertTrue(rows?.first?.subtitle.contains("does not exist") ?? false, rows?.first?.subtitle ?? "nil")
        XCTAssertFalse(runLocalised("time 2026-03-08 03:30")?.first?.subtitle.contains("does not exist") ?? true)
    }

    // MARK: DST gaps

    func testNewYorkGapAllPathsShiftForward() {
        // 2026-03-08 02:30 does not exist in New York.
        let want = "2026-03-08 03:30:00 -04:00"
        XCTAssertEqual(firstGregorian("2026-03-08 02:30"), want)
        XCTAssertEqual(firstGregorian("2026-03-08 02:30:00"), want)
        XCTAssertEqual(firstGregorian("march 8, 2026 2:30am"), want)
        XCTAssertEqual(firstGregorian("8 march 2026 2:30 am"), want)
        XCTAssertEqual(firstGregorian("2026-03-08 at 2:30am"), want)
        XCTAssertEqual(firstGregorian("2026-03-07 02:30 + 1 day"), want)
        XCTAssertEqual(firstGregorian("2026-03-01 02:30 + 1 week"), want)
        XCTAssertEqual(firstGregorian("2026-02-08 02:30 + 1 month"), want)
        XCTAssertEqual(firstGregorian("2025-03-08 02:30 + 1 year"), want)
        // "tomorrow 2:30am" when now is 2026-03-07 12:00 New York
        let now = TimeInterval(1_772_902_800)  // 2026-03-07 17:00 UTC
        XCTAssertEqual(firstGregorian("tomorrow 2:30am", now: now), want)
        XCTAssertEqual(firstGregorian("tomorrow at 2:30am", now: now), want)
    }

    func testLordHoweGap() {
        // DST starts 2026-10-04 02:00 -> 02:30 (30 minute shift); 02:15 does not exist.
        XCTAssertEqual(firstGregorian("2026-10-04 02:15", zone: "Australia/Lord_Howe"), "2026-10-04 02:45:00 +11:00")
        XCTAssertEqual(firstGregorian("october 4, 2026 2:15am", zone: "Australia/Lord_Howe"), "2026-10-04 02:45:00 +11:00")
        XCTAssertEqual(firstGregorian("2026-10-03 02:15 + 1 day", zone: "Australia/Lord_Howe"), "2026-10-04 02:45:00 +11:00")
    }

    func testAucklandGap() {
        XCTAssertEqual(firstGregorian("2026-09-27 02:30", zone: "Pacific/Auckland"), "2026-09-27 03:30:00 +13:00")
        XCTAssertEqual(firstGregorian("september 27, 2026 2:30am", zone: "Pacific/Auckland"), "2026-09-27 03:30:00 +13:00")
    }

    func testOrdinaryAndAmbiguousTimesUnchanged() {
        XCTAssertEqual(firstGregorian("2026-03-08 01:30"), "2026-03-08 01:30:00 -05:00")
        XCTAssertEqual(firstGregorian("2026-03-08 03:30"), "2026-03-08 03:30:00 -04:00")
        // Fall back: 01:30 occurs twice on 2026-11-01; the first (EDT) one is used.
        XCTAssertEqual(firstGregorian("2026-11-01 01:30"), "2026-11-01 01:30:00 -04:00")
    }

    // MARK: proleptic Gregorian

    func testBefore1582IsProleptic() {
        XCTAssertEqual(firstGregorian("1500-03-01", zone: "UTC"), "1500-03-01 00:00:00 +00:00")
        XCTAssertEqual(firstGregorian("time 1500-02-29", zone: "UTC"), "...")  // 1500 is not a Gregorian leap year
        XCTAssertEqual(firstGregorian("1582-10-10", zone: "UTC"), "1582-10-10 00:00:00 +00:00")  // inside the Julian cutover gap
        XCTAssertEqual(firstGregorian("1582-10-04 + 1 day", zone: "UTC"), "1582-10-05 00:00:00 +00:00")
        XCTAssertEqual(firstGregorian("1000-01-01 + 1 day", zone: "UTC"), "1000-01-02 00:00:00 +00:00")
        // Known proleptic Gregorian instants: 1000-01-01 = -30610224000, 0001-01-01 = -62135596800.
        let ts = runGregorian("1000-01-01 to timestamp", zone: "UTC")
        XCTAssertEqual(ts?.first?.title, "-30610224000")
        XCTAssertEqual(runGregorian("0001-01-01 to timestamp", zone: "UTC")?.first?.title, "-62135596800")
    }

    func testMultipleTargets() {
        XCTAssertEqual(titlesClock("9am PST to CET, JST"), ["18:00 CET (Mon 23 Nov)", "02:00 JST (Tue 24 Nov)"])
        XCTAssertEqual(titlesClock("9am pst to cet and jst")?.count, 2)
    }

    func testMidnightRollover() {
        XCTAssertEqual(titlesClock("11pm est in utc"), ["04:00 UTC (Tue 24 Nov)"])
        XCTAssertEqual(titlesClock("1am tokyo to new york"), ["11:00 EST (Mon 23 Nov)"])
        XCTAssertEqual(titlesClock("2026-11-23 01:00 tokyo to new york"), ["11:00 EST (Sun 22 Nov)"])
        XCTAssertEqual(titlesClock("midnight utc to tokyo"), ["09:00 JST (Mon 23 Nov)"])
        XCTAssertEqual(titlesClock("noon utc to tokyo"), ["21:00 JST (Mon 23 Nov)"])
    }

    // MARK: relative dates

    func testNowRows() {
        let r = runClock("now")
        XCTAssertEqual(r?.map(\.title), ["November 23rd, 2026, 10:30:45 am", "1795447845"])
        XCTAssertEqual(r?[0].subtitle, "Format F jS, Y, g:i:s a")
        XCTAssertEqual(r?[1].subtitle, "Timestamp")
        XCTAssertEqual(titlesClock("time"), titlesClock("now"))
    }

    func testTodayTomorrowYesterday() {
        XCTAssertEqual(titlesClock("today"), ["November 23rd, 2026, 12:00:00 am", "10 hours, 30 minutes, 45 seconds ago", "1795410000"])
        XCTAssertEqual(titlesClock("tomorrow"), ["November 24th, 2026, 10:30:45 am", "1 day", "1795534245"])
        XCTAssertEqual(titlesClock("yesterday")?.prefix(2).map { $0 }, ["November 22nd, 2026, 10:30:45 am", "1 day ago"])
    }

    func testNextLastUnits() {
        XCTAssertEqual(firstClock("next week"), "November 30th, 2026, 10:30:45 am")
        XCTAssertEqual(firstClock("last month"), "October 23rd, 2026, 10:30:45 am")
        XCTAssertEqual(firstClock("next year"), "November 23rd, 2027, 10:30:45 am")
    }

    func testWorkdays() {
        XCTAssertEqual(firstClock("time + 3 workdays"), "November 26th, 2026, 10:30:45 am")
        XCTAssertEqual(firstClock("today + 5 workdays"), "November 30th, 2026, 12:00:00 am")
        XCTAssertEqual(firstClock("friday + 1 weekday"), "November 30th, 2026, 12:00:00 am")
        XCTAssertEqual(firstClock("today - 1 weekday"), "November 20th, 2026, 12:00:00 am")
    }

    // MARK: timestamps and formats

    func testTimestampToDate() {
        XCTAssertEqual(titlesClock("1700000000"), ["November 14th, 2023, 5:13:20 pm", "3 years, 8 days, 17 hours, 17 minutes, 25 seconds ago", "1700000000"])
        XCTAssertEqual(firstClock("time 1577836800"), "December 31st, 2019, 7:00:00 pm")
        XCTAssertEqual(firstClock("@1700000000"), "November 14th, 2023, 5:13:20 pm")
        XCTAssertEqual(firstClock("1700000000000"), "November 14th, 2023, 5:13:20 pm")
        XCTAssertEqual(firstClock("1700000000 to date"), "November 14th, 2023, 5:13:20 pm")
        XCTAssertEqual(runClock("1700000000")?.last?.arg, "1700000000")
        XCTAssertNil(runClock("12345"))
    }

    func testDateToTimestamp() {
        XCTAssertEqual(titlesClock("2024-01-05 to timestamp"), ["1704430800", "1704430800000"])
        XCTAssertEqual(firstClock("timestamp 2024-01-05"), "1704430800")
        XCTAssertEqual(firstClock("now to unix"), "1795447845")
        XCTAssertEqual(runClock("2024-01-05 to timestamp")?[0].subtitle, "Unix timestamp of 2024-01-05 00:00:00")
    }

    func testAbsoluteFormats() {
        XCTAssertEqual(firstClock("2024-01-05"), "January 5th, 2024, 12:00:00 am")
        XCTAssertEqual(firstClock("2024-01-05 18:30"), "January 5th, 2024, 6:30:00 pm")
        XCTAssertEqual(firstClock("2024-01-05T18:30:00Z"), "January 5th, 2024, 1:30:00 pm")
        XCTAssertEqual(firstClock("2024-01-05T18:30:00+02:00"), "January 5th, 2024, 11:30:00 am")
        XCTAssertEqual(firstClock("time 31 December, 2021 18:00:00"), "December 31st, 2021, 6:00:00 pm")
        XCTAssertEqual(firstClock("time 31/12/2021 18:00:00"), "December 31st, 2021, 6:00:00 pm")
        XCTAssertEqual(firstClock("time 12/31/2021 18:00:00"), "December 31st, 2021, 6:00:00 pm")
        XCTAssertEqual(firstClock("5 may 2024"), "May 5th, 2024, 12:00:00 am")
        XCTAssertEqual(firstClock("mar 2"), "March 2nd, 2026, 12:00:00 am")
        XCTAssertEqual(firstClock("december 22, 2025 3pm"), "December 22nd, 2025, 3:00:00 pm")
    }

    func testCustomFormats() {
        let r = runClock("2024-03-10 15:00", formats: ["Y-m-d H:i:s", " D, d M Y O T N z t L ", "l \\t\\h\\e jS \\o\\f F"])
        XCTAssertEqual(r?[0].title, "2024-03-10 15:00:00")
        XCTAssertEqual(r?[0].subtitle, "Format Y-m-d H:i:s")
        XCTAssertEqual(r?[1].title, "Sun, 10 Mar 2024 -0400 EDT 7 69 31 1")
        XCTAssertEqual(r?[2].title, "Sunday the 10th of March")
    }

    func testInvalidCalendarDateRejected() {
        let r = runClock("time 31-11-2019 - 21-11-2019")
        XCTAssertEqual(r?.first?.title, "...")
        XCTAssertEqual(r?.first?.valid, false)
        XCTAssertEqual(runClock("2024-02-30")?.first?.subtitle, "Enter a valid date")
    }

    func testStartAndEndOf() {
        XCTAssertEqual(firstClock("start of year"), "January 1st, 2026, 12:00:00 am")
        XCTAssertEqual(firstClock("end of year"), "December 31st, 2026, 11:59:59 pm")
        XCTAssertEqual(firstClock("time start of 2021"), "January 1st, 2021, 12:00:00 am")
        XCTAssertEqual(firstClock("time end of 2021"), "December 31st, 2021, 11:59:59 pm")
        XCTAssertEqual(firstClock("end of month"), "November 30th, 2026, 11:59:59 pm")
        XCTAssertEqual(firstClock("start of week"), "November 23rd, 2026, 12:00:00 am")
        XCTAssertEqual(firstClock("end of week"), "November 29th, 2026, 11:59:59 pm")
    }

    func testKeywordAndInvalid() {
        let bad = runClock("time banana")
        XCTAssertEqual(bad?.count, 1)
        XCTAssertEqual(bad?.first?.valid, false)
        XCTAssertEqual(bad?.first?.subtitle, "Enter a valid date")
        XCTAssertNil(runClock("banana"))
    }

    func testHostileInputsDoNotCrash() {
        let inputs = ["99999999999999999999999", "@99999999999999999999", "in 99999999999999 years", "today + 1e9 days", "-5 days ago", "00:00 to 25:99",
                      "25pm utc to tokyo", "13pm utc to tokyo", "0am utc to tokyo", "9:75am utc to tokyo", "utc+99 to utc", "now in ,", "now in , ,", " to ", " - ",
                      "time -", "time to", "2024-13-45", "0000-00-00", "start of", "end of 99999", "days until", "days until days until", "1/1/1 - 2/2/2",
                      "31 feb 2024", "next", "last", "in", "ago", "+", "- 3 days", "3 days -", "2024-01-05 + 99999999 days", "9999999999999 days ago"]
        for q in inputs { _ = runClock(q); _ = runClock("time " + q) }
        XCTAssertEqual(runClock("31 feb 2024")?.first?.valid, false)
        XCTAssertNil(runClock("25pm utc to tokyo"))
    }

    // MARK: clock-first phrasings

    func testClockBeforeDay() {
        XCTAssertEqual(firstVerified("2:30am tomorrow"), "2026-11-24 02:30:00")
        XCTAssertEqual(firstVerified("3pm tomorrow"), "2026-11-24 15:00:00")
        XCTAssertEqual(firstVerified("noon tomorrow"), "2026-11-24 12:00:00")
        XCTAssertEqual(firstVerified("5pm friday"), "2026-11-27 17:00:00")
        XCTAssertEqual(firstVerified("time 3pm tomorrow"), "2026-11-24 15:00:00")
        XCTAssertEqual(firstVerified("tomorrow 3pm"), "2026-11-24 15:00:00")
        XCTAssertEqual(firstVerified("friday 5pm"), "2026-11-27 17:00:00")
    }

    // MARK: bare clocks

    func testBareClockWithTimePrefix() {
        XCTAssertEqual(firstVerified("time 12am"), "2026-11-23 00:00:00")
        XCTAssertEqual(firstVerified("time noon"), "2026-11-23 12:00:00")
        XCTAssertEqual(firstVerified("time midnight"), "2026-11-23 00:00:00")
        XCTAssertEqual(firstVerified("time 3pm"), "2026-11-23 15:00:00")
        XCTAssertEqual(firstVerified("time 15:45"), "2026-11-23 15:45:00")
    }

    func testBareClockWithoutPrefixIsNotClaimed() {
        for query in ["3pm", "noon", "12am", "5 pm to nm", "5 pm", "15:00"] { XCTAssertNil(runVerified(query), query) }
        XCTAssertEqual(firstVerified("3pm in PT"), "12:00 PST (Mon 23 Nov)")
    }

    // MARK: performance

    func testHostileInputsAreFast() {
        let cases = ["time " + String(repeating: "- ", count: 5000),
                     "3pm " + String(repeating: "tokyo in ", count: 1500),
                     "time " + String(repeating: "1 to ", count: 2000),
                     "days between " + String(repeating: "2026-01-01 and ", count: 700),
                     "3pm EST in " + String(repeating: "tokyo, ", count: 1500)]
        for query in cases {
            let start = Date()
            _ = runVerified(query)
            let millis = Date().timeIntervalSince(start) * 1000
            XCTAssertLessThan(millis, 50, "\(query.prefix(24)) took \(millis) ms")
        }
    }

    // MARK: localisation

    func testEnglishNamesUnchanged() {
        let rows = runVerified("2026-11-23", formats: ["l, j F Y", "D M"])?.prefix(2).map(\.title)
        XCTAssertEqual(rows, ["Monday, 23 November 2026", "Mon Nov"])
    }

    func testLocalisedFormatNames() {
        let spanish = runVerified("2026-11-23", lang: "es_ES", formats: ["l, j F Y", "D M"])
        XCTAssertEqual(spanish?.prefix(2).map(\.title), ["lunes, 23 noviembre 2026", "lun nov"])
        let swedish = runVerified("2026-11-23", lang: "sv_SE", formats: ["l, j F Y", "D M"])
        XCTAssertEqual(swedish?.prefix(2).map(\.title), ["måndag, 23 november 2026", "mån nov"])
    }

    func testLocalisedTimespanAndTimestamp() {
        let spanish = runVerified("2026-11-20", lang: "es_ES")
        XCTAssertEqual(spanish?[1].title, "hace 3 días, 10 horas, 30 minutos, 45 segundos")
        XCTAssertEqual(spanish?[1].subtitle, "Intervalo")
        XCTAssertEqual(spanish?[2].subtitle, "Marca de tiempo")
        let swedish = runVerified("2026-11-20", lang: "sv_SE")
        XCTAssertEqual(swedish?[1].title, "3 dagar, 10 timmar, 30 minuter, 45 sekunder sedan")
        XCTAssertEqual(swedish?[1].subtitle, "Tidsintervall")
        XCTAssertEqual(swedish?[2].subtitle, "Tidsstämpel")
        XCTAssertEqual(runVerified("2026-11-20")?[1].title, "3 days, 10 hours, 30 minutes, 45 seconds ago")
    }

    func testLocalisedUnixTimestamp() {
        let spanish = runVerified("timestamp of 2026-11-20", lang: "es_ES")
        XCTAssertEqual(spanish?[0].subtitle, "Marca de tiempo Unix de 2026-11-20 00:00:00")
        XCTAssertEqual(spanish?[1].subtitle, "Milisegundos")
        let swedish = runVerified("timestamp of 2026-11-20", lang: "sv_SE")
        XCTAssertEqual(swedish?[0].subtitle, "Unix-tidsstämpel för 2026-11-20 00:00:00")
        XCTAssertEqual(swedish?[1].subtitle, "Millisekunder")
        XCTAssertEqual(runVerified("timestamp of 2026-11-20")?[1].subtitle, "Milliseconds")
    }
}
