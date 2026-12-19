import XCTest
@testable import CalcCore

/// Regression tests for non-ASCII digits, loop termination, offsets, fractions, multi-hop zones and localized words.
final class TimeFixRegressionTests: XCTestCase {
    // 2026-11-23 15:30:45 UTC (Monday 10:30:45 in New York)
    private let now: TimeInterval = 1_795_447_845

    private func run(_ query: String, zone: String = "America/New_York", language: String = "en_EN") -> [AlfredItem]? {
        var opts = TimeOptions(zone: TimeZone(identifier: zone)!)
        opts.formats = ["Y-m-d H:i:s P"]
        var settings = Settings(); settings.language = language
        let ctx = Context(settings: settings, strings: Strings.load(language), now: Date(timeIntervalSince1970: now),
                          dataDir: URL(fileURLWithPath: "/tmp"))
        final class Box: @unchecked Sendable { var value: [AlfredItem]? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let tool = TimeTool(options: opts)
        Task.detached { box.value = await tool.evaluate(query, context: ctx); done.signal() }
        done.wait()
        return box.value
    }

    private func first(_ query: String, zone: String = "America/New_York", language: String = "en_EN") -> String? {
        run(query, zone: zone, language: language)?.first?.title
    }

    // MARK: 1 non-ASCII digits

    func testNonAsciiDigitsGiveInvalidRow() {
        for query in ["time ٢٠٢٦-١٢-٢٥", "time ٢٥/١٢/٢٠٢٦", "time ٣pm", "time ٢٠٢٦-12-25"] {
            XCTAssertEqual(first(query), "...", query)
        }
    }

    // MARK: 2 business-day loops

    func testBusinessDayBeforeSkippedCivilDayTerminates() {
        XCTAssertEqual(first("time 1 business day before 2011-12-31", zone: "Pacific/Apia")?.prefix(10), "2011-12-29")
        XCTAssertEqual(first("time 1 business day after 2011-12-29", zone: "Pacific/Apia")?.prefix(10), "2012-01-02")
        XCTAssertEqual(first("time 2026-03-06 + 1 business day")?.prefix(10), "2026-03-09")
    }

    // MARK: 3 ISO offsets

    func testInvalidIsoOffsetsRejected() {
        XCTAssertEqual(first("time 2026-12-25T12:00:00+99:00"), "...")
        XCTAssertEqual(first("time 2026-12-25T12:00:00+00:99"), "...")
        XCTAssertEqual(first("time 2026-12-25T12:00:00+14:30"), "...")
        XCTAssertEqual(first("time 2026-12-25T12:00:00+05:30"), "2026-12-25 01:30:00 -05:00")
    }

    // MARK: 4 fractional seconds

    func testTimestampKeepsMilliseconds() {
        let rows = run("timestamp of 2026-01-01T00:00:00.123Z")
        XCTAssertEqual(rows?.first?.title, "1767225600")
        XCTAssertEqual(rows?.dropFirst().first?.title, "1767225600123")
        XCTAssertEqual(run("timestamp of 2026-01-01T00:00:00Z")?.dropFirst().first?.title, "1767225600000")
    }

    // MARK: 5 time in N days

    func testTimeInDurationIsADate() {
        let title = first("time in 5 days")
        XCTAssertEqual(title, first("time 5 days from now"))
        XCTAssertEqual(title?.prefix(10), "2026-11-28")
    }

    // MARK: 6 multi-hop zones

    func testClockInSourceZoneToTarget() {
        // 3pm EST = 20:00 UTC = 05:00 JST next day
        let title = first("3pm in New York to Tokyo")
        XCTAssertTrue(title?.hasPrefix("05:00") ?? false, title ?? "nil")
        XCTAssertEqual(title, first("3pm new york to tokyo"))
        XCTAssertNotNil(first("3pm london to new york"))
        XCTAssertNotNil(run("time in tokyo, london"))
    }

    // MARK: 7 zero increments

    func testZeroDaysKeepsInstant() {
        let rows = run("time 2026-11-01T01:30:00-05:00 + 0 days")
        XCTAssertEqual(rows?.last?.title, "1793514600")
    }

    // MARK: 8 until / since with months and years

    func testYearsAndMonthsUntilSince() {
        XCTAssertEqual(first("years until 2100"), "73 years")
        XCTAssertEqual(first("years since 1900"), "126 years")
        XCTAssertEqual(first("months until dec 25 2030"), "49 months")
        XCTAssertTrue(first("until christmas")?.contains("month") ?? false, first("until christmas") ?? "nil")
        XCTAssertTrue(first("until 12/25")?.contains("month") ?? false, first("until 12/25") ?? "nil")
        XCTAssertEqual(first("days until 2026-12-25"), "32 days")
    }

    // MARK: 9 start / end of

    func testStartEndOfDatesAndRelativePeriods() {
        XCTAssertEqual(first("end of february 2028"), "2028-02-29 23:59:59 -05:00")
        XCTAssertEqual(first("start of march 2027"), "2027-03-01 00:00:00 -05:00")
        XCTAssertEqual(first("end of 2026-06-15"), "2026-06-15 23:59:59 -04:00")
        XCTAssertEqual(first("start of next month"), "2026-12-01 00:00:00 -05:00")
        XCTAssertEqual(first("end of next month"), "2026-12-31 23:59:59 -05:00")
        XCTAssertEqual(first("end of month"), "2026-11-30 23:59:59 -05:00")
        XCTAssertEqual(first("end of 2026"), "2026-12-31 23:59:59 -05:00")
    }

    // MARK: 10 localized words

    func testLocalizedDayWords() {
        let tomorrow = first("time tomorrow")
        XCTAssertEqual(first("time imorgon", language: "sv_SE"), tomorrow)
        XCTAssertEqual(first("time igår", language: "sv_SE"), first("time yesterday"))
        XCTAssertEqual(first("time idag", language: "sv_SE"), first("time today"))
        XCTAssertEqual(first("time mañana", language: "es_ES"), tomorrow)
        XCTAssertEqual(first("time ayer", language: "es_ES"), first("time yesterday"))
        XCTAssertEqual(first("time hoy", language: "es_ES"), first("time today"))
    }

    // MARK: 11 bare DST gap note

    func testBareGapTimeShowsNote() {
        let rows = run("time 2026-03-08 02:30")
        XCTAssertEqual(rows?.first?.title, "2026-03-08 03:30:00 -04:00")
        XCTAssertTrue(rows?.first?.subtitle.contains("does not exist") ?? false, rows?.first?.subtitle ?? "nil")
        XCTAssertFalse(run("time 2026-03-08 03:30")?.first?.subtitle.contains("does not exist") ?? true)
    }
}
