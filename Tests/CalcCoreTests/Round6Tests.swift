import XCTest
@testable import CalcCore

/// Round-six review reproducers.
final class Round6Tests: XCTestCase {
    private func first(_ query: String) -> String? { round2Run(query).first?.title }
    private func titles(_ query: String) -> [String] { round2Run(query).map(\.title) }

    func testInterestEffectiveRateCopiesShownDigits() {
        XCTAssertEqual(round2Run("1000 at 5% for 10 years monthly").last?.arg, "5.1162")
        XCTAssertEqual(round2Run("1000 at 5% for 6 months continuously").last?.arg, "5.1271")
    }

    func testMarginOfOneHundredPercentWithPrice() {
        XCTAssertEqual(first("price 100 margin 100%"), "Cost 0")
        XCTAssertEqual(first("cost 100 margin 100%"), "Invalid input")
    }

    func testZeroCostWithMarkup() {
        XCTAssertEqual(titles("cost 0 markup 50%"), ["Price 0", "Profit 0"])
        XCTAssertEqual(titles("price 0 markup 50%"), ["Cost 0", "Profit 0"])
    }

    func testTangentAtPoleIsDomainError() {
        XCTAssertEqual(first("tan(pi/2)"), "Invalid input")
        XCTAssertEqual(first("tan(3pi/2)"), "Invalid input")
        XCTAssertEqual(first("tan(pi/4)"), "1")
        XCTAssertEqual(first("tan(pi)"), "0")
    }

    func testBitRateSlashSpellings() {
        XCTAssertEqual(first("5 Mb/s to MB/s"), "0.625 MBps")
        XCTAssertEqual(first("5 kb/s to kB/s"), "0.625 kBps")
        XCTAssertEqual(first("8 Gb/s to GB/s"), "1 GBps")
        XCTAssertEqual(first("1 Tb/s to Gb/s"), "1,000 Gbps")
        XCTAssertEqual(first("5 MB/s to Mb/s"), "40 Mbps")
    }

    func testPercentBeforeModuloAndOf() {
        XCTAssertEqual(first("50% % 3"), "0.5")
        XCTAssertEqual(first("15% of 80 + 1"), "13")
        XCTAssertEqual(first("15% of 80"), "12")
    }

    func testVatPrefixKeepsSignAndRate() {
        XCTAssertEqual(titles("vat 100 + vat 5%"), ["100 plus VAT = 105"])
        XCTAssertEqual(titles("vat 100 - vat 5%"), ["100 minus VAT = 95.24"])
        XCTAssertEqual(titles("vat 100 + vat"), ["100 plus VAT = 116"])
        XCTAssertEqual(titles("vat 100 - vat"), ["100 minus VAT = 86.21"])
        XCTAssertEqual(titles("vat 100").count, 3)
    }

    func testExplicitZeroBaseIsInvalid() {
        XCTAssertEqual(round2Run("1em to px base 0").first?.valid, false)
        XCTAssertEqual(first("1em to px base 20"), "20px")
    }

    func testNegativeTipPercentIsInvalid() {
        XCTAssertEqual(first("tip 85 at -10%"), "Invalid input")
        XCTAssertEqual(first("tip 85 at 10%"), "Total 93.5")
    }
}

final class Round6TimeTests: XCTestCase {
    private func items(_ query: String, now iso: String = "2026-12-20T10:22:00-05:00") -> [AlfredItem] {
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
    private func titles(_ query: String, now iso: String = "2026-12-20T10:22:00-05:00") -> [String] { items(query, now: iso).map(\.title) }

    func testBareDayWordAgainstDateIsWholeDay() {
        XCTAssertEqual(titles("days between tomorrow and christmas").dropFirst().first, "4 days")
        XCTAssertEqual(titles("days between yesterday and 2026-12-25").dropFirst().first, "6 days")
        XCTAssertEqual(titles("hours between 2026-12-20 and tomorrow").first, "24 hours")
        XCTAssertEqual(titles("time tomorrow to 2026-12-25").dropFirst().first, "4 days")
        XCTAssertEqual(titles("hours between tomorrow and 2026-12-22 10:22").first, "24 hours")
    }

    func testYearlessLeapDayEverywhere() {
        XCTAssertEqual(titles("time feb 29").first, "2028-02-29 00:00:00 -05:00")
        XCTAssertEqual(titles("what day is feb 29").first, "Tuesday")
        XCTAssertEqual(titles("time week number of feb 29").first, "Week 9")
        XCTAssertEqual(titles("time feb 29 + 1 day").first, "2028-03-01 00:00:00 -05:00")
        XCTAssertEqual(titles("time 1 day after feb 29").first, "2028-03-01 00:00:00 -05:00")
        XCTAssertEqual(titles("time feb 29", now: "2028-12-20T10:22:00-05:00").first, "2028-02-29 00:00:00 -05:00")
        XCTAssertEqual(titles("days since feb 29").first, "1025 days")
    }

    func testCalendarFactOfInvalidDate() {
        XCTAssertEqual(items("what day is 2026-02-29").first?.subtitle, "Enter a valid date")
        XCTAssertEqual(items("time week number of 2026-02-30").first?.subtitle, "Enter a valid date")
    }
}
