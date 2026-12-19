import XCTest
@testable import CalcCore

final class MathFixMainTests: XCTestCase {
    func testQueryPrefixAndFlags() {
        XCTAssertEqual(CLIArguments.flags(["--refresh", "--check"]), CLIArguments.flags(["--check", "--refresh"]))
        XCTAssertTrue(CLIArguments.isRefresh(["--check", "--refresh"]))
        XCTAssertTrue(CLIArguments.isRefresh(["--refresh"]))
        XCTAssertFalse(CLIArguments.isRefresh(["--check"]))
        XCTAssertFalse(CLIArguments.isRefresh(["10", "km"]))
        XCTAssertEqual(CLIArguments.query(["calc", "10", "km", "to", "mi"]), "10 km to mi")
        XCTAssertEqual(CLIArguments.query(["calc 10 km"]), "10 km")
        XCTAssertEqual(CLIArguments.query(["10 km"]), "10 km")
        XCTAssertEqual(CLIArguments.query(["calculate", "5"]), "calculate 5")
    }
}
