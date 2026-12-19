import XCTest
@testable import CalcCore

/// Unit-case handling, ambiguous symbols, SI compounds and signed compound amounts.
final class Round1UnitsTests: XCTestCase {
    private func units(_ query: String) -> [AlfredItem]? { miscBlockingEvaluate(UnitsTool(), query, Settings()) }
    private func first(_ query: String) -> String? { units(query)?.first?.title }

    func testUpperCaseSpellingsConvert() {
        XCTAssertEqual(first("10 KM to MI"), "6.21371192 mi")
        XCTAssertEqual(first("10 CM to IN"), "3.93700787 in")
        XCTAssertEqual(first("5 MM to IN"), "0.19685039 in")
        XCTAssertEqual(first("1 MI to KM"), "1.609344 km")
        XCTAssertEqual(first("1 MG to KG"), "0.000001 kg")
        XCTAssertEqual(first("1 MS to S"), "0.001 seconds")
        XCTAssertEqual(first("10 KM"), "6.21371192 mi")
        XCTAssertEqual(first("10 KM to mi"), "6.21371192 mi")
    }

    func testMixedCasePrefixClashIsAmbiguous() {
        for query in ["1 Ms to s", "1 pA to A", "1 Nm to m", "5 Ms", "1 MM to m", "1 mM to m", "1 MG to g"] {
            let res = units(query)
            XCTAssertEqual(res?.count, 1, query)
            XCTAssertEqual(res?.first?.valid, false, query)
            XCTAssertTrue(res?.first?.title.hasPrefix("Ambiguous unit") == true, "\(query): \(res?.first?.title ?? "nil")")
        }
        XCTAssertEqual(first("1 Mm to m"), "1,000,000 m")
        XCTAssertEqual(first("1 mPa to Pa"), "0.001 Pa")
        XCTAssertNil(units("hello world"))
    }

    func testMegaLitreAndSICompound() {
        XCTAssertEqual(first("1 ML to L"), "1,000,000 l")
        XCTAssertEqual(first("1 Ml to l"), "1,000,000 l")
        XCTAssertEqual(first("1 mL to l"), "0.001 l")
        XCTAssertEqual(first("1 ml to l"), "0.001 l")
        XCTAssertEqual(first("1 Gm 1 Mm to m"), "1,001,000,000 m")
    }

    func testNegativeCompound() {
        XCTAssertEqual(first("-5 ft 3 in to cm"), "-160.02 cm")
        XCTAssertEqual(first("5 ft 3 in to cm"), "160.02 cm")
    }

    func testBareMegajouleHasDefaults() {
        XCTAssertNotNil(units("5 MJ")?.first(where: { $0.valid }))
        XCTAssertNotNil(units("5 mj")?.first(where: { $0.valid }))
    }
}
