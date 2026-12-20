import XCTest
@testable import CalcCore

/// Round-five review reproducers.
final class Round5UnitsMathTests: XCTestCase {
    private func first(_ query: String) -> String? { round2Run(query).first?.title }

    func testSpacedNewtonMetreShowsAmbiguousUnit() {
        XCTAssertEqual(first("10 N m"), "Ambiguous unit N m: check its capitalisation")
        XCTAssertEqual(first("10 N m to in"), "Ambiguous unit N m: check its capitalisation")
        XCTAssertEqual(first("10 Nm"), "Ambiguous unit Nm: check its capitalisation")
        XCTAssertEqual(first("1 ft lb to j"), "1.35581795 j")
        XCTAssertEqual(first("1 kW h to J"), "3,600,000 J")
    }

    func testAllCapsByteRates() {
        XCTAssertEqual(first("5 MB/S TO MBPS"), "40 Mbps")
        XCTAssertEqual(first("5 MB/S TO GB/S"), "0.005 GBps")
        XCTAssertEqual(first("5 Mbps to MB/s"), "0.625 MBps")
        XCTAssertEqual(first("5 MB/s to Mbps"), "40 Mbps")
    }

    func testAttachedPercentBeforeParenthesisMultiplies() {
        XCTAssertEqual(first("20% (5)"), "1")
        XCTAssertEqual(first("20%(5)"), "1")
        XCTAssertEqual(first("100 + 20%(2)"), "100.4")
        XCTAssertEqual(first("100 + 20% (2)"), "100.4")
        XCTAssertEqual(first("20 % (5)"), "0")
        XCTAssertEqual(first("21 % (5)"), "1")
        XCTAssertEqual(first("(100)%(7)"), "2")
        XCTAssertEqual(first("100 + 20%"), "120")
    }

    func testModuloByPercent() {
        XCTAssertEqual(first("100 % 20%"), "0")
        XCTAssertEqual(first("1 % 30%"), "0.1")
        XCTAssertEqual(first("100 % 30"), "10")
    }

    func testVatNegativeRate() {
        XCTAssertNotNil(round2Run("vat 100 at -10%").first(where: \.valid))
        XCTAssertEqual(round2Run("vat 100 at -10%").first?.title, round2Run("vat 100 at -10 %").first?.title)
        XCTAssertEqual(first("vat 100 at -100%"), "Invalid input")
    }

    func testMarginRowOmittedAtZeroPrice() {
        let titles = round2Run("cost 60 price 0").map(\.title)
        XCTAssertTrue(titles.contains("Profit -60"), "\(titles)")
        XCTAssertFalse(titles.contains { $0.hasPrefix("Margin") }, "\(titles)")
    }

    func testNonBreakingSpacesReadAsSpaces() {
        for space in ["\u{00A0}", "\u{202F}", "\u{2009}"] {
            let code = String(space.unicodeScalars.first?.value ?? 0, radix: 16)
            XCTAssertEqual(first("5 km\(space)to mi"), "3.10685596 mi", "U+\(code)")
            XCTAssertEqual(first("5\(space)km to mi"), "3.10685596 mi")
        }
    }
}

final class Round5TimeTests: XCTestCase {
    private func items(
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
    private func titles(_ query: String, now iso: String = "2026-12-20T10:22:00-05:00") -> [String] {
        items(query, now: iso).map(\.title)
    }

    /// Runs a full-engine query on another thread and fails if it takes longer than `limit` seconds.
    private func finishes(_ query: String, within limit: Double) -> Bool {
        let done = DispatchSemaphore(value: 0)
        Thread.detachNewThread { _ = round2Run(query); done.signal() }
        return done.wait(timeout: .now() + limit) == .success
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
        XCTAssertEqual(titles("today - 1 day 1 day 1 day").first, "2026-12-17 00:00:00 -05:00")
        XCTAssertEqual(titles("today - 1 day - -1 day, and 2 days").first, "2026-12-18 00:00:00 -05:00")
        XCTAssertEqual(titles("today + 1 day and 2 days").first, "2026-12-23 00:00:00 -05:00")
    }

    func testDaysBetweenYearlessLeapDayInCommonYear() {
        XCTAssertEqual(titles("days between feb 29 and mar 1").dropFirst().first, "1 day")
        XCTAssertEqual(titles("feb 28 to feb 29").dropFirst().first, "1 day")
    }

    func testStartOfSecondAndMinute() {
        XCTAssertEqual(titles("start of minute").first, "2026-12-20 10:22:00 -05:00")
        XCTAssertEqual(titles("end of minute").first, "2026-12-20 10:22:59 -05:00")
        XCTAssertEqual(titles("start of second", now: "2026-12-20T10:22:07-05:00").first, "2026-12-20 10:22:07 -05:00")
    }

    func testYearlessLeapDayIsNotShiftedToFebruary28() {
        let rows = items("new year to feb 29", now: "2028-12-20T10:22:00-05:00")
        XCTAssertEqual(rows.dropFirst().first?.title, "59 days")
        XCTAssertEqual(rows.first?.subtitle, "Time difference between 2028-01-01 00:00:00 and 2028-02-29 00:00:00")
    }

    func testRolledHolidayIsShiftedBack() {
        let rows = items("halloween to christmas")
        XCTAssertEqual(rows.dropFirst().first?.title, "55 days")
        XCTAssertEqual(rows.first?.subtitle, "Time difference between 2026-10-31 00:00:00 and 2026-12-25 00:00:00")
    }

    func testTodayAndTomorrowUseTheSameTimeOfDay() {
        XCTAssertEqual(titles("hours between today and tomorrow").first, "24 hours")
        XCTAssertEqual(titles("hours between today and tomorrow")[1], "1 day")
        XCTAssertEqual(titles("yesterday to tomorrow").first, "2 days")
    }
}
