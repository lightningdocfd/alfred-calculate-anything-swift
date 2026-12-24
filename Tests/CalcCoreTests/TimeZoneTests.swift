import XCTest
@testable import CalcCore

/// Zone names, offsets and daylight saving.
final class TimeZoneTests: XCTestCase {
    private let summer: TimeInterval = 1_783_526_400 // 2026-07-08 16:00 UTC
    private func firstUSZone(_ q: String) -> AlfredItem? {
        let ctx = Context(now: Date(timeIntervalSince1970: summer), dataDir: URL(fileURLWithPath: "/tmp"))
        final class Box: @unchecked Sendable { var value: [AlfredItem]? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let tool = TimeTool(options: TimeOptions(zone: TimeZone(identifier: "America/New_York")!))
        Task.detached { box.value = await tool.evaluate(q, context: ctx); done.signal() }
        done.wait()
        return box.value?.first
    }
    private func runHostile(_ q: String) async -> [String] {
        let s = Settings(environment: ["time_zone": "America/New_York"])
        let ctx = Context(settings: s, now: Date(timeIntervalSince1970: 1_795_488_030), dataDir: URL(fileURLWithPath: NSTemporaryDirectory()))
        return await Engine(tools: DefaultEngine.tools(settings: s)).run(q, context: ctx).items.map(\.title)
    }
    private func time(_ query: String) -> [AlfredItem]? {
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
    private func isInvalidDate(_ items: [AlfredItem]?) -> Bool {
        items?.count == 1 && items?.first?.title == "..." && items?.first?.valid == false
    }
    private func at(_ iso: String) -> TimeInterval { ISO8601DateFormatter().date(from: iso)!.timeIntervalSince1970 }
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
    private let nowClock = Date(timeIntervalSince1970: 1_795_447_845)
    private let ny = TimeZone(identifier: "America/New_York")!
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
    private final class Box: @unchecked Sendable { var value: [AlfredItem]? }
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
    private let nowNote: TimeInterval = 1_795_447_845 // 2026-11-23
    private func runNote(_ q: String, zone: String = "America/New_York", invalid: String? = nil) -> [AlfredItem]? {
        var o = TimeOptions(zone: TimeZone(identifier: zone)!)
        o.invalidZone = invalid
        let ctx = Context(now: Date(timeIntervalSince1970: nowNote), dataDir: URL(fileURLWithPath: "/tmp"))
        final class Box: @unchecked Sendable { var value: [AlfredItem]? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let tool = TimeTool(options: o)
        Task.detached { box.value = await tool.evaluate(q, context: ctx); done.signal() }
        done.wait()
        return box.value
    }

    func testGenericUSAbbreviationsFollowDaylightSaving() {
        XCTAssertEqual(firstUSZone("3pm est to utc")?.title, "19:00 UTC (Wed 8 Jul)")
        XCTAssertEqual(firstUSZone("3pm cst to utc")?.title, "20:00 UTC (Wed 8 Jul)")
        XCTAssertEqual(firstUSZone("3pm mst to utc")?.title, "21:00 UTC (Wed 8 Jul)")
        XCTAssertEqual(firstUSZone("3pm pst to utc")?.title, "22:00 UTC (Wed 8 Jul)")
        XCTAssertEqual(firstUSZone("12:00 utc to est")?.title, "08:00 EDT (Wed 8 Jul)")
        XCTAssertEqual(firstUSZone("12:00 utc to eastern time")?.title, "08:00 EDT (Wed 8 Jul)")
    }

    func testGenericUSAbbreviationsAreStandardInWinter() {
        XCTAssertEqual(firstUSZone("2026-01-15 3pm est to utc")?.title, "20:00 UTC (Thu 15 Jan)")
        XCTAssertEqual(firstUSZone("2026-01-15 3pm pst to utc")?.title, "23:00 UTC (Thu 15 Jan)")
    }

    func testExplicitOffsetsAndNoDSTZonesStayFixed() {
        XCTAssertEqual(firstUSZone("3pm utc-5 to utc")?.title, "20:00 UTC (Wed 8 Jul)")
        XCTAssertEqual(firstUSZone("3pm gmt-5 to utc")?.title, "20:00 UTC (Wed 8 Jul)")
        XCTAssertEqual(firstUSZone("3pm phoenix to utc")?.title, "22:00 UTC (Wed 8 Jul)")
        XCTAssertEqual(firstUSZone("3pm hst to utc")?.title, "01:00 UTC (Thu 9 Jul)")
        XCTAssertEqual(firstUSZone("3pm edt to utc")?.title, "19:00 UTC (Wed 8 Jul)")
    }

    func testCSTKeepsItsRegionNote() {
        XCTAssertTrue(firstUSZone("3pm cst to utc")?.subtitle.contains("China and Cuba differ") == true)
    }

    func testTimeZoneSettingAndDispatch() async {
        let s = Settings(environment: ["time_zone": "Asia/Tokyo", "time_format": "Y-m-d H:i"])
        XCTAssertEqual(s.timezone, "Asia/Tokyo")
        let now = Date(timeIntervalSince1970: 1_700_000_000) // 2023-11-14 22:13:20 UTC
        let ctx = Context(settings: s, now: now, dataDir: URL(fileURLWithPath: NSTemporaryDirectory()))
        let engine = Engine(tools: DefaultEngine.tools(settings: s))
        let titles = await engine.run("time now", context: ctx).items.map(\.title)
        XCTAssertTrue(titles.contains("2023-11-15 07:13"), "got \(titles)")
        for q in ["5 + 5", "10 km to mi", "20% of 150", "red"] {
            let r = await engine.run(q, context: ctx).items.map(\.title)
            XCTAssertFalse(r.contains { $0.contains("2023") }, "\(q) was claimed by time: \(r)")
        }
    }

    func testTimeOfDayBeatsPicometrePint() async {
        let r = await runHostile("3pm in PT")
        XCTAssertFalse(r.isEmpty)
        XCTAssertFalse(r.contains { $0.contains("Error") }, "got \(r)")
    }

    func testIsoConversionKeepsSkippedTimeNote() {
        let iso = time("2026-03-08T02:30:00 in tokyo")?.first?.subtitle ?? ""
        let spaced = time("2026-03-08 02:30 in tokyo")?.first?.subtitle ?? ""
        XCTAssertTrue(spaced.contains("does not exist"), spaced)
        XCTAssertEqual(iso, spaced)
    }

    func testRelativeDateWithUnknownZone() {
        XCTAssertEqual(time("time tomorrow in bogussville")?.first?.title, "Unknown time zone")
        XCTAssertEqual(time("time 2026-05-01 in bogussville")?.first?.title, "Unknown time zone")
        XCTAssertEqual(time("time halloween to christmas")?.first?.valid, true)
        XCTAssertEqual(time("tomorrow in tokyo")?.first?.title, "00:22 JST (Mon 21 Dec)")
        XCTAssertNil(time("cat in tokyo"))
    }

    func testClockThenDateThenZone() {
        XCTAssertEqual(firstAmounts("3pm on 2026-07-01 est to tokyo"), firstAmounts("2026-07-01 3pm est to tokyo"))
        XCTAssertNotNil(firstAmounts("3pm on 2026-07-01 est to tokyo"))
        XCTAssertEqual(firstAmounts("3pm on 2026-07-01 to tokyo"), firstAmounts("3pm 2026-07-01 to tokyo"))
        XCTAssertEqual(firstAmounts("3pm tomorrow est to tokyo"), firstAmounts("tomorrow 3pm est to tokyo"))
    }

    func testAccentedAndEtcZones() {
        XCTAssertNotEqual(titlesHoliday("time in zürich").first, "Unknown time zone")
        XCTAssertEqual(titlesHoliday("time in zürich").first, titlesHoliday("time in zurich").first)
        XCTAssertEqual(titlesHoliday("time in são paulo").first, titlesHoliday("time in sao paulo").first)
        XCTAssertEqual(titlesHoliday("time in etc/utc").first?.hasPrefix("15:22 "), true)
        XCTAssertEqual(titlesHoliday("time in Etc/GMT+5").first?.hasPrefix("10:22 "), true)
    }

    func testStartOfHourAcrossHalfHourShift() {
        XCTAssertEqual(
            titlesHoliday("time start of hour", now: "2024-10-05T15:50:00Z", zone: "Australia/Lord_Howe").first,
            "2024-10-06 02:30:00 +11:00")
        XCTAssertEqual(
            titlesHoliday("time start of hour", now: "2024-10-05T16:10:00Z", zone: "Australia/Lord_Howe").first,
            "2024-10-06 03:00:00 +11:00")
    }

    func testDateInZoneConvertsMidnight() {
        XCTAssertEqual(time("time 2026-03-01 in tokyo")?.first?.title, "14:00 JST (Sun 1 Mar)")
        XCTAssertEqual(time("2026-03-01 to utc")?.first?.title, "05:00 UTC (Sun 1 Mar)")
        XCTAssertTrue(isInvalidDate(time("time 2026-02-30 in tokyo")))
    }

    func testRelativeDayInZone() {
        XCTAssertEqual(time("tomorrow in tokyo")?.first?.title, "00:22 JST (Mon 21 Dec)")
        XCTAssertEqual(time("monday in tokyo")?.first?.title, "14:00 JST (Mon 21 Dec)")
        XCTAssertEqual(time("today to utc")?.first?.title, "05:00 UTC (Sat 19 Dec)")
        XCTAssertNil(time("cat in tokyo"))
        XCTAssertNil(time("5 days in tokyo"))
        XCTAssertTrue(isInvalidDate(time("feb 30 in tokyo")))
    }

    func testMultiHopZones() {
        XCTAssertEqual(titlesHours("time in new york to tokyo").first, "00:22 JST (Sun 20 Dec)")
        XCTAssertEqual(titlesHours("3pm est to pst to utc").count, 2)
        XCTAssertEqual(titlesHours("3pm est to pst to utc").first, "12:00 PST (Sat 19 Dec)")
        XCTAssertEqual(titlesHours("3pm new york to tokyo to london").count, 2)
        XCTAssertEqual(titlesHours("3pm new york to tokyo to london").last, "20:00 GMT (Sat 19 Dec)")
        XCTAssertEqual(titlesHours("time in paris, tokyo").count, 2)
        XCTAssertEqual(titlesHours("3pm est in tokyo and london").count, 2)
        XCTAssertEqual(titlesHours("time in new york -> tokyo").first, "00:22 JST (Sun 20 Dec)")
        XCTAssertEqual(titlesHours("time in new york into tokyo").first, "00:22 JST (Sun 20 Dec)")
    }

    func testRepeatedDstHourBoundaries() {
        let now = "2026-11-01T01:30:00-05:00"
        XCTAssertEqual(titlesMillis("end of this hour", now: now).first, "2026-11-01 01:59:59 -05:00")
        XCTAssertEqual(titlesMillis("start of this hour", now: now).first, "2026-11-01 01:00:00 -05:00")
        let first = "2026-11-01T01:30:00-04:00"
        XCTAssertEqual(titlesMillis("end of this hour", now: first).first, "2026-11-01 01:59:59 -04:00")
        XCTAssertEqual(titlesMillis("start of this hour", now: first).first, "2026-11-01 01:00:00 -04:00")
    }

    func testHalfHourZoneHourBoundaries() {
        let now = "2026-12-19T10:22:00+05:30"
        XCTAssertEqual(titlesMillis("end of this hour", now: now, zone: "Asia/Kolkata").first, "2026-12-19 10:59:59 +05:30")
        XCTAssertEqual(titlesMillis("start of this hour", now: now, zone: "Asia/Kolkata").first, "2026-12-19 10:00:00 +05:30")
    }

    func testChainedInBetweenZones() {
        let expected = titlesMillis("3pm new york to tokyo")
        XCTAssertFalse(expected.isEmpty)
        XCTAssertEqual(titlesMillis("3pm in new york in tokyo"), expected)
        XCTAssertEqual(titlesMillis("3pm new york in tokyo"), expected)
        XCTAssertEqual(titlesMillis("time in new york in tokyo"), titlesMillis("time in new york to tokyo"))
        XCTAssertFalse(titlesMillis("time in new york in tokyo").isEmpty)
    }

    // MARK: 3 ISO offsets

    func testInvalidIsoOffsetsRejected() {
        XCTAssertEqual(firstLocalised("time 2026-12-25T12:00:00+99:00"), "...")
        XCTAssertEqual(firstLocalised("time 2026-12-25T12:00:00+00:99"), "...")
        XCTAssertEqual(firstLocalised("time 2026-12-25T12:00:00+14:30"), "...")
        XCTAssertEqual(firstLocalised("time 2026-12-25T12:00:00+05:30"), "2026-12-25 01:30:00 -05:00")
    }

    // MARK: 6 multi-hop zones

    func testClockInSourceZoneToTarget() {
        // 3pm EST = 20:00 UTC = 05:00 JST next day
        let title = firstLocalised("3pm in New York to Tokyo")
        XCTAssertTrue(title?.hasPrefix("05:00") ?? false, title ?? "nil")
        XCTAssertEqual(title, firstLocalised("3pm new york to tokyo"))
        XCTAssertNotNil(firstLocalised("3pm london to new york"))
        XCTAssertNotNil(runLocalised("time in tokyo, london"))
    }

    func testGapInZoneConversion() {
        // Sunday 2026-03-08 12:00 UTC = 08:00 EDT; "2:30am in tokyo" reads 02:30 New York that day.
        let now = TimeInterval(1_772_971_200)
        let r = runGregorian("2:30am in tokyo", now: now)?.first?.title
        XCTAssertEqual(r, "16:30 JST (Sun 8 Mar)")  // 03:30 EDT = 07:30 UTC = 16:30 JST
    }

    // MARK: time zones

    func testAbbreviationToCity() {
        let r = runClock("3pm EST in Tokyo")
        XCTAssertEqual(r?.count, 1)
        XCTAssertEqual(r?[0].title, "05:00 JST (Tue 24 Nov)")
        XCTAssertEqual(r?[0].subtitle, "From 15:00 EST (Mon 23 Nov)")
        XCTAssertEqual(r?[0].mods?.cmd?.arg, "2026-11-24T05:00:00+09:00")
        XCTAssertEqual(r?[0].mods?.alt?.arg, "Tuesday, November 24, 2026 05:00:00 JST (UTC+09:00)")
        XCTAssertEqual(r?[0].arg, "05:00 JST (Tue 24 Nov)")
    }

    func testCityToCity() {
        XCTAssertEqual(titlesClock("15:00 London to New York"), ["10:00 EST (Mon 23 Nov)"])
        XCTAssertEqual(runClock("15:00 London to New York")?[0].subtitle, "From 15:00 GMT (Mon 23 Nov)")
    }

    func testNowInCityAndTimeIn() {
        let r = runClock("now in sydney")
        XCTAssertEqual(r?.map(\.title), ["02:30 AEDT (Tue 24 Nov)"])
        XCTAssertEqual(r?[0].subtitle, "Now: 10:30 EST (Mon 23 Nov); AEDT is daylight saving time (UTC+11:00)")
        XCTAssertEqual(titlesClock("time in paris"), ["16:30 CET (Mon 23 Nov)"])
        XCTAssertEqual(titlesClock("what time is it in tokyo"), ["00:30 JST (Tue 24 Nov)"])
        XCTAssertEqual(titlesClock("tokyo time"), ["00:30 JST (Tue 24 Nov)"])
    }

    func testTomorrowAndSourceZoneDay() {
        XCTAssertEqual(titlesClock("tomorrow 9am pst to berlin"), ["18:00 CET (Tue 24 Nov)"])
        XCTAssertEqual(titlesClock("9am pst to tokyo"), ["02:00 JST (Tue 24 Nov)"])
    }

    func testDSTSpringForwardNewYork() {
        XCTAssertEqual(titlesClock("2024-03-09 20:00 america/new_york to tokyo"), ["10:00 JST (Sun 10 Mar)"])
        XCTAssertEqual(titlesClock("2024-03-10 20:00 america/new_york to tokyo"), ["09:00 JST (Mon 11 Mar)"])
        XCTAssertEqual(titlesClock("2024-03-10 01:59 america/new_york to utc"), ["06:59 UTC (Sun 10 Mar)"])
        XCTAssertEqual(titlesClock("2024-03-10 03:00 america/new_york to utc"), ["07:00 UTC (Sun 10 Mar)"])
        XCTAssertEqual(titlesClock("2024-03-10 12:00 utc to new york"), ["08:00 EDT (Sun 10 Mar)"])
        XCTAssertEqual(titlesClock("2024-03-09 12:00 utc to new york"), ["07:00 EST (Sat 9 Mar)"])
    }

    func testDSTFallBackNewYork() {
        XCTAssertEqual(titlesClock("2024-11-03 00:30 america/new_york to utc"), ["04:30 UTC (Sun 3 Nov)"])
        XCTAssertEqual(titlesClock("2024-11-03 03:00 america/new_york to utc"), ["08:00 UTC (Sun 3 Nov)"])
        XCTAssertEqual(titlesClock("2024-11-03 12:00 utc to ny"), ["07:00 EST (Sun 3 Nov)"])
        XCTAssertEqual(titlesClock("2024-11-02 12:00 utc to ny"), ["08:00 EDT (Sat 2 Nov)"])
    }

    func testHalfHourZone() {
        XCTAssertEqual(titlesClock("9am utc to kolkata"), ["14:30 IST (Mon 23 Nov)"])
        XCTAssertEqual(titlesClock("18:30 asia/kolkata to utc"), ["13:00 UTC (Mon 23 Nov)"])
        let r = runClock("6:30pm IST to UTC")
        XCTAssertEqual(r?.first?.title, "13:00 UTC (Mon 23 Nov)")
        XCTAssertTrue(r?.first?.subtitle.contains("India Standard Time") == true)
        XCTAssertEqual(titlesClock("12:00 utc to utc+5:30"), ["17:30 UTC+05:30 (Mon 23 Nov)"])
    }

    func testZoneNamesAndAliases() {
        XCTAssertEqual(titlesClock("noon nyc to la"), ["09:00 PST (Mon 23 Nov)"])
        XCTAssertEqual(titlesClock("noon eastern to pacific"), ["09:00 PST (Mon 23 Nov)"])
        XCTAssertEqual(titlesClock("12:00 America/Los_Angeles to Europe/London"), ["20:00 GMT (Mon 23 Nov)"])
        XCTAssertEqual(titlesClock("12:00 san francisco to mumbai"), ["01:30 IST (Tue 24 Nov)"])
    }

    func testGenericUSAbbreviationFollowsDST() {
        // EST means Eastern Time, so July is UTC-04:00
        XCTAssertEqual(titlesClock("2024-07-01 12:00 est to utc"), ["16:00 UTC (Mon 1 Jul)"])
        XCTAssertEqual(titlesClock("2024-07-01 12:00 new york to utc"), ["16:00 UTC (Mon 1 Jul)"])
    }

    func testNotTimeZoneQueries() {
        for q in ["5 + 5", "10 km to mi", "100 usd to eur", "20% of 150", "100 + 16%", "3pm", "15:00", "5 mi", "2 weeks",
                  "10 days + 5 days", "hello world", "3pm in nowhere", "100 eur in usd", "12 in to cm", "1.5 gb to mb", "what is 7 times 6"] {
            XCTAssertNil(runClock(q), q)
        }
    }

    func testArithmeticAcrossDST() {
        XCTAssertEqual(firstClock("2024-03-09 12:00 + 24 hours"), "March 10th, 2024, 1:00:00 pm")
        XCTAssertEqual(firstClock("2024-03-09 12:00 + 1 day"), "March 10th, 2024, 12:00:00 pm")
        XCTAssertEqual(firstClock("2024-11-02 12:00 + 24 hours"), "November 3rd, 2024, 11:00:00 am")
    }

    func testZoneOptionChangesDisplay() {
        var o = TimeOptions(zone: TimeZone(identifier: "Asia/Tokyo")!)
        o.formats = ["H:i T"]
        let ctx = Context(now: nowClock, dataDir: URL(fileURLWithPath: "/tmp"))
        final class Box: @unchecked Sendable { var value: [AlfredItem]? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        Task.detached { box.value = await TimeTool(options: o).evaluate("now", context: ctx); done.signal() }
        done.wait()
        XCTAssertEqual(box.value?.first?.title, "00:30 JST")
    }

    func testClockBeforeDayWithZone() {
        // 3pm EST tomorrow = 20:00 UTC = 05:00 JST on the 25th.
        XCTAssertEqual(firstVerified("3pm tomorrow in Tokyo"), "05:00 JST (Wed 25 Nov)")
        XCTAssertEqual(firstVerified("tomorrow 3pm in Tokyo"), "05:00 JST (Wed 25 Nov)")
    }

    // MARK: format letters e and T

    func testZoneFormatLetters() {
        XCTAssertEqual(firstVerified("2026-11-23 12:00", zone: "UTC", formats: ["e T"]), "UTC UTC")
        XCTAssertEqual(firstVerified("2026-11-23 12:00", zone: "Asia/Kathmandu", formats: ["e T"]), "Asia/Kathmandu +0545")
        XCTAssertEqual(firstVerified("2026-07-01 12:00", zone: "Australia/Lord_Howe", formats: ["T"]), "+1030")
        XCTAssertEqual(firstVerified("2026-11-23 12:00", formats: ["T"]), "EST")
        XCTAssertEqual(firstVerified("2026-11-23 12:00", zone: "Asia/Tokyo", formats: ["T"]), "JST")
    }

    func testLocalisedZoneSubtitles() {
        XCTAssertEqual(runVerified("3pm EST in Tokyo", lang: "es_ES")?.first?.subtitle, "Desde 15:00 EST (lun 23 nov)")
    }

    func testUnknownZoneGivesErrorRow() {
        for q in ["time 3pm in Narnia", "time 3pm in PT, Narnia", "what time is it in Gondor"] {
            let r = runNote(q)
            XCTAssertEqual(r?.count, 1, q)
            XCTAssertEqual(r?.first?.title, "Unknown time zone", q)
            XCTAssertEqual(r?.first?.valid, false, q)
        }
        XCTAssertTrue(runNote("time 3pm in Narnia")?.first?.subtitle.contains("narnia") == true)
    }

    func testDifferencesAreNotMistakenForUnknownZones() {
        XCTAssertEqual(runNote("time 3pm to 5pm")?.first?.title, "2 hours")
        XCTAssertNil(runNote("3pm in Narnia"), "without the time keyword the query is not claimed")
    }

    func testMixedQueriesAreNotUnknownZones() {
        XCTAssertNotEqual(runNote("time 3pm in tokyo to 5pm")?.first?.title, "Unknown time zone")
    }

    func testDaylightSavingInEffectNote() {
        let summer = runNote("time 3pm 2026-07-01 in London")?.first
        XCTAssertEqual(summer?.title, "20:00 BST (Wed 1 Jul)")
        XCTAssertTrue(summer?.subtitle.contains("EDT is daylight saving time (UTC-04:00)") == true)
        XCTAssertTrue(summer?.subtitle.contains("BST is daylight saving time (UTC+01:00)") == true)
        let winter = runNote("time 3pm in PT")?.first
        XCTAssertEqual(winter?.title, "12:00 PST (Mon 23 Nov)")
        XCTAssertFalse(winter?.subtitle.contains("daylight") == true)
    }

    func testSpringForwardGapNote() {
        let r = runNote("time 2026-03-08 2:30am in NYC")?.first
        XCTAssertEqual(r?.title, "03:30 EDT (Sun 8 Mar)")
        XCTAssertTrue(r?.subtitle.contains("02:30 does not exist on that day (clocks skip forward); shown as 03:30 EDT") == true, r?.subtitle ?? "")
        XCTAssertFalse(runNote("time 2026-03-08 3:30am in NYC")?.first?.subtitle.contains("does not exist") == true)
        XCTAssertFalse(runNote("time 2026-03-08 1:30am in NYC")?.first?.subtitle.contains("does not exist") == true)
    }

    func testFallBackRepeatNote() {
        let r = runNote("time 2026-11-01 1:30am in NYC")?.first
        XCTAssertEqual(r?.title, "01:30 EDT (Sun 1 Nov)")
        XCTAssertTrue(r?.subtitle.contains("01:30 happens twice that day (clocks go back); using the first") == true, r?.subtitle ?? "")
        XCTAssertFalse(runNote("time 2026-11-01 3:30am in NYC")?.first?.subtitle.contains("happens twice") == true)
        XCTAssertFalse(runNote("time 2026-11-01 12:30am in NYC")?.first?.subtitle.contains("happens twice") == true)
    }

    func testInvalidZoneSettingAddsWarningOnTimeResultsOnly() {
        let r = runNote("time now", invalid: "Nope/Zone")
        XCTAssertEqual(r?.first?.title, "Invalid time zone setting")
        XCTAssertEqual(r?.first?.valid, false)
        XCTAssertTrue(r?.first?.subtitle.contains("'Nope/Zone'") == true)
        XCTAssertTrue(r?.first?.subtitle.contains("America/New_York") == true)
        XCTAssertEqual(r?.count, 3)
        XCTAssertNotEqual(runNote("time now")?.first?.title, "Invalid time zone setting")
        XCTAssertNil(runNote("hello", invalid: "Nope/Zone"), "unclaimed queries stay unclaimed")
    }

    func testSlashNameIsNotACity() {
        XCTAssertNil(ZoneResolver.resolve("indiana/knox"))
        XCTAssertEqual(ZoneResolver.resolve("knox")?.zone.identifier, "America/Indiana/Knox")
        XCTAssertEqual(ZoneResolver.resolve("america/indiana/knox")?.zone.identifier, "America/Indiana/Knox")
        XCTAssertEqual(time("time in indiana/knox")?.first?.title, "Unknown time zone")
    }

    func testEngineAcceptsAliasesAndFlagsGarbage() throws {
        func zoneOf(_ id: String) throws -> TimeTool {
            var s = Settings(); s.timezone = id
            let tool = try XCTUnwrap(DefaultEngine.tools(settings: s).compactMap { $0 as? DeferredTimeTool }.first)
            return TimeTool(options: DefaultEngine.timeOptions(settings: tool.settings))
        }
        XCTAssertEqual(try zoneOf("Asia/Tokyo").options.zone.identifier, "Asia/Tokyo")
        XCTAssertEqual(try zoneOf("London").options.zone.identifier, "Europe/London")
        XCTAssertNil(try zoneOf("London").options.invalidZone)
        XCTAssertNil(try zoneOf("none").options.invalidZone, "the workflow popup stores none when no zone is picked")
        XCTAssertEqual(try zoneOf("none").options.zone, TimeOptions().zone)
        XCTAssertEqual(try zoneOf("Nope/Zone").options.invalidZone, "Nope/Zone")
    }
}

/// A typed standard abbreviation picks the standard-time reading of the repeated autumn hour.
extension TimeZoneTests {
    private func top(_ query: String, _ env: [String: String] = [:]) -> AlfredItem? {
        round2Run(query, Settings(environment: env), now: Date(timeIntervalSince1970: 1_783_526_400)).first
    }

    func testStandardAbbreviationInRepeatedHour() {
        for (zone, utc) in [("est", "06:30"), ("cst", "07:30"), ("mst", "08:30"), ("pst", "09:30")] {
            XCTAssertEqual(top("2026-11-01 1:30am \(zone) to utc")?.title, "\(utc) UTC (Sun 1 Nov)", zone)
        }
        XCTAssertEqual(top("2026-07-01 1:30am est to utc")?.title, "05:30 UTC (Wed 1 Jul)")
    }

    func testSettingAppliesToDatesWithoutAnOffset() {
        for query in ["time 2026-11-01 01:30", "time 2026-11-01 1:30am", "time 1.11.2026 1:30am"] {
            let stamps = round2Run(query, Settings(environment: ["timezone": "EST"])).map(\.title)
            XCTAssertTrue(stamps.contains("1793514600"), "\(query) \(stamps)")
        }
    }

    func testStandardAbbreviationSettingActsLikeATypedOne() {
        for zone in ["EST", "est", "PST"] {
            for query in ["2026-11-01 1:30am to utc", "2026-07-01 3pm to utc"] {
                let typed = query.replacingOccurrences(of: " to utc", with: " \(zone.lowercased()) to utc")
                XCTAssertEqual(top(query, ["timezone": zone])?.title, top(typed)?.title, "\(zone) \(query)")
            }
        }
    }
}

/// With a standard-abbreviation setting, calendar arithmetic lands on the same instant as typing the date it reaches.
extension TimeZoneTests {
    func testStandardSettingAppliesToCalendarArithmetic() {
        for zone in ["EST", "MST"] {
            let env = ["timezone": zone]
            for tail in ["", " to utc"] {
                let typed = top("time 2026-11-01 01:30" + tail, env)?.mods?.cmd?.arg
                XCTAssertNotNil(typed)
                for query in ["2026-10-31 01:30 + 1 day", "2026-11-02 01:30 - 1 day", "2026-10-25 01:30 + 1 week", "2026-10-01 01:30 + 1 month",
                              "2025-11-01 01:30 + 1 year", "2026-10-30 01:30 + 1 weekday - 1 weekday + 2 days", "1 day after 2026-10-31 01:30"] {
                    XCTAssertEqual(top("time " + query + tail, env)?.mods?.cmd?.arg, typed, "\(zone) \(query)\(tail)")
                }
            }
        }
        XCTAssertEqual(top("time 2026-10-31 01:30 + 1 day to utc", ["timezone": "America/New_York"])?.title, "05:30 UTC (Sun 1 Nov)")
        XCTAssertEqual(top("time 2026-11-01 00:30 + 1 hour to utc", ["timezone": "EST"])?.title, "05:30 UTC (Sun 1 Nov)")
    }

    func testStandardSettingCountsWholeDays() {
        let rows = round2Run("time 2026-10-31 01:30 to 2026-11-01 01:30", Settings(environment: ["timezone": "EST"])).map(\.title)
        XCTAssertEqual(rows, ["1 day", "1 day", "25 hours"])
    }
}
