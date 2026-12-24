import XCTest
@testable import CalcCore

/// Dispatch order, CLI arguments, settings, output shape and input limits.
final class EngineTests: XCTestCase {
    private func runHardened(_ q: String, _ settings: Settings = Settings(), rates: RatesProviding? = nil) async -> [String] {
        let ctx = Context(settings: settings, rates: rates, dataDir: URL(fileURLWithPath: NSTemporaryDirectory()))
        return await Engine(tools: DefaultEngine.tools()).run(q, context: ctx).items.map(\.title)
    }
    private func runEngine(_ q: String, _ s: Settings = Settings()) -> [AlfredItem] {
        final class Box: @unchecked Sendable { var value: [AlfredItem] = [] }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let ctx = Context(settings: s, dataDir: URL(fileURLWithPath: "/tmp"))
        Task.detached { box.value = await Engine(tools: DefaultEngine.tools(settings: s)).run(q, context: ctx).items; done.signal() }
        done.wait()
        return box.value
    }
    private func item(_ query: String) -> AlfredItem? { round2Run(query).first }
    private func first(_ query: String) -> String? { round2Run(query).first?.title }

    func testNumberDisplay() {
        let s = Settings()
        XCTAssertEqual(NumberFormat.display(31536000, settings: s), "31,536,000")
        XCTAssertEqual(NumberFormat.display(1.5, settings: s), "1.5")
        XCTAssertEqual(NumberFormat.display(-1234.567, settings: s), "-1,234.57")
        var eu = Settings(); eu.decimalSeparator = ","; eu.thousandsSeparator = "."
        XCTAssertEqual(NumberFormat.display(1234.56, settings: eu), "1.234,56")
        XCTAssertEqual(NumberFormat.parse("1.234,56", settings: eu), 1234.56)
    }

    func testEngineFirstNonNilWins() async {
        struct No: Tool { let name = "no"; func evaluate(_ q: String, context: Context) async -> [AlfredItem]? { nil } }
        struct Yes: Tool { let name = "yes"; func evaluate(_ q: String, context: Context) async -> [AlfredItem]? { [AlfredItem(title: q)] } }
        let ctx = Context(dataDir: URL(fileURLWithPath: NSTemporaryDirectory()))
        let out = await Engine(tools: [No(), Yes()]).run("  hi ", context: ctx)
        XCTAssertEqual(out.items.map(\.title), ["hi"])
        let empty = await Engine(tools: [Yes()]).run("   ", context: ctx)
        XCTAssertTrue(empty.items.isEmpty)
    }

    func testAlfredJSONShape() throws {
        let item = AlfredItem.value(title: "6.21 mi", copy: "6.21", raw: "6.21", withUnit: "6.21 mi")
        let data = AlfredOutput(items: [item]).json().data(using: .utf8)!
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let first = try XCTUnwrap((obj["items"] as? [[String: Any]])?.first)
        XCTAssertEqual(first["title"] as? String, "6.21 mi")
        XCTAssertNotNil((first["mods"] as? [String: Any])?["cmd"])
    }

    func testLongInputIsRejectedFast() {
        let long = String(repeating: "1", count: 20_000)
        XCTAssertNil(titlesFinance(InterestTool(), long))
        XCTAssertNil(titlesFinance(DiscountTool(), long))
    }

    func testMathDepthCapDoesNotCrash() async {
        // XCTest's throw hook demangles on first use, which needs more stack than a cooperative thread has at depth 100
        func onLargeStack(_ query: String) -> [AlfredItem]? {
            final class Box: @unchecked Sendable { var value: [AlfredItem]? }
            let box = Box(), done = DispatchSemaphore(value: 0)
            let ctx = Context(dataDir: URL(fileURLWithPath: NSTemporaryDirectory()))
            let thread = Thread { box.value = MathTool().result(for: query, context: ctx); done.signal() }
            thread.stackSize = 16 << 20
            thread.start()
            done.wait()
            return box.value
        }
        let deep = String(repeating: "(", count: 400) + "1" + String(repeating: ")", count: 400) + "+1"
        XCTAssertNil(onLargeStack(deep))
        XCTAssertNil(onLargeStack(String(repeating: "-", count: 5000) + "1"))
        XCTAssertNil(onLargeStack(Array(repeating: "2", count: 2000).joined(separator: "^")))
        let ok = await runHardened(String(repeating: "(", count: 50) + "1" + String(repeating: ")", count: 50) + "+1")
        XCTAssertEqual(ok, ["2"])
    }

    func testUpstreamVariableNamesStillRead() {
        let s = Settings(environment: ["vat_value": "20", "pixels_base": "10"])
        XCTAssertEqual(s.vatPercentage, 20)
        XCTAssertEqual(s.basePixels, 10)
    }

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

    func testFullwidthHexDoesNotTrap() {
        _ = runEngine("#ＦＦ００００"); _ = runEngine("ＦＦ００００"); _ = runEngine("#ff0000")
        XCTAssertNotNil(ColorMath.parse("#ff0000", allowBareHex: false))
        XCTAssertNil(ColorMath.parse("#ＦＦ００００", allowBareHex: false))
    }

    func testUnitGuardKeepsLettersQuotesDollarAndNonASCII() {
        for q in ["10 km", "10 KM", "5'", "5\"", "$5", "5 €", "45°"] { XCTAssertTrue(q.mayNameUnit, q) }
        for q in ["", "12*(3+4)", "1,234.5 + 2", "50%", "2^8 = 256"] { XCTAssertFalse(q.mayNameUnit, q) }
    }

    func testMultiplierGuardKeepsEverySpelling() {
        for q in ["5 lakh", "5 LAKHS", "5lac", "2 Lacs usd", "1.5 crore", "3 CRORES", "5 la\u{212A}h"] { XCTAssertTrue(q.mayNameIndianMultiplier, q) }
        for q in ["", "la", "12*(3+4)", "10 km to mi"] { XCTAssertFalse(q.mayNameIndianMultiplier, q) }
    }

    func testDispatchOrder() {
        let tools = DefaultEngine.tools()
        let ctx = Context(dataDir: URL(fileURLWithPath: "/tmp"))
        func first(_ q: String) -> String? {
            final class Box: @unchecked Sendable { var v: String? }
            let b = Box(), done = DispatchSemaphore(value: 0)
            Task.detached {
                // swiftlint:disable:next for_where - a where clause cannot await
                for t in tools { if await t.evaluate(q, context: ctx) != nil { b.v = t.name; break } }
                done.signal()
            }
            done.wait()
            return b.v
        }
        XCTAssertEqual(first("255 to hex"), "radix")
        XCTAssertEqual(first("0xff to dec"), "radix")
        XCTAssertNotEqual(first("10 gb to mb"), "radix")
        XCTAssertNotEqual(first("1 bin to usd"), "radix")
        XCTAssertNotEqual(first("#ff8800"), "radix")
        XCTAssertNotEqual(first("10 km to m"), "radix")
        XCTAssertNotEqual(first("100 usd to eur"), "radix")
        XCTAssertNotEqual(first("5 + 5"), "radix")
    }

    func testSettingsTrimmedAndBounded() {
        let s = Settings(environment: ["decimals": " 3", "base_pixels": " 8", "number_grouping": " indian", "language": "es_ES "])
        XCTAssertEqual(s.decimals, 3); XCTAssertEqual(s.basePixels, 8)
        XCTAssertEqual(s.numberGrouping, .indian); XCTAssertEqual(s.language, "es_ES")
        XCTAssertEqual(Settings(environment: ["base_pixels": "0"]).basePixels, 16)
        XCTAssertEqual(Settings(environment: ["base_pixels": "1e9"]).basePixels, 16)
        XCTAssertEqual(Settings(environment: ["base_pixels": "1e-9"]).basePixels, 16)
        XCTAssertEqual(Settings(environment: ["pixels_base": "10"]).basePixels, 10)
        XCTAssertEqual(Settings(environment: ["vat_value": "20"]).vatPercentage, 20)
        XCTAssertEqual(Settings(environment: ["time_zone": "UTC"]).timezone, "UTC")
    }

    // 1.2 localized date format default
    func testPlistTimeFormatDefaultIsEmpty() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("info.plist"), encoding: .utf8)
        let marker = try XCTUnwrap(text.range(of: "<string>time_format</string>"))
        let before = String(text[..<marker.lowerBound])
        let configStart = try XCTUnwrap(before.range(of: "<key>config</key>", options: .backwards))
        let block = String(before[configStart.lowerBound...])
        XCTAssertTrue(block.contains("<key>default</key>\n\t\t\t\t<string></string>"),
                      "time_format default must be empty so the language pack long format applies")
    }

    func testSettingsValidatesAndAcceptsCommaDecimals() {
        let bad = Settings(environment: ["currency_cache_hours": "inf"])
        XCTAssertEqual(bad.fiatCacheHours, 6)
        let negative = Settings(environment: ["currency_cache_hours": "-3"])
        XCTAssertEqual(negative.fiatCacheHours, 6)
        let comma = Settings(environment: ["vat_percentage": "21,5", "currency_cache_hours": "1,5",
                                           "crypto_cache_minutes": "2"])
        XCTAssertEqual(comma.vatPercentage, 21.5)
        XCTAssertEqual(comma.fiatCacheHours, 1.5)
        XCTAssertEqual(comma.cryptoCacheMinutes, 2)
    }

    func testPlistOptionalArgumentsAndMinusGuard() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("info.plist"), encoding: .utf8)
        for word in ["vat", "time"] {
            let key = try XCTUnwrap(text.range(of: "<string>\(word)</string>"))
            let head = String(text[..<key.lowerBound])
            let type = try XCTUnwrap(head.range(of: "<key>argumenttype</key>", options: .backwards))
            XCTAssertTrue(head[type.upperBound...].contains("<integer>1</integer>"), word)
        }
    }

    /// Runs every script filter in /bin/bash with a stub `calc` that echoes the query it was given.
    func testScriptFiltersRunInBash() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("info.plist"))
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        let objects = try XCTUnwrap(plist["objects"] as? [[String: Any]])
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let stub = dir.appendingPathComponent("calc")
        try "#!/bin/sh\nprintf '%s' \"$2\"\n".write(to: stub, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stub.path)

        var ran: [String: String] = [:]
        for object in objects where (object["type"] as? String)?.hasSuffix("scriptfilter") == true {
            let config = try XCTUnwrap(object["config"] as? [String: Any])
            let script = try XCTUnwrap(config["script"] as? String)
            let keyword = config["keyword"] as? String ?? ""
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = ["-c", script, "bash", "2+3"]
            process.currentDirectoryURL = dir
            process.standardOutput = pipe
            try process.run()
            let output = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            XCTAssertEqual(process.terminationStatus, 0, "\(keyword): \(script)")
            ran[keyword] = String(data: output, encoding: .utf8)
        }
        XCTAssertGreaterThan(ran.count, 40)
        XCTAssertEqual(ran["-"], "-2+3")
        XCTAssertEqual(ran["."], "0.2+3")
    }

    func testDepthCapHoldsOnCooperativeThread() {
        func nested(_ count: Int, _ open: String = "(", _ inner: String = "1+2") -> String {
            String(repeating: open, count: count) + inner + String(repeating: ")", count: count)
        }
        XCTAssertEqual(item(nested(62))?.title, "3")
        XCTAssertTrue(round2Run(nested(63)).isEmpty)
        XCTAssertTrue(round2Run(nested(95)).isEmpty)
        XCTAssertEqual(item(nested(62, "abs(", "4"))?.title, "4")
        XCTAssertEqual(item(nested(31, "-(", "1+2"))?.title, "-3")
        XCTAssertEqual(item(nested(62, "1*(", "2"))?.title, "2")
        XCTAssertTrue(round2Run(nested(95, "sqrt(", "4")).isEmpty)
        XCTAssertTrue(round2Run(nested(95, "2^(", "1")).isEmpty)
    }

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

    func testNonBreakingSpacesReadAsSpaces() {
        for space in ["\u{00A0}", "\u{202F}", "\u{2009}"] {
            let code = String(space.unicodeScalars.first?.value ?? 0, radix: 16)
            XCTAssertEqual(first("5 km\(space)to mi"), "3.10685596 mi", "U+\(code)")
            XCTAssertEqual(first("5\(space)km to mi"), "3.10685596 mi")
        }
    }

    func testInvisibleCharactersAndEnDash() {
        XCTAssertEqual(first("2\u{200B}+1"), "3")
        XCTAssertEqual(first("\u{FEFF}2+1"), "3")
        XCTAssertEqual(first("2+1\u{200E}"), "3")
        XCTAssertEqual(first("2 \u{2013} 1"), "1")
        XCTAssertEqual(first("\u{200B}"), nil)
    }

    func testLongQueriesAreFast() {
        for n in [300, 1200] {
            let q = String(repeating: "10 is what % of ", count: n)
            for tool in DefaultEngine.tools() where ["math", "percentage", "vat"].contains(tool.name) {
                let t0 = Date()
                _ = miscBlockingEvaluate(tool, q, Settings())
                XCTAssertLessThan(Date().timeIntervalSince(t0), 0.05, "\(tool.name) \(n)")
            }
        }
    }
}
