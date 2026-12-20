import XCTest
@testable import CalcCore

final class MathFix3Tests: XCTestCase {
    private func math(_ q: String) -> String? { miscBlockingEvaluate(MathTool(), q, Settings())?.first?.title }
    private func units(_ q: String) -> String? { miscBlockingEvaluate(UnitsTool(), q, Settings())?.first?.title }
    private func data(_ q: String, _ s: Settings = Settings()) -> String? { miscBlockingEvaluate(DataStorageTool(), q, s)?.first?.title }

    func testGluedConstantStaysOutOfExponent() {
        XCTAssertEqual(math("2^3pi"), "25.13")
        XCTAssertEqual(math("2**3pi"), "25.13")
        XCTAssertEqual(math("2pi^2"), "19.74")
        XCTAssertEqual(math("2pi / 2pi"), "1")
        XCTAssertEqual(math("6/2(1+2)"), "9")
        XCTAssertEqual(math("4/2sqrt(4)"), "1")
    }

    func testModuloKeepsRealRemainders() {
        XCTAssertEqual(math("1e15 % 0.3"), "0.1")
        XCTAssertEqual(math("1000000000000.001 % 0.1"), "0.001")
        XCTAssertEqual(math("0.3 % 0.1"), "0")
        XCTAssertEqual(math("7.5 % 2"), "1.5")
        XCTAssertEqual(math("1e200 % 3e-150"), "1e-150")
    }

    func testBinaryBitUnits() {
        XCTAssertEqual(data("1 Mib to B", Settings(environment: ["size_b_unit": "bits"])), "131,072 B")
        XCTAssertEqual(data("1 Kib to B", Settings(environment: ["size_b_unit": "bits"])), "128 B")
        XCTAssertEqual(data("1 MiB to B"), "1,048,576 B")
        XCTAssertEqual(data("1 Gib to MiB", Settings(environment: ["size_b_unit": "bits"])), "128 MiB")
    }

    func testMixedBitByteCase() {
        XCTAssertEqual(data("1 Mb to kb", Settings(environment: ["size_b_unit": "bits"])), "1,000 kbit")
        XCTAssertEqual(data("1 Gb to mb", Settings(environment: ["size_b_unit": "bits"])), "1,000 Mbit")
        XCTAssertEqual(data("1 mb to kB"), "1,000 kB")
        XCTAssertEqual(data("1 MB to kb"), "1,000 kB")
    }

    func testSICaseMisreads() {
        for q in ["1 MM to m", "1 mM to m", "1 MG to g", "1 Ms to s", "1 pA to Pa"] {
            let t = units(q)
            XCTAssertFalse(t?.hasPrefix("0.001 ") ?? false, "\(q) -> \(String(describing: t))")
            XCTAssertNotEqual(t, "1 Pa", q)
        }
        XCTAssertEqual(units("1 mm to m"), "0.001 m")
        XCTAssertEqual(units("1 km to m"), "1,000 m")
        XCTAssertEqual(units("1 MPa to Pa"), "1,000,000 Pa")
        XCTAssertEqual(units("1 mPa to Pa"), "0.001 Pa")
        XCTAssertEqual(units("1 Mm to m"), "1,000,000 m")
        XCTAssertEqual(units("1 cm to m"), "0.01 m")
    }
}
