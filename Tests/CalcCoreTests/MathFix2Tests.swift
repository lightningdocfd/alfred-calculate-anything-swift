import XCTest
@testable import CalcCore

final class MathFix2Tests: XCTestCase {
    private func math(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? { miscBlockingEvaluate(MathTool(), q, s) }
    private func units(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? { miscBlockingEvaluate(UnitsTool(), q, s) }
    private func data(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? { miscBlockingEvaluate(DataStorageTool(), q, s) }
    private func mathTitle(_ q: String, _ s: Settings = Settings()) -> String? { math(q, s)?.first?.title }

    // 1
    func testModuloWholeNumbersExact() {
        XCTAssertEqual(mathTitle("1e15 % 7"), "6")
        XCTAssertEqual(mathTitle("2^53 % 3"), "2")
        XCTAssertEqual(mathTitle("1e16 % 7"), "4")
        XCTAssertEqual(mathTitle("1e200 % 3e-150"), "1e-150")
        XCTAssertEqual(mathTitle("0.3 % 0.1"), "0")
        XCTAssertEqual(mathTitle("10 % 3"), "1")
    }

    // 2
    func testCompositeCarryUsesExactRatio() {
        XCTAssertEqual(units("0.95 kg to kg lb")?.first?.title, "0 kg 2.09 lb")
        XCTAssertEqual(units("0.95 m to m ft")?.first?.title, "0 m 3.12 ft")
        XCTAssertEqual(units("1.9999999 m to m cm")?.first?.title, "2 m 0 cm")
    }

    // 3
    func testCompositeOverflowIsInvalid() {
        for q in ["1e308 m to cm mm", "1e308 km to Mm m"] {
            XCTAssertEqual(units(q)?.count, 1, q)
            XCTAssertEqual(units(q)?.first?.valid, false, q)
            XCTAssertEqual(units(q)?.first?.title, "Invalid input", q)
        }
    }

    // 4
    func testSICaseCollisions() {
        let mpa = units("1 mPA to Pa")
        XCTAssertFalse(mpa?.contains { $0.title.contains("1,000,000") } ?? false, "\(String(describing: mpa))")
        XCTAssertEqual(units("1 mPa to Pa")?.first?.title, "0.001 Pa")
        XCTAssertEqual(units("1 MPa to Pa")?.first?.title, "1,000,000 Pa")
        XCTAssertEqual(units("100 MBps to kbps")?.first?.title, "800,000 kbps")
        XCTAssertEqual(units("100 Mbps to kbps")?.first?.title, "100,000 kbps")
        XCTAssertEqual(units("8 kBps to kbps")?.first?.title, "64 kbps")
        XCTAssertEqual(units("1 B/s to bps")?.first?.title, "8 bps")
        XCTAssertEqual(units("1 GBps to MBps")?.first?.title, "1,000 MBps")
    }

    // 5
    func testBitsVersusBytesByCase() {
        XCTAssertEqual(data("100 Mb to kb", Settings(environment: ["size_b_unit": "bits"]))?.first?.title, "100,000 kbit")
        XCTAssertEqual(data("100 Mb to Kb", Settings(environment: ["size_b_unit": "bits"]))?.first?.mods?.cmd?.arg, "100000")
        XCTAssertEqual(data("1 MB to kB")?.first?.title, "1,000 kB")
        XCTAssertEqual(data("8 Mb to MB", Settings(environment: ["size_b_unit": "bits"]))?.first?.title, "1 MB")
        XCTAssertEqual(data("1 mb to kB")?.first?.title, "1,000 kB")
    }

    // 6
    func testBareSIUnitsShowDefaults() {
        XCTAssertFalse((units("100 Mm") ?? []).isEmpty)
        XCTAssertFalse((units("100 mJ") ?? []).isEmpty)
    }

    // 7
    func testCompositeUsesShortTimeLabels() {
        XCTAssertEqual(units("1 h to min s")?.first?.title, "60 min 0 s")
        XCTAssertEqual(units("2.5 h to h min")?.first?.title, "2 h 30 min")
    }

    // 8
    func testHexLiteralPrecision() {
        XCTAssertEqual(mathTitle("0x20000000000001 - 0x20000000000000"), "1")
        XCTAssertEqual(mathTitle("0x10 + 5"), "21")
    }

    // 9
    func testGluedImplicitMultiplicationBindsTight() {
        XCTAssertEqual(mathTitle("1/2pi"), "0.16")
        XCTAssertEqual(mathTitle("2pi / 2pi"), "1")
        XCTAssertEqual(mathTitle("2pi"), "6.28")
        XCTAssertEqual(mathTitle("6/2(1+2)"), "9")
        XCTAssertEqual(mathTitle("10 / 2(5)"), "25")
        XCTAssertEqual(mathTitle("6 / 2 pi"), "9.42")
        XCTAssertEqual(mathTitle("1/2sin(0)"), "Cannot divide by zero")
    }

    // 10
    func testMalformedThousandsGroupRejectedUnderUSDefaults() {
        XCTAssertNil(NumberFormat.parse("12,3456", settings: Settings()))
        XCTAssertNil(math("12,3456 + 0"))
        XCTAssertEqual(NumberFormat.parse("12,345", settings: Settings()), 12345)
        XCTAssertEqual(NumberFormat.parse("1,5", settings: Settings()), 1.5)
        var eu = Settings(); eu.decimalSeparator = ","; eu.thousandsSeparator = "."
        XCTAssertEqual(NumberFormat.parse("1.2345", settings: eu), 1.2345)
    }
}
