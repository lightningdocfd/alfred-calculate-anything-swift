import XCTest
@testable import CalcCore

/// Arguments after "--" are query text, never flags; every Alfred script filter passes the query that way.
final class Round1CLITests: XCTestCase {
    func testDoubleDashEndsFlags() {
        XCTAssertFalse(CLIArguments.isRefresh(["--", "--refresh"]))
        XCTAssertTrue(CLIArguments.flags(["--", "--refresh", "--check"]).isEmpty)
        XCTAssertEqual(CLIArguments.query(["--", "--refresh"]), "--refresh")
        XCTAssertEqual(CLIArguments.query(["--", "10 km"]), "10 km")
        XCTAssertEqual(CLIArguments.query(["--", "calc 10 km"]), "10 km")
        XCTAssertTrue(CLIArguments.isRefresh(["--refresh"]))
    }

    func testScriptFiltersPassQueryAfterDoubleDash() throws {
        let plist = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("info.plist")
        let text = try String(contentsOf: plist, encoding: .utf8)
        let calls = text.components(separatedBy: "./calc ").dropFirst().map { String($0.prefix(3)) }
        XCTAssertFalse(calls.isEmpty)
        for call in calls where !call.hasPrefix("--r") {
            XCTAssertTrue(call.hasPrefix("-- "), "script filter call starts with \(call)")
        }
    }
}
