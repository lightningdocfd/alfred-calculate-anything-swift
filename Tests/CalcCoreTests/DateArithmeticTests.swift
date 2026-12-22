import XCTest
@testable import CalcCore

/// Date differences, offsets, business days and holidays.
final class DateArithmeticTests: XCTestCase {
    private func runArithmetic(_ q: String) -> [AlfredItem]? { blocking(TimeTool(options: TimeOptions(zone: TimeZone(identifier: "America/New_York")!)), q) }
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
    private let fixedNow = Date(timeIntervalSince1970: 1_795_447_845)
    private func itemsWorkflow(_ query: String, _ settings: Settings = Settings(), language: String = "en_EN") async
        -> [AlfredItem] {
        let ctx = Context(settings: settings, strings: Strings.load(language), rates: StubRatesWorkflow(),
                          now: fixedNow, dataDir: URL(fileURLWithPath: NSTemporaryDirectory()))
        return await Engine(tools: DefaultEngine.tools(settings: settings)).run(query, context: ctx).items
    }
    private func titlesWorkflow(_ query: String, _ settings: Settings = Settings()) async -> [String] {
        await itemsWorkflow(query, settings).map(\.title)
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
    private func titlesOperand(
        _ query: String, now iso: String = "2026-12-19T10:22:00-05:00", zone: String = "America/New_York"
    ) -> [String] {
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
    /// Runs a full-engine query on another thread and fails if it takes longer than `limit` seconds.
    private func finishes(_ query: String, within limit: Double) -> Bool {
        let done = DispatchSemaphore(value: 0)
        Thread.detachNewThread { _ = round2Run(query); done.signal() }
        return done.wait(timeout: .now() + limit) == .success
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
    private func titlesDayWord(_ query: String, now iso: String = "2026-12-20T10:22:00-05:00") -> [String] { itemsDayWord(query, now: iso).map(\.title) }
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
    private func firstBoundary(_ query: String) -> String? { round2Run(query).first?.title }
    private func isInvalidDate(_ items: [AlfredItem]?) -> Bool {
        items?.count == 1 && items?.first?.title == "..." && items?.first?.valid == false
    }
    private func timeImpossible(_ query: String) -> [AlfredItem]? {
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

    func testWeekdayDayOfYearAndWeek() {
        XCTAssertEqual(runArithmetic("time weekday of 2027-03-14")?.map(\.title), ["Sunday", "Day 73 / 365", "Week 10"])
        XCTAssertEqual(runArithmetic("what day is 2026-12-25")?.first?.title, "Friday")
        XCTAssertEqual(runArithmetic("time day of the year of 2026-12-25")?.first?.title, "Day 359 / 365")
        XCTAssertEqual(runArithmetic("time day of the year of 2028-12-31")?.first?.title, "Day 366 / 366")
        XCTAssertEqual(runArithmetic("time week number of 2026-12-25")?.first?.title, "Week 52")
        XCTAssertEqual(runArithmetic("time what day is it")?.first?.title, "Monday")
        XCTAssertEqual(runArithmetic("time weekday of 2027-03-14")?.first?.mods?.cmd?.arg, "Sunday")
    }

    func testAfterBeforeAndIn() {
        XCTAssertTrue(runArithmetic("time 10 days after 2026-12-25")?.first?.title.hasPrefix("January 4th, 2027") == true)
        XCTAssertTrue(runArithmetic("time 2 weeks before 2026-12-25")?.first?.title.hasPrefix("December 11th, 2026") == true)
        XCTAssertEqual(runArithmetic("time 3pm in 5 days")?.first?.title, "November 28th, 2026, 3:00:00 pm")
        XCTAssertTrue(runArithmetic("time 5 business days after 2026-12-25")?.first?.title.hasPrefix("January 1st, 2027") == true)
        XCTAssertEqual(runArithmetic("time 3pm in Narnia")?.first?.title, "Unknown time zone")
        XCTAssertTrue(runArithmetic("time 3pm in Tokyo")?.first?.title.contains("JST") == true)
        XCTAssertEqual(runArithmetic("time 10 days after nonsense")?.first?.valid, false)
    }

    func testBusinessDays() {
        XCTAssertEqual(runArithmetic("time business days between 2026-11-01 and 2026-11-30")?.first?.title, "21 days")
        XCTAssertEqual(runArithmetic("time business days until 2026-11-30")?.first?.title, "5 days")
        XCTAssertEqual(runArithmetic("time business days since 2026-11-16")?.first?.title, "5 days")
        XCTAssertEqual(runArithmetic("time business days until 2026-11-16")?.first?.title, "5 days ago")
        XCTAssertEqual(runArithmetic("time working days until 2026-11-23")?.first?.title, "0 days")
        XCTAssertEqual(runArithmetic("time business days since 2026-11-29")?.first?.title, "4 days")
        XCTAssertEqual(runArithmetic("time business days until 9999-12-31")?.first?.valid, true)
        XCTAssertEqual(runArithmetic("time business days between 2024-02-26 and 2024-03-04")?.first?.title, "5 days")
        XCTAssertEqual(runArithmetic("time business days between 1969-12-29 and 1970-01-05")?.first?.title, "5 days")
        XCTAssertEqual(runArithmetic("time business days until 2026-11-30")?.first?.mods?.cmd?.arg, "5")
    }

    func testSinceUsesItsOwnSubtitle() {
        for (lang, want) in [("en_EN", "days since 1 january"), ("es_ES", "días desde el 1 de enero de 2026"), ("sv_SE", "dagar sedan 1 januari 2026")] {
            var s = Settings(); s.language = lang
            let ctx = Context(settings: s, strings: Strings.load(lang), dataDir: FileManager.default.temporaryDirectory)
            let sem = DispatchSemaphore(value: 0)
            final class Box: @unchecked Sendable { var v: [AlfredItem]? }
            let box = Box()
            Task { box.v = await TimeTool().evaluate("days since 1 january", context: ctx); sem.signal() }
            sem.wait()
            XCTAssertEqual(box.v?.first?.subtitle, want, lang)
        }
    }

    // MARK: sub-second now

    func testRelativePhraseIgnoresSubSecondNow() {
        let base = 1_795_447_845.0
        var instants = [base.nextUp, (base + 1).nextDown, (base + 1).nextDown.nextDown, base + 0.5, base + 0.999_999_9]
        for i in 0..<400 { instants.append(base + Double(i) * 0.123_456_7 + 1_000_000 * Double(i % 7)) }
        for t in instants {
            let now = Date(timeIntervalSince1970: t)
            let frac = now.timeIntervalSince1970
            for q in ["5 days ago", "3 weeks ago", "2 months ago", "1 year ago", "5 days from now"] {
                let titles = timeLocalised(q, now: now)?.map(\.title) ?? []
                XCTAssertFalse(titles.contains { $0.contains("23 hours") || $0.contains("59 minutes") }, "\(q) @\(frac): \(titles)")
            }
            XCTAssertEqual(timeLocalised("5 days ago", now: now)?[1].title, "5 days ago", "@\(frac)")
        }
    }

    // 1.1 business days
    func testBusinessDaysMidWeekBoundaries() async {
        let thuFri = await titlesWorkflow("time business days between 2026-11-26 and 2026-11-27")
        XCTAssertEqual(thuFri.first, "1 day")
        let satSun = await titlesWorkflow("time business days between 2026-11-28 and 2026-11-29")
        XCTAssertEqual(satSun.first, "0 days")
        let friMon = await titlesWorkflow("time business days between 2026-11-27 and 2026-11-30")
        XCTAssertEqual(friMon.first, "1 day")
        let sunMon = await titlesWorkflow("time business days between 2026-11-29 and 2026-11-30")
        XCTAssertEqual(sunMon.first, "1 day")
        let monFri = await titlesWorkflow("time business days between 2026-11-23 and 2026-11-27")
        XCTAssertEqual(monFri.first, "4 days")
    }

    func testUntilTodayWithoutYearDoesNotRollOver() async {
        let today = TimeCal.civil(fixedNow, TimeZone.current)
        let text = String(format: "%04d-%02d-%02d", today.y, today.m, today.d)
        let result = await titlesWorkflow("days until \(text)")
        XCTAssertFalse(result.first?.contains("365") == true, "\(result)")
        let implicit = await titlesWorkflow("days until \(today.d) \(["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"][today.m - 1])")
        XCTAssertNotEqual(implicit.first, "365 days", "\(implicit)")
    }

    func testUnsignedTermsFollowTheLastSign() {
        XCTAssertEqual(firstAmounts("time 2026-12-25 + 1 week 2 days"), "2027-01-03 00:00:00")
        XCTAssertEqual(firstAmounts("time 2026-12-25 - 1 week 2 days"), "2026-12-16 00:00:00")
        XCTAssertEqual(firstAmounts("time +1 week 2 days"), "2026-12-02 10:30:45")
        XCTAssertEqual(firstAmounts("time 2026-12-25 + 1 week + 2 days"), "2027-01-03 00:00:00")
    }

    func testBusinessDaysUntilToday() {
        // 2026-12-19 04:00 UTC is 23:00 on Friday 18 December in New York; the next instant is Saturday 19th
        let lateFriday: TimeInterval = 1_797_652_800 - 3600
        XCTAssertEqual(firstAmounts("business days until dec 18", nowAt: lateFriday), "0 days")
        XCTAssertEqual(firstAmounts("days until dec 18", nowAt: lateFriday), "0 days")
    }

    func testBusinessDaysUntilLeapDay() {
        XCTAssertNotNil(runAmounts("business days until feb 29")?.first(where: { $0.valid }))
    }

    func testSkippedDayIsNotABusinessDay() {
        XCTAssertEqual(firstAmounts("business days between 2011-12-29 and 2011-12-31", zone: "Pacific/Apia"), "0 days")
        XCTAssertEqual(firstAmounts("business days between 2011-12-28 and 2011-12-31", zone: "Pacific/Apia"), "1 day")
    }

    func testBareHolidayRollsToNextOccurrence() {
        XCTAssertEqual(titlesHoliday("new year").first, "2027-01-01 00:00:00 -05:00")
        XCTAssertEqual(titlesHoliday("christmas").first, "2026-12-25 00:00:00 -05:00")
        XCTAssertEqual(titlesHoliday("new year 2026").first, "2026-01-01 00:00:00 -05:00")
    }

    func testNegativeRelativeTermIsNotADate() {
        XCTAssertFalse(titlesHoliday("today - -1 days").contains("0 days"))
        XCTAssertEqual(titlesHoliday("today - -1 days").first, "2026-12-20 00:00:00 -05:00")
        XCTAssertEqual(titlesHoliday("today + -1 days").first, "2026-12-18 00:00:00 -05:00")
        XCTAssertEqual(titlesHoliday("today - 1 days").first, "2026-12-18 00:00:00 -05:00")
    }

    func testDaysUntilClockTimeAgreesWithTotalDays() {
        XCTAssertEqual(titlesHoliday("days until 2026-12-20 08:00").first, "21 hours")
        XCTAssertEqual(titlesHoliday("until 2026-12-20 08:00").dropFirst().first, "0 days")
        XCTAssertEqual(titlesHoliday("days until 2026-12-22 08:00").first, "2 days")
        XCTAssertEqual(titlesHoliday("days until 2026-12-25").first, "6 days")
    }

    func testPairedHolidaysResolveRelativeToEachOther() {
        XCTAssertEqual(titlesHoliday("christmas to new year", now: "2026-12-26T10:00:00-05:00").first, "7 days")
        XCTAssertEqual(titlesHoliday("christmas to new year").first, "7 days")
        XCTAssertEqual(titlesHoliday("jan 5 to jan 1").first, "4 days")
    }

    func testSpaceAfterOperandMinus() {
        XCTAssertEqual(titlesOperand("today - - 1 days").first, "2026-12-20 00:00:00 -05:00")
        XCTAssertEqual(titlesOperand("today + - 1 days").first, "2026-12-18 00:00:00 -05:00")
        XCTAssertEqual(titlesOperand("today - -1 days").first, "2026-12-20 00:00:00 -05:00")
    }

    func testYearlessPairsAgreeAcrossSpellings() {
        XCTAssertEqual(titlesOperand("new year to christmas").dropFirst().first, "358 days")
        XCTAssertEqual(titlesOperand("jan 1 to christmas").dropFirst().first, "358 days")
        XCTAssertEqual(titlesOperand("new year to dec 25").dropFirst().first, "358 days")
        XCTAssertEqual(titlesOperand("jan 5 to jan 1").dropFirst().first, "4 days")
        XCTAssertEqual(titlesOperand("christmas to new year").dropFirst().first, "7 days")
        XCTAssertEqual(titlesOperand("christmas to new year", now: "2026-12-26T10:00:00-05:00").dropFirst().first, "7 days")
        XCTAssertEqual(titlesOperand("dec 31 to june 1").dropFirst().first, "152 days")
    }

    func testDaysUntilClockUnderAnHourShowsMinutes() {
        XCTAssertEqual(titlesOperand("days until 00:30", now: "2026-12-19T00:14:00-05:00").first, "16 minutes")
        XCTAssertEqual(titlesOperand("days until 02:30", now: "2026-12-19T00:14:00-05:00").first, "2 hours")
    }

    func testHoursBetweenDates() {
        XCTAssertEqual(titlesOperand("hours between march 8 2026 and march 9 2026").first, "23 hours")
        XCTAssertEqual(titlesOperand("days between march 8 2026 and march 9 2026").dropFirst().first, "1 day")
    }

    func testManySpelledTermsThenJunkDoesNotHang() {
        for count in [10, 13, 16, 20, 25] {
            let queries = [
                "time today - 1 day" + String(repeating: " 1 day", count: count) + " zz",
                "time today" + String(repeating: " - 1 day", count: count) + " zz",
                "today" + String(repeating: " - -1 day,", count: count) + " zz",
                "today + 1 day" + String(repeating: " , and 2 hours", count: count) + " zz"
            ]
            for query in queries { XCTAssertTrue(finishes(query, within: 2), "\(count) terms: \(query)") }
        }
        XCTAssertEqual(titlesBounded("today - 1 day 1 day 1 day").first, "2026-12-17 00:00:00 -05:00")
        XCTAssertEqual(titlesBounded("today - 1 day - -1 day, and 2 days").first, "2026-12-18 00:00:00 -05:00")
        XCTAssertEqual(titlesBounded("today + 1 day and 2 days").first, "2026-12-23 00:00:00 -05:00")
    }

    func testDaysBetweenYearlessLeapDayInCommonYear() {
        XCTAssertEqual(titlesBounded("days between feb 29 and mar 1").dropFirst().first, "1 day")
        XCTAssertEqual(titlesBounded("feb 28 to feb 29").dropFirst().first, "1 day")
    }

    func testYearlessLeapDayIsNotShiftedToFebruary28() {
        let rows = itemsBounded("new year to feb 29", now: "2028-12-20T10:22:00-05:00")
        XCTAssertEqual(rows.dropFirst().first?.title, "59 days")
        XCTAssertEqual(rows.first?.subtitle, "Time difference between 2028-01-01 00:00:00 and 2028-02-29 00:00:00")
    }

    func testRolledHolidayIsShiftedBack() {
        let rows = itemsBounded("halloween to christmas")
        XCTAssertEqual(rows.dropFirst().first?.title, "55 days")
        XCTAssertEqual(rows.first?.subtitle, "Time difference between 2026-10-31 00:00:00 and 2026-12-25 00:00:00")
    }

    func testTodayAndTomorrowUseTheSameTimeOfDay() {
        XCTAssertEqual(titlesBounded("hours between today and tomorrow").first, "24 hours")
        XCTAssertEqual(titlesBounded("hours between today and tomorrow")[1], "1 day")
        XCTAssertEqual(titlesBounded("yesterday to tomorrow").first, "2 days")
    }

    func testBareDayWordAgainstDateIsWholeDay() {
        XCTAssertEqual(titlesDayWord("days between tomorrow and christmas").dropFirst().first, "4 days")
        XCTAssertEqual(titlesDayWord("days between yesterday and 2026-12-25").dropFirst().first, "6 days")
        XCTAssertEqual(titlesDayWord("hours between 2026-12-20 and tomorrow").first, "24 hours")
        XCTAssertEqual(titlesDayWord("time tomorrow to 2026-12-25").dropFirst().first, "4 days")
        XCTAssertEqual(titlesDayWord("hours between tomorrow and 2026-12-22 10:22").first, "24 hours")
    }

    func testYearlessLeapDayEverywhere() {
        XCTAssertEqual(titlesDayWord("time feb 29").first, "2028-02-29 00:00:00 -05:00")
        XCTAssertEqual(titlesDayWord("what day is feb 29").first, "Tuesday")
        XCTAssertEqual(titlesDayWord("time week number of feb 29").first, "Week 9")
        XCTAssertEqual(titlesDayWord("time feb 29 + 1 day").first, "2028-03-01 00:00:00 -05:00")
        XCTAssertEqual(titlesDayWord("time 1 day after feb 29").first, "2028-03-01 00:00:00 -05:00")
        XCTAssertEqual(titlesDayWord("time feb 29", now: "2028-12-20T10:22:00-05:00").first, "2028-02-29 00:00:00 -05:00")
        XCTAssertEqual(titlesDayWord("days since feb 29").first, "1025 days")
    }

    func testClockUnitsUntilTodayKeepAgo() {
        XCTAssertEqual(t1("hours until today"), "10 hours ago")
        XCTAssertEqual(t1("minutes until today"), "622 minutes ago")
        XCTAssertEqual(t1("seconds until today"), "37320 seconds ago")
        XCTAssertEqual(t1("days until today"), "0 days")
        XCTAssertEqual(t1("weeks until today"), "0 weeks")
        XCTAssertEqual(t1("hours since today"), "10 hours")
        let xmas = "2026-12-25T10:00:00-05:00"
        XCTAssertEqual(t1("hours until christmas", now: xmas), "10 hours ago")
        XCTAssertEqual(t1("hours since christmas", now: xmas), "10 hours")
        XCTAssertEqual(t1("days until christmas", now: xmas), "0 days")
    }

    func testSinceFutureDateIsMarked() {
        XCTAssertEqual(t1("days since 2027-01-01"), "in 13 days")
        XCTAssertEqual(t1("hours since tomorrow"), "in 13 hours")
        XCTAssertEqual(t1("since 2027-01-01"), "in 12 days, 13 hours, 38 minutes")
        XCTAssertEqual(t1("days since 2026-12-01"), "18 days")
        XCTAssertEqual(t1("days since today"), "0 days")
        XCTAssertEqual(t1("days until 2027-01-01"), "13 days")
    }

    func testImpossibleCalendarDatesAreInvalid() {
        for query in ["business days until 2026-02-30", "weekdays between 2026-02-30 and 2026-03-05", "days until 2026-02-30", "days between 2026-02-29 and 2026-03-01", "what day is feb 30",
                  "what day is feb 29 2026", "what day is 29/02/2026", "until 2026-04-31", "2026-02-30 to 2026-03-01",
                  "time 2026-02-30", "feb 30", "31 april 2026"] {
            XCTAssertTrue(isInvalidDate(timeBoundary(query)), query)
        }
        XCTAssertEqual(round2Run("2026-02-30").first?.subtitle, "Enter a valid date")
        XCTAssertEqual(round2Run("2026-04-31").first?.valid, false)
        XCTAssertEqual(t1("what day is feb 29 2028"), "Tuesday")
        XCTAssertEqual(t1("what day is feb 29"), "Tuesday")
        XCTAssertEqual(t1("days between 2028-02-29 and 2028-03-01")?.hasPrefix("1 day"), true)
        XCTAssertEqual(firstBoundary("2026-12-10"), "December 10th, 2026, 12:00:00 am")
        XCTAssertEqual(firstBoundary("2026-1-30"), "1,995")
        XCTAssertEqual(firstBoundary("30/02/2026"), firstBoundary("30/2/2026"))
    }

    func testImpossibleDateInArithmeticAndZones() {
        let queries = ["2026-02-30 + 1 day", "2026-02-29 + 1 day", "feb 30 + 1 day", "time 2026-02-30 + 1 day",
                       "2026-02-30 02:30 to utc", "3pm on 2026-02-30 est to tokyo", "what day is 2026-02-29 3pm",
                       "2026-04-31 - 2 weeks", "3pm on feb 30 to utc"]
        for query in queries { XCTAssertTrue(isInvalidDate(timeImpossible(query)), "\(query): \(String(describing: timeImpossible(query)))") }
        for query in ["2026-02-28 + 1 day", "feb 28 + 1 day", "2026-03-01 02:30 to utc", "3pm on 2026-03-01 est to tokyo"] {
            XCTAssertEqual(timeImpossible(query)?.first?.valid, true, query)
        }
    }

    func testBareTomorrowAndYesterdayAsTargetsAreWholeDays() {
        XCTAssertEqual(timeImpossible("hours until tomorrow")?.first?.title, timeImpossible("hours until 2026-12-20")?.first?.title)
        XCTAssertEqual(timeImpossible("hours until tomorrow")?.first?.title, "13 hours")
        XCTAssertEqual(timeImpossible("until tomorrow")?.first?.title, timeImpossible("until 2026-12-20")?.first?.title)
        XCTAssertEqual(timeImpossible("hours since yesterday")?.first?.title, timeImpossible("hours since 2026-12-18")?.first?.title)
        XCTAssertEqual(timeImpossible("since yesterday")?.first?.title, timeImpossible("since 2026-12-18")?.first?.title)
        XCTAssertEqual(timeImpossible("hours until tomorrow 3pm")?.first?.title, "28 hours")
    }

    func testHolidayAndNewYearOnTheDayItself() {
        let xmas = "2026-12-25T10:22:00-05:00"
        XCTAssertEqual(titlesHours("days until christmas", now: xmas).first, "0 days")
        XCTAssertEqual(titlesHours("until christmas", now: xmas).first, "0 days")
        XCTAssertEqual(titlesHours("days until dec 25", now: xmas).first, "0 days")
        XCTAssertEqual(titlesHours("days since dec 25", now: xmas).first, "0 days")
        XCTAssertEqual(titlesHours("days until today").first, "0 days")
        let ny = "2027-01-01T10:22:00-05:00"
        XCTAssertEqual(titlesHours("until new year", now: ny).first, "0 days")
        XCTAssertEqual(titlesHours("days until new year", now: ny).first, "0 days")
    }

    func testLeapDayAndHolidayYears() {
        XCTAssertEqual(titlesHours("days until feb 29").first, "437 days")
        XCTAssertEqual(titlesHours("days since feb 29").first, "1024 days")
        XCTAssertEqual(titlesHours("days until feb 29", now: "2028-01-10T10:00:00-05:00").first, "50 days")
        XCTAssertEqual(titlesHours("days until christmas 2027").first, "371 days")
        XCTAssertEqual(titlesHours("days since christmas 2025").first, "359 days")
    }

    func testLeapDayInALeapYear() {
        XCTAssertEqual(titlesMillis("days until feb 29", now: "2028-03-01T10:00:00-05:00").first, "1460 days")
        XCTAssertEqual(titlesMillis("days since feb 29", now: "2028-01-10T10:00:00-05:00").first, "1411 days")
    }

    func testLeapDayAcceptsAClockTime() {
        let now = "2026-12-19T10:22:00-05:00"
        let hours = Int((at("2028-02-29T12:00:00-05:00") - at(now)) / 3600)
        XCTAssertEqual(titlesMillis("hours until feb 29 12:00").first, "\(hours) hours")
        let h2 = Int((at("2028-02-29T12:00:00-05:00") - at("2028-02-29T09:00:00-05:00")) / 3600)
        XCTAssertEqual(titlesMillis("hours until feb 29 12:00", now: "2028-02-29T09:00:00-05:00").first, "\(h2) hours")
    }

    // MARK: 2 business-day loops

    func testBusinessDayBeforeSkippedCivilDayTerminates() {
        XCTAssertEqual(firstLocalised("time 1 business day before 2011-12-31", zone: "Pacific/Apia")?.prefix(10), "2011-12-29")
        XCTAssertEqual(firstLocalised("time 1 business day after 2011-12-29", zone: "Pacific/Apia")?.prefix(10), "2012-01-02")
        XCTAssertEqual(firstLocalised("time 2026-03-06 + 1 business day")?.prefix(10), "2026-03-09")
    }

    // MARK: 7 zero increments

    func testZeroDaysKeepsInstant() {
        let rows = runLocalised("time 2026-11-01T01:30:00-05:00 + 0 days")
        XCTAssertEqual(rows?.last?.title, "1793514600")
    }

    // MARK: 8 until / since with months and years

    func testYearsAndMonthsUntilSince() {
        XCTAssertEqual(firstLocalised("years until 2100"), "73 years")
        XCTAssertEqual(firstLocalised("years since 1900"), "126 years")
        XCTAssertEqual(firstLocalised("months until dec 25 2030"), "49 months")
        XCTAssertTrue(firstLocalised("until christmas")?.contains("month") ?? false, firstLocalised("until christmas") ?? "nil")
        XCTAssertTrue(firstLocalised("until 12/25")?.contains("month") ?? false, firstLocalised("until 12/25") ?? "nil")
        XCTAssertEqual(firstLocalised("days until 2026-12-25"), "32 days")
    }

    // MARK: far-future years

    func testFarFutureYearsAreCorrectOrInvalid() {
        for y in [500_000, 1_000_000] {
            let t = firstGregorian("time 2026-01-01 + \(y) years", zone: "UTC")
            let expected = "\(y + 2026)-01-01 00:00:00 +00:00"
            XCTAssertTrue(t == expected || t == "...", "year +\(y): \(t ?? "nil")")
        }
        XCTAssertEqual(firstGregorian("2026-01-01 + 100000 years", zone: "UTC"), "102026-01-01 00:00:00 +00:00")
    }

    func testWeekdayBefore1582IsProleptic() {
        // 1500-03-01 was a Thursday in the proleptic Gregorian calendar.
        XCTAssertEqual(runGregorian("1500-03-01", zone: "UTC", formats: ["l"])?.first?.title, "Thursday")
    }

    func testIsoWeekAndYearDayAcrossEras() {
        func check(_ q: String, _ want: String) {
            XCTAssertEqual(runGregorian(q, zone: "UTC", formats: ["o W z D"])?.first?.title, want, q)
        }
        check("2020-12-31", "2020 53 365 Thu")
        check("2021-01-03", "2020 53 2 Sun")
        check("2021-01-04", "2021 01 3 Mon")
        check("2026-11-23", "2026 48 326 Mon")
        check("1500-03-01", "1500 09 59 Thu")
        check("2024-12-30", "2025 01 364 Mon")
        check("2016-01-01", "2015 53 0 Fri")
        check("1000-07-04", "1000 27 184 Fri")
        check("0100-03-01", "0100 09 59 Mon")
    }

    func testInAndAgo() {
        XCTAssertEqual(titlesClock("in 3 days")?.prefix(2).map { $0 }, ["November 26th, 2026, 10:30:45 am", "3 days"])
        XCTAssertEqual(titlesClock("3 days ago")?.prefix(2).map { $0 }, ["November 20th, 2026, 10:30:45 am", "3 days ago"])
        XCTAssertEqual(firstClock("2 weeks from now"), "December 7th, 2026, 10:30:45 am")
        XCTAssertEqual(firstClock("an hour ago"), "November 23rd, 2026, 9:30:45 am")
        XCTAssertEqual(firstClock("in 2 hours and 15 minutes"), "November 23rd, 2026, 12:45:45 pm")
    }

    func testWeekdays() {
        XCTAssertEqual(firstClock("next friday"), "November 27th, 2026, 12:00:00 am")
        XCTAssertEqual(firstClock("last monday"), "November 16th, 2026, 12:00:00 am")
        XCTAssertEqual(firstClock("friday"), "November 27th, 2026, 12:00:00 am")
        XCTAssertEqual(firstClock("monday"), "November 23rd, 2026, 12:00:00 am")
        XCTAssertEqual(firstClock("next monday"), "November 30th, 2026, 12:00:00 am")
        XCTAssertEqual(firstClock("next fri 3pm"), "November 27th, 2026, 3:00:00 pm")
        XCTAssertNil(runClock("sat"))
        XCTAssertNil(runClock("wed"))
    }

    // MARK: arithmetic

    func testArithmetic() {
        XCTAssertEqual(firstClock("2024-01-05 + 30 days"), "February 4th, 2024, 12:00:00 am")
        XCTAssertEqual(firstClock("2024-01-31 + 1 month"), "February 29th, 2024, 12:00:00 am")
        XCTAssertEqual(firstClock("today + 2 weeks"), "December 7th, 2026, 12:00:00 am")
        XCTAssertEqual(firstClock("now plus 6 hours"), "November 23rd, 2026, 4:30:45 pm")
        XCTAssertEqual(firstClock("time +15 years"), "November 23rd, 2041, 10:30:45 am")
        XCTAssertEqual(firstClock("today - 3 days"), "November 20th, 2026, 12:00:00 am")
        XCTAssertEqual(firstClock("tomorrow + 2 hours"), "November 24th, 2026, 12:30:45 pm")
    }

    // MARK: differences, until, boundaries

    func testDifferenceBetweenDates() {
        let r = runClock("2024-01-05 to 2024-03-01")
        XCTAssertEqual(r?.map(\.title), ["1 month, 25 days", "56 days", "1344 hours"])
        XCTAssertEqual(r?[0].subtitle, "Time difference between 2024-01-05 00:00:00 and 2024-03-01 00:00:00")
        XCTAssertEqual(titlesClock("2024-01-05 - 2024-03-01"), ["1 month, 25 days", "56 days", "1344 hours"])
        XCTAssertEqual(titlesClock("25 december, 2021 - 31 december, 2021")?.first, "6 days")
        XCTAssertEqual(titlesClock("time 30-11-2019 - 21-11-2019")?.first, "9 days")
        XCTAssertEqual(titlesClock("time 11/30/2019 - 11/21/2019")?.first, "9 days")
        XCTAssertEqual(titlesClock("2024-03-01 to 2024-01-05")?.first, "1 month, 25 days")
    }

    func testUntilAndSince() {
        XCTAssertEqual(titlesClock("days until 31 december"), ["38 days"])
        XCTAssertEqual(titlesClock("days until 2026-11-20"), ["3 days ago"])
        XCTAssertEqual(titlesClock("days since 2026-11-01"), ["22 days"])
        XCTAssertEqual(titlesClock("hours until tomorrow"), ["13 hours"])
        XCTAssertEqual(titlesClock("days until tomorrow"), ["1 day"])
        XCTAssertEqual(titlesClock("days until now + 10 hours"), ["10 hours"])
        XCTAssertEqual(titlesClock("hours until 2026-11-23 18:00"), ["7 hours"])
        XCTAssertEqual(runClock("days until 31 december")?[0].subtitle, "days until 31 december")
        XCTAssertEqual(titlesClock("days until 1 november"), ["343 days"])
    }

    // MARK: slash dates in days-between

    func testDaysBetweenSlashDatesWithoutTimePrefix() {
        let slash = runVerified("days between 12/25/2026 and 1/1/2027")?.map(\.title)
        XCTAssertEqual(slash, runVerified("days between 2026-12-25 and 2027-01-01")?.map(\.title))
        XCTAssertEqual(slash?[1], "7 days")
        XCTAssertNotNil(runVerified("between 12/25/2026 and 1/1/2027"))
    }

    // MARK: until / since use calendar days

    func testUntilSinceCalendarDays() {
        XCTAssertEqual(runVerified("days until 2026-11-24")?.map(\.title), ["1 day"])
        XCTAssertEqual(runVerified("days since 2020-02-29")?.map(\.title), ["2459 days"])
        XCTAssertEqual(runVerified("days until 2026-11-22")?.map(\.title), ["1 day ago"])
        XCTAssertEqual(runVerified("days between today and 2026-11-24")?.map(\.title)[1], "1 day")
        XCTAssertEqual(runVerified("days between today and 2020-02-29")?.map(\.title)[1], "2459 days")
        XCTAssertEqual(runVerified("days until now + 10 hours")?.map(\.title), ["10 hours"])
    }

    func testLocalisedUntilSince() {
        let esUntil = runVerified("days until 2026-11-24", lang: "es_ES")?.first
        XCTAssertEqual(esUntil?.title, "1 día")
        XCTAssertEqual(esUntil?.subtitle, "días faltantes hasta el 24 de noviembre de 2026")
        let esSince = runVerified("days since 2026-11-01", lang: "es_ES")?.first
        XCTAssertEqual(esSince?.title, "22 días")
        XCTAssertEqual(esSince?.subtitle, "días desde el 1 de noviembre de 2026")
        let svUntil = runVerified("days until 2026-11-24", lang: "sv_SE")?.first
        XCTAssertEqual(svUntil?.title, "1 dag")
        XCTAssertEqual(svUntil?.subtitle, "dagar till 24 november 2026")
        let svSince = runVerified("days since 2026-11-01", lang: "sv_SE")?.first
        XCTAssertEqual(svSince?.title, "22 dagar")
        XCTAssertEqual(svSince?.subtitle, "dagar sedan 1 november 2026")
        XCTAssertEqual(runVerified("weeks until 2026-12-15", lang: "sv_SE")?.first?.title, "3 veckor")
        XCTAssertEqual(runVerified("days until 2026-11-22", lang: "es_ES")?.first?.title, "hace 1 día")
    }
}
