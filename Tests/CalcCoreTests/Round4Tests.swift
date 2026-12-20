import XCTest
@testable import CalcCore

/// Round-four review reproducers run through the full default engine.
final class Round4UnitsTests: XCTestCase {
    private func first(_ query: String) -> String? { round2Run(query).first?.title }
    private func titles(_ query: String) -> [String] { round2Run(query).map(\.title) }

    func testTemperatureLandmarksHaveNoRoundingNoise() {
        XCTAssertEqual(first("32 f to c"), "0 c")
        XCTAssertEqual(first("32°F to °C"), "0 c")
        XCTAssertEqual(first("32 f"), "0 c")
        XCTAssertEqual(first("0 c to f"), "32 f")
        XCTAssertEqual(first("212 f to c"), "100 c")
        XCTAssertEqual(first("100 c to f"), "212 f")
        XCTAssertEqual(first("-40 f to c"), "-40 c")
        XCTAssertEqual(first("-40 c to f"), "-40 f")
        XCTAssertEqual(first("-273.15 c to k"), "0 k")
        XCTAssertEqual(first("0 k to c"), "-273.15 c")
        XCTAssertEqual(first("0 k to f"), "-459.67 f")
        XCTAssertEqual(first("-459.67 f to k"), "0 k")
        XCTAssertEqual(first("273.15 k to f"), "32 f")
        XCTAssertEqual(first("32 f to k"), "273.15 k")
    }

    func testFahrenheitSweepHasNoTinyNoise() {
        for degrees in -50...400 {
            for query in ["\(degrees) f to c", "\(degrees) c to f", "\(degrees) f to k", "\(degrees) c to k"] {
                let shown = first(query) ?? ""
                XCTAssertFalse(shown.contains("e-"), "\(query) -> \(shown)")
            }
        }
    }

    func testMixedCaseStopWordsKeepCapitalsFallback() {
        XCTAssertEqual(first("5 MM To IN"), "0.19685039 in")
        XCTAssertEqual(first("5 MM As IN"), "0.19685039 in")
        XCTAssertEqual(first("5 MM In IN"), "0.19685039 in")
        XCTAssertEqual(first("10 KM To MI"), first("10 KM to MI"))
    }

    func testSpacedNewtonMetreIsNotNanometre() {
        XCTAssertNotEqual(first("10 N m to in"), "0.00000039 in")
        XCTAssertNotEqual(first("10 N m to ft lb")?.hasPrefix("Error"), true)
        XCTAssertNil(round2Run("10 N m to in").first(where: \.valid))
        XCTAssertEqual(first("10 N m to ft lb"), "Ambiguous unit N m: check its capitalisation")
    }

    func testByteRateSlashSpellings() {
        XCTAssertEqual(first("5 Mbps to MB/s"), "0.625 MBps")
        XCTAssertEqual(first("100 MB/s to Gbps"), "0.8 Gbps")
        XCTAssertEqual(first("1 GB/s to MB/s"), "1,000 MBps")
        XCTAssertEqual(first("1 TB/s to GB/s"), "1,000 GBps")
        XCTAssertEqual(first("8 kbps to kB/s"), "1 kBps")
    }

    func testKilobarAndMillibarDefaultTargets() {
        XCTAssertEqual(titles("1 kbar").count, 3)
        XCTAssertEqual(titles("2 mbar").count, 3)
        XCTAssertEqual(first("1 kbar"), "14,503.77377302 psi")
    }

    func testSpacedPrefixRunStillNotMerged() {
        XCTAssertNil(first("3 m to m m"))
        XCTAssertNil(first("3 m to k m"))
    }

    func testUnicodeMinusSubtracts() {
        XCTAssertEqual(first("10 − 3"), "7")
        XCTAssertEqual(first("−5 + 2"), "-3")
    }
}

final class Round4TimeTests: XCTestCase {
    private func titles(
        _ query: String, now iso: String = "2026-12-19T10:22:00-05:00", zone: String = "America/New_York"
    ) -> [String] {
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
        return box.value?.map(\.title) ?? []
    }

    func testSpaceAfterOperandMinus() {
        XCTAssertEqual(titles("today - - 1 days").first, "2026-12-20 00:00:00 -05:00")
        XCTAssertEqual(titles("today + - 1 days").first, "2026-12-18 00:00:00 -05:00")
        XCTAssertEqual(titles("today - -1 days").first, "2026-12-20 00:00:00 -05:00")
    }

    func testYearlessPairsAgreeAcrossSpellings() {
        XCTAssertEqual(titles("new year to christmas").dropFirst().first, "358 days")
        XCTAssertEqual(titles("jan 1 to christmas").dropFirst().first, "358 days")
        XCTAssertEqual(titles("new year to dec 25").dropFirst().first, "358 days")
        XCTAssertEqual(titles("jan 5 to jan 1").dropFirst().first, "4 days")
        XCTAssertEqual(titles("christmas to new year").dropFirst().first, "7 days")
        XCTAssertEqual(titles("christmas to new year", now: "2026-12-26T10:00:00-05:00").dropFirst().first, "7 days")
        XCTAssertEqual(titles("dec 31 to june 1").dropFirst().first, "152 days")
    }

    func testDaysUntilClockUnderAnHourShowsMinutes() {
        XCTAssertEqual(titles("days until 00:30", now: "2026-12-19T00:14:00-05:00").first, "16 minutes")
        XCTAssertEqual(titles("days until 02:30", now: "2026-12-19T00:14:00-05:00").first, "2 hours")
    }

    func testHoursBetweenDates() {
        XCTAssertEqual(titles("hours between march 8 2026 and march 9 2026").first, "23 hours")
        XCTAssertEqual(titles("days between march 8 2026 and march 9 2026").dropFirst().first, "1 day")
    }
}
