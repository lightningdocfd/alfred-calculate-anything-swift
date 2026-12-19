import XCTest
@testable import CalcCore

/// Regression tests for hour boundaries, clock-only until/since, civil day counts, multi-hop zones, millisecond timestamps and leap days.
final class TimeFix2Tests: XCTestCase {
    private func at(_ iso: String) -> TimeInterval { ISO8601DateFormatter().date(from: iso)!.timeIntervalSince1970 }

    private func run(_ q: String, now iso: String = "2026-12-19T10:22:00-05:00", zone: String = "America/New_York") -> [AlfredItem]? {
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

    private func titles(_ q: String, now: String = "2026-12-19T10:22:00-05:00") -> [String] { run(q, now: now)?.map(\.title) ?? [] }

    func testHourBoundariesStepAnHour() {
        XCTAssertEqual(titles("start of next hour").first, "2026-12-19 11:00:00 -05:00")
        XCTAssertEqual(titles("start of last hour").first, "2026-12-19 09:00:00 -05:00")
        XCTAssertEqual(titles("end of next hour").first, "2026-12-19 11:59:59 -05:00")
        XCTAssertEqual(titles("start of this hour").first, "2026-12-19 10:00:00 -05:00")
        XCTAssertEqual(titles("start of next day").first, "2026-12-20 00:00:00 -05:00")
    }

    func testClockOnlyTargetRollsToNextOrPreviousDay() {
        XCTAssertEqual(titles("until midnight").first, "13 hours, 38 minutes")
        XCTAssertEqual(titles("hours until midnight").first, "13 hours")
        XCTAssertEqual(titles("hours since midnight").first, "10 hours")
        XCTAssertEqual(titles("hours until 11pm").first, "12 hours")
        XCTAssertEqual(titles("hours until 9am").first, "22 hours")
        XCTAssertEqual(titles("hours since 11pm").first, "11 hours")
    }

    func testHolidayAndNewYearOnTheDayItself() {
        let xmas = "2026-12-25T10:22:00-05:00"
        XCTAssertEqual(titles("days until christmas", now: xmas).first, "0 days")
        XCTAssertEqual(titles("until christmas", now: xmas).first, "0 days")
        XCTAssertEqual(titles("days until dec 25", now: xmas).first, "0 days")
        XCTAssertEqual(titles("days since dec 25", now: xmas).first, "0 days")
        XCTAssertEqual(titles("days until today").first, "0 days")
        let ny = "2027-01-01T10:22:00-05:00"
        XCTAssertEqual(titles("until new year", now: ny).first, "0 days")
        XCTAssertEqual(titles("days until new year", now: ny).first, "0 days")
    }

    func testDayCountsAgreeForDateOnlyTargets() {
        XCTAssertEqual(titles("days until christmas").first, "6 days")
        XCTAssertEqual(titles("until christmas")[1], "6 days")
    }

    func testMultiHopZones() {
        XCTAssertEqual(titles("time in new york to tokyo").first, "00:22 JST (Sun 20 Dec)")
        XCTAssertEqual(titles("3pm est to pst to utc").count, 2)
        XCTAssertEqual(titles("3pm est to pst to utc").first, "12:00 PST (Sat 19 Dec)")
        XCTAssertEqual(titles("3pm new york to tokyo to london").count, 2)
        XCTAssertEqual(titles("3pm new york to tokyo to london").last, "20:00 GMT (Sat 19 Dec)")
        XCTAssertEqual(titles("time in paris, tokyo").count, 2)
        XCTAssertEqual(titles("3pm est in tokyo and london").count, 2)
        XCTAssertEqual(titles("time in new york -> tokyo").first, "00:22 JST (Sun 20 Dec)")
        XCTAssertEqual(titles("time in new york into tokyo").first, "00:22 JST (Sun 20 Dec)")
    }

    func testFractionalTimestampKeepsMilliseconds() {
        XCTAssertEqual(run("timestamp of 9999-01-01T00:00:00.123Z")?.map(\.title), ["253370764800", "253370764800123"])
        XCTAssertEqual(run("timestamp of 2024-01-01T00:00:00.5Z")?.last?.title, "1704067200500")
        XCTAssertEqual(run("timestamp of 2024-01-01T00:00:00Z")?.last?.title, "1704067200000")
    }

    func testLeapDayAndHolidayYears() {
        XCTAssertEqual(titles("days until feb 29").first, "437 days")
        XCTAssertEqual(titles("days since feb 29").first, "1024 days")
        XCTAssertEqual(titles("days until feb 29", now: "2028-01-10T10:00:00-05:00").first, "50 days")
        XCTAssertEqual(titles("days until christmas 2027").first, "371 days")
        XCTAssertEqual(titles("days since christmas 2025").first, "359 days")
    }
}
