import XCTest
@testable import CalcCore

/// Round-seven review reproducers.
final class Round7Tests: XCTestCase {
    private func first(_ query: String) -> String? { round2Run(query).first?.title }
    private func titles(_ query: String) -> [String] { round2Run(query).map(\.title) }

    private func at(_ iso: String) -> TimeInterval { ISO8601DateFormatter().date(from: iso)!.timeIntervalSince1970 }

    private func time(_ query: String, now iso: String = "2026-12-19T10:22:00-05:00") -> [AlfredItem]? {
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
        time(query, now: now)?.first?.title
    }

    private func isInvalidDate(_ items: [AlfredItem]?) -> Bool {
        items?.count == 1 && items?.first?.title == "..." && items?.first?.valid == false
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
            XCTAssertTrue(isInvalidDate(time(query)), query)
        }
        XCTAssertEqual(round2Run("2026-02-30").first?.subtitle, "Enter a valid date")
        XCTAssertEqual(round2Run("2026-04-31").first?.valid, false)
        XCTAssertEqual(t1("what day is feb 29 2028"), "Tuesday")
        XCTAssertEqual(t1("what day is feb 29"), "Tuesday")
        XCTAssertEqual(t1("days between 2028-02-29 and 2028-03-01")?.hasPrefix("1 day"), true)
        XCTAssertEqual(first("2026-12-10"), "December 10th, 2026, 12:00:00 am")
        XCTAssertEqual(first("2026-1-30"), "1,995")
        XCTAssertEqual(first("30/02/2026"), first("30/2/2026"))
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

    func testVatPrefixSignBeforeRate() {
        XCTAssertEqual(titles("vat 100 - 21%"), ["100 minus VAT = 82.64"])
        XCTAssertEqual(titles("vat 100 + 21%"), ["100 plus VAT = 121"])
        XCTAssertEqual(titles("vat 100 plus 21%"), ["100 plus VAT = 121"])
        XCTAssertEqual(titles("vat 100 minus 21"), ["100 minus VAT = 82.64"])
        XCTAssertEqual(titles("vat 100 at 21%").count, 3)
        XCTAssertEqual(titles("vat 100 21%").count, 3)
    }

    func testInfinitePowerIntermediateIsInvalid() {
        XCTAssertEqual(first("1 + 17/(45^256)"), "Invalid input")
        XCTAssertEqual(first("1 + 1/(10^400)"), "Invalid input")
        XCTAssertEqual(first("2^10"), "1,024")
        XCTAssertEqual(first("1 + 2^-2000"), "Invalid input")
    }

    func testNegativeTypedBaseIsInvalid() {
        XCTAssertEqual(round2Run("2rem to px base -1px").first?.valid, false)
        XCTAssertEqual(round2Run("2rem to px base -1").first?.valid, false)
        XCTAssertEqual(first("2rem to px base 10px"), "20px")
    }

    func testHugePeopleCountIsInvalid() {
        XCTAssertEqual(first("tip 50 at 15% for 99999999999999999999 people"), "Invalid input")
        XCTAssertEqual(first("tip 50 at 15% for 2 people"), "Each pays 28.75")
    }

    func testInvisibleCharactersAndEnDash() {
        XCTAssertEqual(first("2\u{200B}+1"), "3")
        XCTAssertEqual(first("\u{FEFF}2+1"), "3")
        XCTAssertEqual(first("2+1\u{200E}"), "3")
        XCTAssertEqual(first("2 \u{2013} 1"), "1")
        XCTAssertEqual(first("\u{200B}"), nil)
    }

    func testDiscountOverOneHundredPercentIsInvalid() {
        XCTAssertEqual(first("200% off 50"), "Invalid input")
        XCTAssertEqual(first("100% off 50"), "0")
        XCTAssertEqual(first("-10% off 50"), "Invalid input")
        XCTAssertEqual(first("20% off 150"), "120")
    }
}
