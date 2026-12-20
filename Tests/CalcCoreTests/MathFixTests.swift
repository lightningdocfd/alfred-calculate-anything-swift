import XCTest
@testable import CalcCore

final class MathFixTests: XCTestCase {
    private func run(_ q: String, _ s: Settings = Settings()) -> [AlfredItem] {
        final class Box: @unchecked Sendable { var value: [AlfredItem] = [] }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let ctx = Context(settings: s, dataDir: URL(fileURLWithPath: "/tmp"))
        Task.detached { box.value = await Engine(tools: DefaultEngine.tools(settings: s)).run(q, context: ctx).items; done.signal() }
        done.wait()
        return box.value
    }
    private func first(_ q: String, _ s: Settings = Settings()) -> String? { run(q, s).first?.title }
    private func titles(_ q: String) -> [String] { run(q).map(\.title) }

    func testFullwidthHexDoesNotTrap() {
        _ = run("#ＦＦ００００"); _ = run("ＦＦ００００"); _ = run("#ff0000")
        XCTAssertNotNil(ColorMath.parse("#ff0000", allowBareHex: false))
        XCTAssertNil(ColorMath.parse("#ＦＦ００００", allowBareHex: false))
    }

    func testSIPrefixCase() {
        XCTAssertEqual(first("1 mPa to Pa"), "0.001 Pa")
        XCTAssertEqual(first("1 Mm to m"), "1,000,000 m")
        XCTAssertEqual(first("1 MPa to kPa"), "1,000 kPa")
        XCTAssertEqual(first("1 mm to m"), "0.001 m")
        XCTAssertEqual(first("1 MB to KB"), "1,000 kB")
    }

    func testModuloExact() {
        XCTAssertEqual(first("2000000000001 % 10"), "1")
        XCTAssertEqual(first("10 % 3"), "1")
        XCTAssertEqual(first("0.3 % 0.1"), "0")
        XCTAssertEqual(first("1.5 % 1"), "0.5")
    }

    func testCalorie() {
        XCTAssertEqual(first("1 calorie to joules", Settings(environment: ["calorie_unit": "small"])), "4.184 J")
        XCTAssertEqual(first("1 calorie to cal", Settings(environment: ["calorie_unit": "small"])), "1 cal")
        XCTAssertEqual(first("1 Cal to J"), "4,184 J")
        XCTAssertEqual(first("1 kcal to J"), "4,184 J")
        XCTAssertEqual(first("1 food calorie to J"), "4,184 J")
    }

    func testKilonewtonAndErrorNames() {
        XCTAssertEqual(first("1000 newton to kn"), "1 kN")
        XCTAssertEqual(first("10 kn to mph"), "11.50779448 mph")
        let err = first("1 n to knot") ?? ""
        XCTAssertFalse(err.contains(" n to"), err)
        XCTAssertTrue(err.contains("newton"), err)
    }

    func testHugeUnitOutputScientific() {
        let t = first("1e200 km to mm") ?? ""
        XCTAssertTrue(t.contains("e"), t)
        XCTAssertLessThan(t.count, 30)
        XCTAssertTrue((first("1e200 mb to kb") ?? "").contains("e"))
    }

    func testFractionOverflowSafe() {
        XCTAssertEqual(first("frac 1/4000000000+1/4000000000"), "1/2000000000")
        XCTAssertEqual(first("1/3 + 1/6"), "1/2")
    }

    func testSpacedDivisionOfFractionLiterals() {
        XCTAssertEqual(first("1/2 / 1/4"), "2")
        XCTAssertEqual(first("10 / 4"), "2.5")
    }

    func testVatZero() {
        let r = run("vat 0")
        XCTAssertEqual(r.count, 3)
        XCTAssertTrue(r.allSatisfy { $0.valid })
        XCTAssertEqual(r.first?.title, "VAT of 0 = 0")
    }

    func testImplicitMultiplication() {
        XCTAssertEqual(first("2pi"), "6.28")
        XCTAssertEqual(first("2(3+4)"), "14")
        XCTAssertEqual(first("3 sin(0)"), "0")
        XCTAssertEqual(first("2 sqrt(16)"), "8")
        XCTAssertEqual(first("(1+1)(2+2)"), "8")
        XCTAssertEqual(first("2 e"), "5.44")
        XCTAssertNil(run("2e").first)
    }

    func testHexLiteralsAndInverseTrig() {
        XCTAssertEqual(first("0x10 + 5"), "21")
        XCTAssertEqual(first("0xff * 2"), "510")
        XCTAssertEqual(first("asin(1)"), "1.57")
        XCTAssertEqual(first("acos(1)"), "0")
        XCTAssertEqual(first("atan(1) * 4"), "3.14")
        XCTAssertEqual(first("asin(2)"), "Invalid input")
    }

    func testCommaDecimalSettingConsistent() {
        var s = Settings(); s.decimalSeparator = ","; s.thousandsSeparator = "."
        XCTAssertEqual(first("1.5 + 1", s), "2,5")
        XCTAssertEqual(first("1.2345 + 1", s), "2,23")
        XCTAssertEqual(first("1.234 + 1", s), "1.235")
        XCTAssertEqual(first("1.234.567 + 1", s), "1.234.568")
        XCTAssertNil(NumberFormat.parse("12,3456", settings: Settings()))
    }

    func testDataRates() {
        XCTAssertEqual(first("1 kbps to mbps"), "0.001 Mbps")
        XCTAssertEqual(first("8 Mbps to kbps"), "8,000 kbps")
        XCTAssertEqual(first("1 Gbps to Mbps"), "1,000 Mbps")
        XCTAssertEqual(first("1 bps to kbps"), "0.001 kbps")
        XCTAssertEqual(first("1 Tbps to Gbps"), "1,000 Gbps")
    }

    func testCompositeOutput() {
        XCTAssertTrue(titles("1 m to ft in").contains("3 ft 3.37 in"), "\(titles("1 m to ft in"))")
        XCTAssertTrue(titles("10 kg to lb oz").contains("22 lb 0.74 oz"), "\(titles("10 kg to lb oz"))")
        XCTAssertTrue(titles("70 kg to st lb").contains("11 st 0.32 lb"), "\(titles("70 kg to st lb"))")
        XCTAssertTrue(titles("5 ft to ft in").contains("5 ft 0 in"), "\(titles("5 ft to ft in"))")
    }
}
