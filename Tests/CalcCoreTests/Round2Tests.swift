import XCTest
@testable import CalcCore

/// Round-two review reproducers run through the full default engine.
func round2Run(
    _ query: String, _ settings: Settings = Settings(), rates: RatesProviding? = nil, now: Date = Date()
) -> [AlfredItem] {
    final class Box: @unchecked Sendable { var value: [AlfredItem] = [] }
    let box = Box(), done = DispatchSemaphore(value: 0)
    let ctx = Context(settings: settings, rates: rates, now: now, dataDir: URL(fileURLWithPath: "/tmp"))
    let engine = Engine(tools: DefaultEngine.tools(settings: settings))
    Task.detached { box.value = await engine.run(query, context: ctx).items; done.signal() }
    done.wait()
    return box.value
}

final class Round2MathTests: XCTestCase {
    private func first(_ query: String, _ settings: Settings = Settings()) -> String? {
        round2Run(query, settings).first?.title
    }
    private func raw(_ query: String, _ settings: Settings = Settings()) -> String? {
        round2Run(query, settings).first?.mods?.cmd?.arg
    }

    func testPercentBeforeProductIsPlainFraction() {
        XCTAssertEqual(first("100 + 20% * 50"), "110")
        XCTAssertEqual(first("100 + 50% * 10"), "105")
        XCTAssertEqual(first("100 + 20% / 2"), "100.1")
        XCTAssertEqual(first("100 + 20%"), "120")
        XCTAssertEqual(first("100 - 20% + 5"), "85")
    }

    func testTrigOfHugeArgumentIsNotZeroed() {
        XCTAssertEqual(raw("sin(1e15)"), "0.8582727932")
        XCTAssertEqual(raw("sin(1e16)"), "0.7796880066")
        XCTAssertNotEqual(first("cos(1e16)"), "0")
        XCTAssertEqual(first("sin(pi)"), "0")
        XCTAssertEqual(first("sin(1000 * pi)"), "0")
    }

    func testHexSumRawCopyIsExact() {
        XCTAssertEqual(raw("0x20000000000000 + 0x1"), "9007199254740993")
        XCTAssertEqual(raw("0x1 + 0x2"), "3")
    }

    func testHugePercentAddition() {
        XCTAssertEqual(first("1e308 + 10%"), "1.1e+308")
        XCTAssertEqual(first("1e308 - 10% "), "9e+307")
    }

    func testCopyOfLargestDoubleStaysFinite() {
        let items = round2Run("1.7976931348623157e308+0")
        XCTAssertEqual(items.first.flatMap { Double($0.arg) }?.isFinite, true)
        XCTAssertEqual(items.first?.mods?.cmd.flatMap { Double($0.arg) }?.isFinite, true)
    }

    func testRawCopyKeepsTwelveDecimals() {
        var twelve = Settings(); twelve.decimals = 12
        XCTAssertEqual(first("2^0.5", twelve), "1.414213562373")
        XCTAssertEqual(raw("2^0.5", twelve), "1.414213562373")
    }

    func testFractionOfTinyDecimalWithLeadingZero() {
        XCTAssertEqual(first("0.000000000000001 to fraction"), first(".000000000000001 to fraction"))
        XCTAssertNotNil(first("0.000000000000001 to fraction"))
    }
}

final class Round2UnitsTests: XCTestCase {
    private func titles(_ query: String) -> [String] { round2Run(query).map(\.title) }
    private func first(_ query: String) -> String? { round2Run(query).first?.title }

    func testPrefixedWattHourElectronvoltAndBar() {
        XCTAssertEqual(first("1 mWh to Wh"), "0.001 Wh")
        XCTAssertEqual(first("1 meV to eV"), "0.001 eV")
        XCTAssertEqual(first("1 Mbar to bar"), "1,000,000 bar")
        XCTAssertEqual(first("1 keV to eV"), "1,000 eV")
        XCTAssertEqual(first("1 MWh to kWh"), "1,000 kWh")
        XCTAssertEqual(first("1 MeV to eV"), "1,000,000 eV")
        XCTAssertEqual(first("1 mbar to bar"), "0.001 bar")
        XCTAssertEqual(first("1 kWh to Wh"), "1,000 Wh")
    }

    func testWholeAndRemainderRowUsesUnroundedValue() {
        XCTAssertEqual(titles("5 ft 10 in").dropFirst().first, "5 ft, 10 in")
        XCTAssertEqual(titles("1 m to ft").last, "3 ft, 3.37007874 in")
        XCTAssertEqual(titles("100 ft to m").last, "30 m, 48 cm")
        XCTAssertEqual(titles("6 ft to m").count, 2)
    }

    func testMetricHorsepowerSymbol() {
        XCTAssertEqual(first("1 PS to kW"), "0.73549875 kW")
        XCTAssertEqual(first("1 Ps to kW"), "0.73549875 kW")
        XCTAssertTrue(first("1 Ms to s")?.hasPrefix("Ambiguous unit") == true)
    }

    func testSpacedSymbolsAreNotMerged() {
        XCTAssertNotEqual(first("3 m to m m"), "3,000 mm")
        XCTAssertEqual(first("1 fl oz to ml"), "29.57352956 ml")
        XCTAssertEqual(first("1 sq m to sq ft"), "10.76391042 sqft")
        XCTAssertEqual(first("1 foot pound to j"), "1.35581795 j")
    }

    func testTinyResultsKeepNineDigits() {
        XCTAssertEqual(first("1 ev to j"), "1.602176634e-19 j")
        XCTAssertEqual(first("1.23456789 nm to m"), "1.23456789e-09 m")
    }
}

final class Round2RewriteTests: XCTestCase {
    private func titles(_ query: String) -> [String] { round2Run(query).map(\.title) }

    func testCompoundTotalKeepsTinyPrecision() {
        XCTAssertEqual(titles("0.000000000000001 km 0.000000000000001 m to pm").first, "1.001 pm")
    }

    func testTinyLakhKeepsPrecision() {
        XCTAssertEqual(titles("1e-20 lakh").first, "1e-15")
    }

    func testLakhBeforeCommaTargetList() {
        XCTAssertEqual(titles("10 lakh to crore, lakh"), ["0.1 crore", "10 lakh"])
    }
}

final class Round2TimeTests: XCTestCase {
    private func titles(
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

    func testBareHolidayRollsToNextOccurrence() {
        XCTAssertEqual(titles("new year").first, "2027-01-01 00:00:00 -05:00")
        XCTAssertEqual(titles("christmas").first, "2026-12-25 00:00:00 -05:00")
        XCTAssertEqual(titles("new year 2026").first, "2026-01-01 00:00:00 -05:00")
    }

    func testAccentedAndEtcZones() {
        XCTAssertNotEqual(titles("time in zürich").first, "Unknown time zone")
        XCTAssertEqual(titles("time in zürich").first, titles("time in zurich").first)
        XCTAssertEqual(titles("time in são paulo").first, titles("time in sao paulo").first)
        XCTAssertEqual(titles("time in etc/utc").first?.hasPrefix("15:22 "), true)
        XCTAssertEqual(titles("time in Etc/GMT+5").first?.hasPrefix("10:22 "), true)
    }

    func testNegativeRelativeTermIsNotADate() {
        XCTAssertFalse(titles("today - -1 days").contains("0 days"))
        XCTAssertEqual(titles("today - -1 days").first, "2026-12-20 00:00:00 -05:00")
        XCTAssertEqual(titles("today + -1 days").first, "2026-12-18 00:00:00 -05:00")
        XCTAssertEqual(titles("today - 1 days").first, "2026-12-18 00:00:00 -05:00")
    }

    func testDaysUntilClockTimeAgreesWithTotalDays() {
        XCTAssertEqual(titles("days until 2026-12-20 08:00").first, "21 hours")
        XCTAssertEqual(titles("until 2026-12-20 08:00").dropFirst().first, "0 days")
        XCTAssertEqual(titles("days until 2026-12-22 08:00").first, "2 days")
        XCTAssertEqual(titles("days until 2026-12-25").first, "6 days")
    }

    func testPairedHolidaysResolveRelativeToEachOther() {
        XCTAssertEqual(titles("christmas to new year", now: "2026-12-26T10:00:00-05:00").first, "7 days")
        XCTAssertEqual(titles("christmas to new year").first, "7 days")
        XCTAssertEqual(titles("jan 5 to jan 1").first, "4 days")
    }

    func testStartOfHourAcrossHalfHourShift() {
        XCTAssertEqual(
            titles("time start of hour", now: "2024-10-05T15:50:00Z", zone: "Australia/Lord_Howe").first,
            "2024-10-06 02:30:00 +11:00")
        XCTAssertEqual(
            titles("time start of hour", now: "2024-10-05T16:10:00Z", zone: "Australia/Lord_Howe").first,
            "2024-10-06 03:00:00 +11:00")
    }

    func testFractionalSecondLetters() {
        XCTAssertEqual(titles("2024-01-01T00:00:00.999Z", zone: "UTC", format: "Y-m-d H:i:s.v").first, "2024-01-01 00:00:00.999")
        XCTAssertEqual(titles("2024-01-01T00:00:00.25Z", zone: "UTC", format: "s.u").first, "00.250000")
    }
}
