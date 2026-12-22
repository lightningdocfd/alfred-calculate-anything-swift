import XCTest
@testable import CalcCore

final class GenericUSZoneTests: XCTestCase {
    private let summer: TimeInterval = 1_783_526_400 // 2026-07-08 16:00 UTC

    private func first(_ q: String) -> AlfredItem? {
        let ctx = Context(now: Date(timeIntervalSince1970: summer), dataDir: URL(fileURLWithPath: "/tmp"))
        final class Box: @unchecked Sendable { var value: [AlfredItem]? }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let tool = TimeTool(options: TimeOptions(zone: TimeZone(identifier: "America/New_York")!))
        Task.detached { box.value = await tool.evaluate(q, context: ctx); done.signal() }
        done.wait()
        return box.value?.first
    }

    func testGenericUSAbbreviationsFollowDaylightSaving() {
        XCTAssertEqual(first("3pm est to utc")?.title, "19:00 UTC (Wed 8 Jul)")
        XCTAssertEqual(first("3pm cst to utc")?.title, "20:00 UTC (Wed 8 Jul)")
        XCTAssertEqual(first("3pm mst to utc")?.title, "21:00 UTC (Wed 8 Jul)")
        XCTAssertEqual(first("3pm pst to utc")?.title, "22:00 UTC (Wed 8 Jul)")
        XCTAssertEqual(first("12:00 utc to est")?.title, "08:00 EDT (Wed 8 Jul)")
        XCTAssertEqual(first("12:00 utc to eastern time")?.title, "08:00 EDT (Wed 8 Jul)")
    }

    func testGenericUSAbbreviationsAreStandardInWinter() {
        XCTAssertEqual(first("2026-01-15 3pm est to utc")?.title, "20:00 UTC (Thu 15 Jan)")
        XCTAssertEqual(first("2026-01-15 3pm pst to utc")?.title, "23:00 UTC (Thu 15 Jan)")
    }

    func testExplicitOffsetsAndNoDSTZonesStayFixed() {
        XCTAssertEqual(first("3pm utc-5 to utc")?.title, "20:00 UTC (Wed 8 Jul)")
        XCTAssertEqual(first("3pm gmt-5 to utc")?.title, "20:00 UTC (Wed 8 Jul)")
        XCTAssertEqual(first("3pm phoenix to utc")?.title, "22:00 UTC (Wed 8 Jul)")
        XCTAssertEqual(first("3pm hst to utc")?.title, "01:00 UTC (Thu 9 Jul)")
        XCTAssertEqual(first("3pm edt to utc")?.title, "19:00 UTC (Wed 8 Jul)")
    }

    func testCSTKeepsItsRegionNote() {
        XCTAssertTrue(first("3pm cst to utc")?.subtitle.contains("China and Cuba differ") == true)
    }
}
