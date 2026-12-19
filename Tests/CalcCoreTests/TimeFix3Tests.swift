import XCTest
@testable import CalcCore

/// Regression tests for millisecond timestamps of shifted instants, leap days in leap years, repeated DST hours and chained "in" zones.
final class TimeFix3Tests: XCTestCase {
    private func at(_ iso: String) -> TimeInterval { ISO8601DateFormatter().date(from: iso)!.timeIntervalSince1970 }

    private func titles(_ q: String, now iso: String = "2026-12-19T10:22:00-05:00", zone: String = "America/New_York") -> [String] {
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

    func testMillisecondsFollowTheFinalInstant() {
        XCTAssertEqual(titles("1969-12-31T23:59:59.500Z to unix"), ["-1", "-500"])
        XCTAssertEqual(titles("1970-01-01T00:00:00.500Z + 0.5 seconds to unix"), ["1", "1000"])
        XCTAssertEqual(titles("2024-01-01T00:00:00.250Z + 0.9 seconds to unix"), ["1704067201", "1704067201150"])
        XCTAssertEqual(titles("timestamp of 9999-01-01T00:00:00.123Z"), ["253370764800", "253370764800123"])
    }

    func testLeapDayInALeapYear() {
        XCTAssertEqual(titles("days until feb 29", now: "2028-03-01T10:00:00-05:00").first, "1460 days")
        XCTAssertEqual(titles("days since feb 29", now: "2028-01-10T10:00:00-05:00").first, "1411 days")
    }

    func testLeapDayAcceptsAClockTime() {
        let now = "2026-12-19T10:22:00-05:00"
        let hours = Int((at("2028-02-29T12:00:00-05:00") - at(now)) / 3600)
        XCTAssertEqual(titles("hours until feb 29 12:00").first, "\(hours) hours")
        let h2 = Int((at("2028-02-29T12:00:00-05:00") - at("2028-02-29T09:00:00-05:00")) / 3600)
        XCTAssertEqual(titles("hours until feb 29 12:00", now: "2028-02-29T09:00:00-05:00").first, "\(h2) hours")
    }

    func testRepeatedDstHourBoundaries() {
        let now = "2026-11-01T01:30:00-05:00"
        XCTAssertEqual(titles("end of this hour", now: now).first, "2026-11-01 01:59:59 -05:00")
        XCTAssertEqual(titles("start of this hour", now: now).first, "2026-11-01 01:00:00 -05:00")
        let first = "2026-11-01T01:30:00-04:00"
        XCTAssertEqual(titles("end of this hour", now: first).first, "2026-11-01 01:59:59 -04:00")
        XCTAssertEqual(titles("start of this hour", now: first).first, "2026-11-01 01:00:00 -04:00")
    }

    func testHalfHourZoneHourBoundaries() {
        let now = "2026-12-19T10:22:00+05:30"
        XCTAssertEqual(titles("end of this hour", now: now, zone: "Asia/Kolkata").first, "2026-12-19 10:59:59 +05:30")
        XCTAssertEqual(titles("start of this hour", now: now, zone: "Asia/Kolkata").first, "2026-12-19 10:00:00 +05:30")
    }

    func testChainedInBetweenZones() {
        let expected = titles("3pm new york to tokyo")
        XCTAssertFalse(expected.isEmpty)
        XCTAssertEqual(titles("3pm in new york in tokyo"), expected)
        XCTAssertEqual(titles("3pm new york in tokyo"), expected)
        XCTAssertEqual(titles("time in new york in tokyo"), titles("time in new york to tokyo"))
        XCTAssertFalse(titles("time in new york in tokyo").isEmpty)
    }
}
