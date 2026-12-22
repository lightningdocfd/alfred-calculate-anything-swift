import XCTest
@testable import CalcCore

/// Data size conversion.
final class DataStorageTests: XCTestCase {
    private func run(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? {
        miscBlockingEvaluate(DataStorageTool(), q, s)
    }

    func testGoldenCases() {
        let cases: [(String, String, String)] = [
            ("10 gb to mb", "10,000 MB", "10,000"), ("1 tb to gb", "1,000 GB", "1,000"),
            ("1024 kb to mb", "1.024 MB", "1.024"), ("500 mb to gb", "0.5 GB", "0.5"),
            ("1 gib to mib", "1,024 MiB", "1,024"), ("2 pb to tb", "2,000 TB", "2,000"),
        ]
        for (q, title, copy) in cases {
            let items = run(q)
            XCTAssertEqual(items?.count, 1, q)
            XCTAssertEqual(items?.first?.title, title, q)
            XCTAssertEqual(items?.first?.arg, copy, q)
        }
    }

    func testRawAndBinaryAndBits() {
        XCTAssertEqual(run("10 gb to mb")?.first?.mods?.cmd?.arg, "10000")
        XCTAssertEqual(run("1 gb to gib")?.first?.title, "0.93132257 GiB")
        XCTAssertEqual(run("1 kib to b")?.first?.title, "1,024 B")
        XCTAssertEqual(run("8 bit to b")?.first?.title, "1 B")
        XCTAssertEqual(run("2 b to bit")?.first?.title, "16 bit")
        XCTAssertEqual(run("1 b to kb")?.first?.title, "0.001 kB")
        XCTAssertEqual(run("1.5gb in mb")?.first?.title, "1,500 MB")
        XCTAssertEqual(run("1 gigabyte to megas")?.first?.title, "1,000 MB")
        XCTAssertEqual(run("1 GB mib")?.first?.title, "953.67431641 MiB")
    }

    func testCommaDecimal() {
        var s = Settings(); s.decimalSeparator = ","; s.thousandsSeparator = "."
        XCTAssertEqual(run("1,5 gb to mb", s)?.first?.title, "1.500 MB")
    }

    func testNotOurs() {
        for q in ["10 km to mi", "10 gb", "1 gb to xx", "hello", "20% of 150", "16px to rem", "5 mb to"] {
            let items = run(q)
            XCTAssertNil(items, q)
        }
    }
}

/// Data sizes, px/em/rem, number bases and the related settings.
final class SizeAndRadixTests: XCTestCase {
    private func title(_ query: String, _ env: [String: String] = [:]) -> String? {
        round2Run(query, Settings(environment: env)).first?.title
    }
    private func check(_ cases: [(String, String)], line: UInt = #line) {
        for (query, expected) in cases { XCTAssertEqual(title(query), expected, query, line: line) }
    }
    private func dataCased(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? { miscBlockingEvaluate(DataStorageTool(), q, s) }
    private func dataBinary(_ q: String, _ s: Settings = Settings()) -> String? { miscBlockingEvaluate(DataStorageTool(), q, s)?.first?.title }
    private func run(_ q: String, _ s: Settings = Settings()) -> [AlfredItem] {
        final class Box: @unchecked Sendable { var value: [AlfredItem] = [] }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let ctx = Context(settings: s, dataDir: URL(fileURLWithPath: "/tmp"))
        Task.detached { box.value = await Engine(tools: DefaultEngine.tools(settings: s)).run(q, context: ctx).items; done.signal() }
        done.wait()
        return box.value
    }
    private func firstEngine(_ q: String, _ s: Settings = Settings()) -> String? { run(q, s).first?.title }
    private final class Box: @unchecked Sendable { var value: [AlfredItem]? }
    private func eval(_ tool: Tool, _ q: String, lang: String = "en_EN", now: Date = Date(timeIntervalSince1970: 1_795_447_845)) -> [AlfredItem]? {
        let ctx = Context(strings: Strings.load(lang), now: now, dataDir: URL(fileURLWithPath: "/tmp"))
        let box = Box(), done = DispatchSemaphore(value: 0)
        Task.detached { box.value = await tool.evaluate(q, context: ctx); done.signal() }
        done.wait()
        return box.value
    }
    private func radixLocalised(_ q: String, lang: String = "en_EN") -> [AlfredItem]? { eval(RadixTool(), q, lang: lang) }
    private let fixedNow = Date(timeIntervalSince1970: 1_795_447_845)
    private func items(_ query: String, _ settings: Settings = Settings(), language: String = "en_EN") async
        -> [AlfredItem] {
        let ctx = Context(settings: settings, strings: Strings.load(language), rates: StubRatesWorkflow(),
                          now: fixedNow, dataDir: URL(fileURLWithPath: NSTemporaryDirectory()))
        return await Engine(tools: DefaultEngine.tools(settings: settings)).run(query, context: ctx).items
    }
    private func titles(_ tool: Tool, _ query: String) -> [String] {
        miscBlockingEvaluate(tool, query, Settings())?.map(\.title) ?? []
    }
    private func firstRounded(_ query: String) -> String? { round2Run(query).first?.title }
    private let bits = Settings(environment: ["size_b_unit": "bits"])
    private func dataSettings(_ query: String, _ settings: Settings = Settings()) -> String? {
        miscBlockingEvaluate(DataStorageTool(), query, settings)?.first?.title
    }
    private func firstSettings(_ query: String, _ settings: Settings = Settings()) -> String? {
        round2Run(query, settings).first?.title
    }
    private let small = Settings(environment: ["calorie_unit": "small"])
    private func px(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? { miscBlockingEvaluate(PxEmRemTool(), q, s) }
    private func radixVerifiedUnit(_ q: String) -> [AlfredItem]? { miscBlockingEvaluate(RadixTool(), q, Settings()) }

    // MARK: data sizes

    func testExactCaseIecBitSymbolsAreBits() {
        check([
            ("1 Gib to Mib", "1,024 Mibit"), ("1 Gib to MiB", "128 MiB"), ("1 GiB to Mib", "8,192 Mibit"),
            ("8 Kib to B", "1,024 B"), ("8 Tib to TiB", "1 TiB"), ("8 Pib to PiB", "1 PiB"), ("8 Eib to EiB", "1 EiB"),
        ])
        XCTAssertEqual(title("1 Gib to MiB", ["size_b_unit": "bits"]), "128 MiB")
    }

    func testOtherSizeSpellingsStayBytes() {
        check([
            ("1 gib to mib", "1,024 MiB"), ("1 GIB to MIB", "1,024 MiB"), ("1 GiB to MiB", "1,024 MiB"),
            ("1 gb to mb", "1,000 MB"), ("1 Gb to MB", "1,000 MB"), ("8 kb to kB", "8 kB"), ("8 Mb to MB", "8 MB"), ("8 b to B", "8 B"),
        ])
    }

    // 5
    func testBitsVersusBytesByCase() {
        XCTAssertEqual(dataCased("100 Mb to kb", Settings(environment: ["size_b_unit": "bits"]))?.first?.title, "100,000 kbit")
        XCTAssertEqual(dataCased("100 Mb to Kb", Settings(environment: ["size_b_unit": "bits"]))?.first?.mods?.cmd?.arg, "100000")
        XCTAssertEqual(dataCased("1 MB to kB")?.first?.title, "1,000 kB")
        XCTAssertEqual(dataCased("8 Mb to MB", Settings(environment: ["size_b_unit": "bits"]))?.first?.title, "1 MB")
        XCTAssertEqual(dataCased("1 mb to kB")?.first?.title, "1,000 kB")
    }

    func testBinaryBitUnits() {
        XCTAssertEqual(dataBinary("1 Mib to B", Settings(environment: ["size_b_unit": "bits"])), "131,072 B")
        XCTAssertEqual(dataBinary("1 Kib to B", Settings(environment: ["size_b_unit": "bits"])), "128 B")
        XCTAssertEqual(dataBinary("1 MiB to B"), "1,048,576 B")
        XCTAssertEqual(dataBinary("1 Gib to MiB", Settings(environment: ["size_b_unit": "bits"])), "128 MiB")
    }

    func testMixedBitByteCase() {
        XCTAssertEqual(dataBinary("1 Mb to kb", Settings(environment: ["size_b_unit": "bits"])), "1,000 kbit")
        XCTAssertEqual(dataBinary("1 Gb to mb", Settings(environment: ["size_b_unit": "bits"])), "1,000 Mbit")
        XCTAssertEqual(dataBinary("1 mb to kB"), "1,000 kB")
        XCTAssertEqual(dataBinary("1 MB to kb"), "1,000 kB")
    }

    func testDataRates() {
        XCTAssertEqual(firstEngine("1 kbps to mbps"), "0.001 Mbps")
        XCTAssertEqual(firstEngine("8 Mbps to kbps"), "8,000 kbps")
        XCTAssertEqual(firstEngine("1 Gbps to Mbps"), "1,000 Mbps")
        XCTAssertEqual(firstEngine("1 bps to kbps"), "0.001 kbps")
        XCTAssertEqual(firstEngine("1 Tbps to Gbps"), "1,000 Gbps")
    }

    // MARK: scientific notation

    func testRadixScientific() {
        XCTAssertEqual(radixLocalised("1e3 to hex")?.first?.title, "0x3e8")
        XCTAssertEqual(radixLocalised("1.5e3 to dec")?.first?.title, "1500")
        XCTAssertEqual(radixLocalised("2e0 to bin")?.first?.title, "0b10")
        for q in ["1e-1 to hex", "1.5 to hex", "-1e3 to hex", "1e30 to hex", "1e999 to hex"] {
            XCTAssertEqual(radixLocalised(q)?.first?.valid, false, q)
        }
        XCTAssertEqual(radixLocalised("1e3 hex to dec")?.first?.title, "483")
    }

    func testNegativePrefixedRadixIsError() async {
        let result = await items("-0xff to dec")
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.valid, false)
    }

    func testDataStorageRawUsesConfiguredDecimals() async {
        var settings = Settings()
        settings.decimals = 12
        let result = await items("123456.78901 byte to gb", settings)
        let raw = result.first?.mods?.cmd?.arg ?? ""
        XCTAssertFalse(raw.contains("e"), raw)
        XCTAssertGreaterThanOrEqual(raw.count, 14, raw)
    }

    func testNegativeDataSize() {
        XCTAssertEqual(titles(DataStorageTool(), "-5 GB to MB").first, "-5,000 MB")
        XCTAssertEqual(titles(DataStorageTool(), "5 GB to MB").first, "5,000 MB")
    }

    func testBitRateSlashSpellings() {
        XCTAssertEqual(firstRounded("5 Mb/s to MB/s"), "0.625 MBps")
        XCTAssertEqual(firstRounded("5 kb/s to kB/s"), "0.625 kBps")
        XCTAssertEqual(firstRounded("8 Gb/s to GB/s"), "1 GBps")
        XCTAssertEqual(firstRounded("1 Tb/s to Gb/s"), "1,000 Gbps")
        XCTAssertEqual(firstRounded("5 MB/s to Mb/s"), "40 Mbps")
    }

    func testExplicitZeroBaseIsInvalid() {
        XCTAssertEqual(round2Run("1em to px base 0").first?.valid, false)
        XCTAssertEqual(firstRounded("1em to px base 20"), "20px")
    }

    func testNegativeTypedBaseIsInvalid() {
        XCTAssertEqual(round2Run("2rem to px base -1px").first?.valid, false)
        XCTAssertEqual(round2Run("2rem to px base -1").first?.valid, false)
        XCTAssertEqual(firstRounded("2rem to px base 10px"), "20px")
    }

    func testSizeSettingParsing() {
        XCTAssertEqual(Settings().sizeBUnit, .bytes)
        XCTAssertEqual(bits.sizeBUnit, .bits)
        XCTAssertEqual(Settings(environment: ["size_b_unit": " Bits "]).sizeBUnit, .bits)
        XCTAssertEqual(Settings(environment: ["size_b_unit": "bytes"]).sizeBUnit, .bytes)
        XCTAssertEqual(Settings(environment: ["size_b_unit": "nibbles"]).sizeBUnit, .bytes)
        XCTAssertEqual(Settings(environment: ["size_b_unit": ""]).sizeBUnit, .bytes)
    }

    func testBareBIsBytesByDefault() {
        XCTAssertEqual(dataSettings("8 b to B"), "8 B")
        XCTAssertEqual(dataSettings("8 kb to kB"), "8 kB")
        XCTAssertEqual(dataSettings("8 Mb to MB"), "8 MB")
        XCTAssertEqual(dataSettings("1 Gb to mb"), "1,000 MB")
        XCTAssertEqual(dataSettings("1 Mib to B"), "131,072 B")
        XCTAssertEqual(dataSettings("8 mbit to MB"), "1 MB")
        XCTAssertEqual(dataSettings("10 gb to mb"), "10,000 MB")
    }

    func testTrueBitsWhenSelected() {
        XCTAssertEqual(dataSettings("8 b to B", bits), "1 B")
        XCTAssertEqual(dataSettings("8 kb to kB", bits), "1 kB")
        XCTAssertEqual(dataSettings("8 Mb to MB", bits), "1 MB")
        XCTAssertEqual(dataSettings("100 Mb to kb", bits), "100,000 kbit")
        XCTAssertEqual(dataSettings("1 Kb to b", bits), "1,000 bit")
        XCTAssertEqual(dataSettings("1 Mib to B", bits), "131,072 B")
        XCTAssertEqual(dataSettings("1 MB to kB", bits), "1,000 kB")
        XCTAssertEqual(dataSettings("1 KB to B", bits), "1,000 B")
        XCTAssertEqual(dataSettings("1 MiB to KiB", bits), "1,024 KiB")
    }

    func testRatesKeepBitsInBothModes() {
        for settings in [Settings(), bits] {
            XCTAssertEqual(firstSettings("5 Mb/s to MB/s", settings), "0.625 MBps")
            XCTAssertEqual(firstSettings("8 kb/s to kB/s", settings), "1 kBps")
        }
    }

    func testCalorieSettingParsing() {
        XCTAssertEqual(Settings().calorieUnit, .kcal)
        XCTAssertEqual(small.calorieUnit, .small)
        XCTAssertEqual(Settings(environment: ["calorie_unit": "KCAL"]).calorieUnit, .kcal)
        XCTAssertEqual(Settings(environment: ["calorie_unit": "joules"]).calorieUnit, .kcal)
    }

    func testCalorieIsKilocalorieByDefault() {
        XCTAssertEqual(firstSettings("1 calorie to joules"), "4,184 J")
        XCTAssertEqual(firstSettings("1 cal to J"), "4,184 J")
        XCTAssertEqual(firstSettings("2 calories to kJ"), "8.368 kJ")
        XCTAssertEqual(firstSettings("1 Cal to J"), "4,184 J")
        XCTAssertEqual(firstSettings("1 kcal to J"), "4,184 J")
        XCTAssertEqual(firstSettings("1 food calorie to J"), "4,184 J")
        XCTAssertEqual(firstSettings("4184 J to cal"), "1 kcal")
    }

    func testSmallCalorieWhenSelected() {
        XCTAssertEqual(firstSettings("1 calorie to joules", small), "4.184 J")
        XCTAssertEqual(firstSettings("1 cal to J", small), "4.184 J")
        XCTAssertEqual(firstSettings("1 Cal to J", small), "4,184 J")
        XCTAssertEqual(firstSettings("1 kcal to cal", small), "1,000 cal")
        XCTAssertEqual(firstSettings("1 food calorie to J", small), "4,184 J")
    }

    // 1
    func testDataStorageTinyValues() {
        for q in ["1 b to gb", "1 kb to tb", "1 kb to pb"] {
            let r = dataCased(q)?.first
            XCTAssertNotEqual(r?.title.hasPrefix("0 "), true, q)
            XCTAssertTrue(r?.title.contains("e-") == true, q)
            let raw = r?.mods?.cmd?.arg ?? "0"
            XCTAssertNotEqual(Double(raw), 0, q)
        }
        XCTAssertEqual(Double(dataCased("1 b to gb")?.first?.mods?.cmd?.arg ?? ""), 1e-9)
    }

    // 5
    func testBitUnits() {
        XCTAssertEqual(dataCased("1 mbit to kbit")?.first?.title, "1,000 kbit")
        XCTAssertEqual(dataCased("8 gbit to gb")?.first?.title, "1 GB")
        XCTAssertEqual(dataCased("8 kbit to b")?.first?.title, "1,000 B")
        XCTAssertEqual(dataCased("1 tbit to gbit")?.first?.title, "1,000 Gbit")
        XCTAssertEqual(dataCased("1 kibit to bit")?.first?.title, "1,024 bit")
        XCTAssertEqual(dataCased("1 megabit to kilobits")?.first?.title, "1,000 kbit")
    }

    // 7
    func testPxEmRem() {
        XCTAssertEqual(px("-16px to rem")?.map(\.title), ["-1rem"])
        XCTAssertEqual(px("-16px")?.first?.title, "-1em")
        XCTAssertEqual(px("1rem=px")?.map(\.title), ["16px"])
        XCTAssertEqual(px("1rem = px")?.map(\.title), ["16px"])
        XCTAssertEqual(px("1em=pt")?.map(\.title), ["12pt"])
        var s = Settings(); s.basePixels = 0
        XCTAssertEqual(px("2rem to px", s)?.map(\.title), ["32px"])
        s.basePixels = -4
        XCTAssertEqual(px("2rem to px", s)?.map(\.title), ["32px"])
        XCTAssertEqual(px("2rem to px base 0px")?.map(\.title), ["Invalid input"])
        var c = Settings(); c.decimalSeparator = ","; c.thousandsSeparator = "."
        XCTAssertEqual(px("1px to rem", c)?.map(\.title), ["0,0625rem"])
        XCTAssertEqual(px("1px to rem", c)?.first?.mods?.cmd?.arg, "0.0625")
        var d = Settings(); d.decimals = 10
        XCTAssertEqual(px("1px to rem base 3px", d)?.map(\.title), ["0.3333333333rem"])
        let r = px("16px to rem")?.first
        XCTAssertEqual(r?.mods?.alt?.arg, "1rem")
        XCTAssertEqual(r?.mods?.cmd?.arg, "1")
    }

    // 8
    func testRadixUnderscoreAndPlus() {
        XCTAssertEqual(radixVerifiedUnit("1_000 to hex")?.first?.title, "0x3e8")
        XCTAssertEqual(radixVerifiedUnit("+255 to hex")?.first?.title, "0xff")
        XCTAssertEqual(radixVerifiedUnit("0xff_ff to dec")?.first?.title, "65535")
        XCTAssertEqual(radixVerifiedUnit("1111_0000 bin to hex")?.first?.title, "0xf0")
        XCTAssertEqual(radixVerifiedUnit("+0xff to dec")?.first?.title, "255")
        for q in ["1__0 to hex", "1_ to hex", "0x_ff to dec"] {
            XCTAssertEqual(radixVerifiedUnit(q)?.first?.valid, false, q)
        }
        XCTAssertNil(radixVerifiedUnit("ff to dec"))
        XCTAssertNil(radixVerifiedUnit("_ to hex"))
        XCTAssertEqual(radixVerifiedUnit("-5 to hex")?.first?.valid, false)
    }
}

/// px, em and rem conversion.
final class PxEmRemTests: XCTestCase {
    private func run(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? {
        miscBlockingEvaluate(PxEmRemTool(), q, s)
    }

    func testGoldenCases() {
        let cases = [("16px to rem", "1rem"), ("1.5rem to px", "24px"), ("24px to em", "1.5em"),
                     ("2em to px", "32px"), ("16px to pt", "12pt")]
        for (q, expected) in cases {
            let items = run(q)
            XCTAssertEqual(items?.map(\.title), [expected], q)
            XCTAssertEqual(items?.first?.arg, expected, q)
        }
    }

    func testNoTargetListsOthers() {
        XCTAssertEqual(run("16px")?.map(\.title), ["1em", "1rem", "12pt"])
        XCTAssertEqual(run("2rem")?.map(\.title), ["32px", "2em", "24pt"])
    }

    func testBase() {
        XCTAssertEqual(run("18px to em base 20px")?.map(\.title), ["0.9em"])
        XCTAssertEqual(run("2rem to px base 18px")?.map(\.title), ["36px"])
        XCTAssertEqual(run("18px base 20px")?.map(\.title), ["0.9em", "0.9rem", "13.5pt"])
        var s = Settings(); s.basePixels = 10
        XCTAssertEqual(run("20px to rem", s)?.map(\.title), ["2rem"])
        XCTAssertEqual(run("12pt to px")?.map(\.title), ["16px"])
        XCTAssertEqual(run("1px to rem")?.map(\.title), ["0.0625rem"])
    }

    func testNotOurs() {
        for q in ["10 km to mi", "16 to rem", "16px to mb", "base 20px", "px", "10 gb to mb"] {
            let items = run(q)
            XCTAssertNil(items, q)
        }
    }
}

/// Number base conversion.
final class RadixTests: XCTestCase {
    private func run(_ q: String) -> [AlfredItem]? { miscBlockingEvaluate(RadixTool(), q, Settings()) }

    func testConversions() {
        let cases: [(String, String, String)] = [
            ("255 to hex", "0xff", "ff"), ("255 in binary", "0b11111111", "11111111"),
            ("255 to octal", "0o377", "377"), ("0xff to dec", "255", "255"),
            ("ff hex to decimal", "255", "255"), ("0b1010 to decimal", "10", "10"),
            ("0o17 to dec", "15", "15"), ("hex ff to bin", "0b11111111", "11111111"),
            ("1010 binary to hex", "0xa", "a"), ("0 to hex", "0x0", "0"),
            ("18446744073709551615 to hex", "0xffffffffffffffff", "ffffffffffffffff"),
            ("0XFF TO DEC", "255", "255"), ("255 as hex", "0xff", "ff"),
        ]
        for (q, title, arg) in cases {
            let items = run(q)
            XCTAssertEqual(items?.count, 1, q)
            XCTAssertEqual(items?.first?.title, title, q)
            XCTAssertEqual(items?.first?.arg, arg, q)
            XCTAssertEqual(items?.first?.valid, true, q)
        }
        XCTAssertEqual(run("255 to hex")?.first?.mods?.cmd?.arg, "0xff")
    }

    func testRejections() {
        for q in ["-5 to hex", "1.5 to hex", "18446744073709551616 to hex", "2 binary to dec", "0xfg to dec", "0b102 to dec"] {
            let items = run(q)
            XCTAssertEqual(items?.count, 1, q)
            XCTAssertEqual(items?.first?.valid, false, q)
        }
    }

    func testNotOurs() {
        for q in ["ff", "ff to hex", "#ff8800", "255", "1 bin to usd", "10 gb to mb", "10 to usd", "5 + 5", "hex", "to hex",
                  "10 km to hex", "ff hex", "255 to blue", "hello to hex"] {
            XCTAssertNil(run(q), q)
        }
    }
}
