import XCTest
@testable import CalcCore

/// Decimal-comma time amounts, chained offset terms and business-day edge cases.
final class Round1TimeTests: XCTestCase {
    // 2026-11-23 15:30:45 UTC (Monday 10:30:45 in New York)
    private let now: TimeInterval = 1_795_447_845

    private func run(_ query: String, zone: String = "America/New_York", comma: Bool = false,
                     nowAt: TimeInterval? = nil) -> [AlfredItem]? {
        var opts = TimeOptions(zone: TimeZone(identifier: zone) ?? .current)
        opts.formats = ["Y-m-d H:i:s"]
        var settings = Settings()
        if comma { settings.decimalSeparator = ","; settings.thousandsSeparator = "." }
        let ctx = Context(settings: settings, now: Date(timeIntervalSince1970: nowAt ?? now),
                          dataDir: URL(fileURLWithPath: "/tmp"))
        final class Box: @unchecked Sendable { var value: [AlfredItem]? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let tool = TimeTool(options: opts)
        Task.detached { box.value = await tool.evaluate(query, context: ctx); done.signal() }
        done.wait()
        return box.value
    }

    private func first(_ query: String, zone: String = "America/New_York", comma: Bool = false,
                       nowAt: TimeInterval? = nil) -> String? {
        run(query, zone: zone, comma: comma, nowAt: nowAt)?.first?.title
    }

    func testDecimalCommaAmounts() {
        XCTAssertEqual(first("time 2026-12-25 + 1,5 days", comma: true), "2026-12-26 12:00:00")
        XCTAssertEqual(first("time 2026-12-25 + 1.5 days"), "2026-12-26 12:00:00")
        XCTAssertEqual(first("time +1,5 days", comma: true), "2026-11-24 22:30:45")
    }

    func testUnsignedTermsFollowTheLastSign() {
        XCTAssertEqual(first("time 2026-12-25 + 1 week 2 days"), "2027-01-03 00:00:00")
        XCTAssertEqual(first("time 2026-12-25 - 1 week 2 days"), "2026-12-16 00:00:00")
        XCTAssertEqual(first("time +1 week 2 days"), "2026-12-02 10:30:45")
        XCTAssertEqual(first("time 2026-12-25 + 1 week + 2 days"), "2027-01-03 00:00:00")
    }

    func testBusinessDaysUntilToday() {
        // 2026-12-19 04:00 UTC is 23:00 on Friday 18 December in New York; the next instant is Saturday 19th
        let lateFriday: TimeInterval = 1_797_652_800 - 3600
        XCTAssertEqual(first("business days until dec 18", nowAt: lateFriday), "0 days")
        XCTAssertEqual(first("days until dec 18", nowAt: lateFriday), "0 days")
    }

    func testBusinessDaysUntilLeapDay() {
        XCTAssertNotNil(run("business days until feb 29")?.first(where: { $0.valid }))
    }

    func testSkippedDayIsNotABusinessDay() {
        XCTAssertEqual(first("business days between 2011-12-29 and 2011-12-31", zone: "Pacific/Apia"), "0 days")
        XCTAssertEqual(first("business days between 2011-12-28 and 2011-12-31", zone: "Pacific/Apia"), "1 day")
    }

    func testEndOfDayOnMidnightDSTStart() {
        XCTAssertEqual(first("end of 2018-11-04", zone: "America/Sao_Paulo"), "2018-11-04 23:59:59")
        XCTAssertEqual(first("start of 2018-11-04", zone: "America/Sao_Paulo"), "2018-11-04 01:00:00")
        XCTAssertEqual(first("end of 2026-11-23"), "2026-11-23 23:59:59")
    }

    func testSkippedLocalDateIsFlagged() {
        let sub = run("2011-12-30 12:00", zone: "Pacific/Apia")?.first?.subtitle ?? ""
        XCTAssertTrue(sub.contains("2011-12-30"), sub)
        XCTAssertFalse(run("2011-12-31 12:00", zone: "Pacific/Apia")?.first?.subtitle.contains("skipped") ?? true)
    }

    func testClockThenDateThenZone() {
        XCTAssertEqual(first("3pm on 2026-07-01 est to tokyo"), first("2026-07-01 3pm est to tokyo"))
        XCTAssertNotNil(first("3pm on 2026-07-01 est to tokyo"))
        XCTAssertEqual(first("3pm on 2026-07-01 to tokyo"), first("3pm 2026-07-01 to tokyo"))
        XCTAssertEqual(first("3pm tomorrow est to tokyo"), first("tomorrow 3pm est to tokyo"))
    }
}
