import XCTest
@testable import CalcCore

/// Unit conversion and unit spellings.
final class UnitsTests: XCTestCase {
    private func itemsDefault(_ q: String) async -> [AlfredItem] {
        let ctx = Context(rates: Rates(), dataDir: URL(fileURLWithPath: NSTemporaryDirectory()))
        return await Engine(tools: DefaultEngine.tools()).run(q, context: ctx).items
    }
    private func runDefault(_ q: String) async -> [String] { await itemsDefault(q).map(\.title) }
    private func itemsEdge(_ q: String) async -> [AlfredItem] {
        let ctx = Context(dataDir: URL(fileURLWithPath: NSTemporaryDirectory()))
        return await Engine(tools: DefaultEngine.tools()).run(q, context: ctx).items
    }
    private func runCompound(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? { blocking(UnitsTool(), q, s) }
    private func runHardened(_ q: String, _ settings: Settings = Settings(), rates: RatesProviding? = nil) async -> [String] {
        let ctx = Context(settings: settings, rates: rates, dataDir: URL(fileURLWithPath: NSTemporaryDirectory()))
        return await Engine(tools: DefaultEngine.tools()).run(q, context: ctx).items.map(\.title)
    }
    private func runHostile(_ q: String) async -> [String] {
        let s = Settings(environment: ["time_zone": "America/New_York"])
        let ctx = Context(settings: s, now: Date(timeIntervalSince1970: 1_795_488_030), dataDir: URL(fileURLWithPath: NSTemporaryDirectory()))
        return await Engine(tools: DefaultEngine.tools(settings: s)).run(q, context: ctx).items.map(\.title)
    }
    private func unitsCased(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? { miscBlockingEvaluate(UnitsTool(), q, s) }
    private func unitsBinary(_ q: String) -> String? { miscBlockingEvaluate(UnitsTool(), q, Settings())?.first?.title }
    private func runEngine(_ q: String, _ s: Settings = Settings()) -> [AlfredItem] {
        final class Box: @unchecked Sendable { var value: [AlfredItem] = [] }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let ctx = Context(settings: s, dataDir: URL(fileURLWithPath: "/tmp"))
        Task.detached { box.value = await Engine(tools: DefaultEngine.tools(settings: s)).run(q, context: ctx).items; done.signal() }
        done.wait()
        return box.value
    }
    private func firstEngine(_ q: String, _ s: Settings = Settings()) -> String? { runEngine(q, s).first?.title }
    private func titlesEngine(_ q: String) -> [String] { runEngine(q).map(\.title) }
    private let fixedNow = Date(timeIntervalSince1970: 1_795_447_845)
    private func itemsWorkflow(_ query: String, _ settings: Settings = Settings(), language: String = "en_EN") async
        -> [AlfredItem] {
        let ctx = Context(settings: settings, strings: Strings.load(language), rates: StubRatesWorkflow(),
                          now: fixedNow, dataDir: URL(fileURLWithPath: NSTemporaryDirectory()))
        return await Engine(tools: DefaultEngine.tools(settings: settings)).run(query, context: ctx).items
    }
    private func titlesWorkflow(_ query: String, _ settings: Settings = Settings()) async -> [String] {
        await itemsWorkflow(query, settings).map(\.title)
    }
    private func unitsCase(_ query: String) -> [AlfredItem]? { miscBlockingEvaluate(UnitsTool(), query, Settings()) }
    private func firstCase(_ query: String) -> String? { unitsCase(query)?.first?.title }
    private func firstPrefixed(_ query: String) -> String? { round2Run(query).first?.title }
    private func titlesPrefixed(_ query: String) -> [String] { round2Run(query).map(\.title) }
    private let ctx = Context(dataDir: URL(fileURLWithPath: NSTemporaryDirectory()))
    private func firstExtra(_ q: String) async -> String? { await UnitsTool().evaluate(q, context: ctx)?.first?.title }
    private func runUnit(_ q: String) async -> [AlfredItem]? { await UnitsTool().evaluate(q, context: ctx) }
    private func titlesUnit(_ q: String) async -> [String]? { await runUnit(q)?.map(\.title) }
    private func firstUnit(_ q: String) async -> String? { await titlesUnit(q)?.first }
    private func data(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? { miscBlockingEvaluate(DataStorageTool(), q, s) }
    private func px(_ q: String, _ s: Settings = Settings()) -> [AlfredItem]? { miscBlockingEvaluate(PxEmRemTool(), q, s) }
    private func assertInvalid(_ items: [AlfredItem]?, _ q: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(items?.count, 1, q, file: file, line: line)
        XCTAssertEqual(items?.first?.valid, false, q, file: file, line: line)
        XCTAssertEqual(items?.first?.title, "Invalid input", q, file: file, line: line)
    }
    private func assertFast(_ q: String, file: StaticString = #filePath, line: UInt = #line) {
        let t = Date()
        _ = unitsCased(q); _ = data(q); _ = px(q)
        XCTAssertLessThan(Date().timeIntervalSince(t), 0.15, String(q.prefix(30)), file: file, line: line)
    }

    func testBareUnitShowsFewCommonConversions() async {
        let km = await runDefault("10 km")
        XCTAssertEqual(km.count, 2)
        XCTAssertTrue(km[0].hasSuffix("mi"), "\(km)")
        let f = await runDefault("100 f")
        XCTAssertEqual(f.first, "37.78 c")
        let cups = await runDefault("5 cups")
        XCTAssertEqual(cups.count, 3)
        let lb = await runDefault("1 lb")
        XCTAssertEqual(lb.count, 2)
        XCTAssertLessThanOrEqual(lb.count, 3)
    }

    func testOunceNamesBothReadings() async {
        let oz = await itemsDefault("8 oz")
        XCTAssertEqual(oz.map(\.subtitle), ["Mass", "Volume"])
    }

    func testSuffixesAndUnlistedUnitsAreLeftAlone() async {
        let tenK = await runDefault("10k"), tenM = await runDefault("5M"), hand = await runDefault("10 hand"), kelvin = await runDefault("10 k")
        XCTAssertEqual(tenK, ["10,000"])
        XCTAssertEqual(tenM, ["5,000,000"])
        XCTAssertEqual(hand, [])
        XCTAssertEqual(kelvin, [])
    }

    func testNewton() async {
        let n = await runDefault("1 newton to lbf")
        XCTAssertEqual(n, ["0.22480894 lbf"])
        let knot = await runDefault("5 kn")
        XCTAssertTrue(knot[0].hasSuffix("kph"), "\(knot)")   // kn stays knots
    }

    func testOutOfRangeGivesOneErrorRow() async {
        for q in ["-500 c", "-273.16 c", "1e308 km"] {
            let r = await itemsEdge(q)
            XCTAssertEqual(r.count, 1, q)
            XCTAssertEqual(r.first?.valid, false, q)
        }
    }

    func testCompoundAmounts() {
        XCTAssertEqual(runCompound("5 ft 3 in to cm")?.first?.title, "160.02 cm")
        XCTAssertEqual(runCompound("5ft 3in to cm")?.first?.title, "160.02 cm")
        XCTAssertEqual(runCompound("5'11\" to cm")?.first?.title, "180.34 cm")
        XCTAssertEqual(runCompound("1h 30m to minutes")?.first?.title, "90 minutes")
        XCTAssertEqual(runCompound("2 min 30 s to s")?.first?.title, "150 seconds")
        XCTAssertEqual(runCompound("1 km 500 m to mi")?.first?.title, "0.93205679 mi")
        XCTAssertEqual(runCompound("2 lb 4 oz to kg")?.first?.title, "1.02058283 kg")
        var comma = Settings(); comma.decimalSeparator = ","; comma.thousandsSeparator = "."
        XCTAssertEqual(runCompound("5,5 ft 3 in to cm", comma)?.first?.title, "175,26 cm")
    }

    func testCompoundWithoutTarget() {
        XCTAssertEqual(UnitsTool.expandCompound("5 ft 3 in", settings: Settings()), "63 in to ft, m")
        XCTAssertEqual(runCompound("5 ft 3 in")?.first?.title, "5.25 ft")
    }

    func testMinutesBeforeSeconds() {
        XCTAssertEqual(UnitsTool.expandCompound("2 m 30 s to s", settings: Settings()), "150 s to s")
        XCTAssertEqual(UnitsTool.expandCompound("2 m 30 cm to cm", settings: Settings()), "230 cm to cm")
    }

    func testCompoundGuards() {
        XCTAssertNil(runCompound("3 in 5 ft to cm"), "ascending units are not a compound amount")
        XCTAssertEqual(runCompound("5 ft 3 in to kg")?.first?.valid, false)
        XCTAssertEqual(runCompound("10 km to mi")?.first?.title, "6.21371192 mi")
    }

    func testFuelEconomy() {
        XCTAssertEqual(runCompound("30 mpg to l/100km")?.first?.title, "7.84 l/100km")
        XCTAssertEqual(runCompound("8 l/100km to mpg")?.first?.title, "29.4 mpg")
        XCTAssertEqual(runCompound("12 km/l to mpg")?.first?.title, "28.23 mpg")
        XCTAssertEqual(runCompound("30 mpg to km/l")?.first?.title, "12.75 km/l")
        XCTAssertEqual(runCompound("35 mpg uk to mpg")?.first?.title, "29.14 mpg")
        XCTAssertEqual(runCompound("0 mpg to l/100km")?.first?.valid, false)
        XCTAssertEqual(runCompound("-5 mpg to km/l")?.first?.valid, false)
    }

    func testTrailingSNoLongerFabricatesUnits() async {
        let r = await runHardened("5 ds to s")
        XCTAssertTrue(r.isEmpty)
        let ok = await runHardened("2 hrs to min")
        XCTAssertEqual(ok, ["120 minutes"])
    }

    func testUnitsStillWinForRealUnits() async {
        let a = await runHostile("10 min to sec")
        XCTAssertEqual(a, ["600 seconds"])
        let b = await runHostile("2 weeks to days")
        XCTAssertEqual(b, ["14 days"])
        let c = await runHostile("5 pm to nm")
        XCTAssertTrue(c.allSatisfy { !$0.contains("PM") }, "got \(c)")
    }

    // 2
    func testCompositeCarryUsesExactRatio() {
        XCTAssertEqual(unitsCased("0.95 kg to kg lb")?.first?.title, "0 kg 2.09 lb")
        XCTAssertEqual(unitsCased("0.95 m to m ft")?.first?.title, "0 m 3.12 ft")
        XCTAssertEqual(unitsCased("1.9999999 m to m cm")?.first?.title, "2 m 0 cm")
    }

    // 3
    func testCompositeOverflowIsInvalid() {
        for q in ["1e308 m to cm mm", "1e308 km to Mm m"] {
            XCTAssertEqual(unitsCased(q)?.count, 1, q)
            XCTAssertEqual(unitsCased(q)?.first?.valid, false, q)
            XCTAssertEqual(unitsCased(q)?.first?.title, "Invalid input", q)
        }
    }

    // 4
    func testSICaseCollisions() {
        let mpa = unitsCased("1 mPA to Pa")
        XCTAssertFalse(mpa?.contains { $0.title.contains("1,000,000") } ?? false, "\(String(describing: mpa))")
        XCTAssertEqual(unitsCased("1 mPa to Pa")?.first?.title, "0.001 Pa")
        XCTAssertEqual(unitsCased("1 MPa to Pa")?.first?.title, "1,000,000 Pa")
        XCTAssertEqual(unitsCased("100 MBps to kbps")?.first?.title, "800,000 kbps")
        XCTAssertEqual(unitsCased("100 Mbps to kbps")?.first?.title, "100,000 kbps")
        XCTAssertEqual(unitsCased("8 kBps to kbps")?.first?.title, "64 kbps")
        XCTAssertEqual(unitsCased("1 B/s to bps")?.first?.title, "8 bps")
        XCTAssertEqual(unitsCased("1 GBps to MBps")?.first?.title, "1,000 MBps")
    }

    // 6
    func testBareSIUnitsShowDefaults() {
        XCTAssertFalse((unitsCased("100 Mm") ?? []).isEmpty)
        XCTAssertFalse((unitsCased("100 mJ") ?? []).isEmpty)
    }

    // 7
    func testCompositeUsesShortTimeLabels() {
        XCTAssertEqual(unitsCased("1 h to min s")?.first?.title, "60 min 0 s")
        XCTAssertEqual(unitsCased("2.5 h to h min")?.first?.title, "2 h 30 min")
    }

    func testSICaseMisreads() {
        for q in ["1 MM to m", "1 mM to m", "1 MG to g", "1 Ms to s", "1 pA to Pa"] {
            let t = unitsBinary(q)
            XCTAssertFalse(t?.hasPrefix("0.001 ") ?? false, "\(q) -> \(String(describing: t))")
            XCTAssertNotEqual(t, "1 Pa", q)
        }
        XCTAssertEqual(unitsBinary("1 mm to m"), "0.001 m")
        XCTAssertEqual(unitsBinary("1 km to m"), "1,000 m")
        XCTAssertEqual(unitsBinary("1 MPa to Pa"), "1,000,000 Pa")
        XCTAssertEqual(unitsBinary("1 mPa to Pa"), "0.001 Pa")
        XCTAssertEqual(unitsBinary("1 Mm to m"), "1,000,000 m")
        XCTAssertEqual(unitsBinary("1 cm to m"), "0.01 m")
    }

    func testSIPrefixCase() {
        XCTAssertEqual(firstEngine("1 mPa to Pa"), "0.001 Pa")
        XCTAssertEqual(firstEngine("1 Mm to m"), "1,000,000 m")
        XCTAssertEqual(firstEngine("1 MPa to kPa"), "1,000 kPa")
        XCTAssertEqual(firstEngine("1 mm to m"), "0.001 m")
        XCTAssertEqual(firstEngine("1 MB to KB"), "1,000 kB")
    }

    func testCalorie() {
        XCTAssertEqual(firstEngine("1 calorie to joules", Settings(environment: ["calorie_unit": "small"])), "4.184 J")
        XCTAssertEqual(firstEngine("1 calorie to cal", Settings(environment: ["calorie_unit": "small"])), "1 cal")
        XCTAssertEqual(firstEngine("1 Cal to J"), "4,184 J")
        XCTAssertEqual(firstEngine("1 kcal to J"), "4,184 J")
        XCTAssertEqual(firstEngine("1 food calorie to J"), "4,184 J")
    }

    func testKilonewtonAndErrorNames() {
        XCTAssertEqual(firstEngine("1000 newton to kn"), "1 kN")
        XCTAssertEqual(firstEngine("10 kn to mph"), "11.50779448 mph")
        let err = firstEngine("1 n to knot") ?? ""
        XCTAssertFalse(err.contains(" n to"), err)
        XCTAssertTrue(err.contains("newton"), err)
    }

    func testCompositeOutput() {
        XCTAssertTrue(titlesEngine("1 m to ft in").contains("3 ft 3.37 in"), "\(titlesEngine("1 m to ft in"))")
        XCTAssertTrue(titlesEngine("10 kg to lb oz").contains("22 lb 0.74 oz"), "\(titlesEngine("10 kg to lb oz"))")
        XCTAssertTrue(titlesEngine("70 kg to st lb").contains("11 st 0.32 lb"), "\(titlesEngine("70 kg to st lb"))")
        XCTAssertTrue(titlesEngine("5 ft to ft in").contains("5 ft 0 in"), "\(titlesEngine("5 ft to ft in"))")
    }

    // 1.5 lakh and crore conversions
    func testLakhCroreUnitConversions() async {
        let lakhToCrore = await titlesWorkflow("10 lakh to crore")
        XCTAssertEqual(lakhToCrore.first?.hasPrefix("0.1"), true, "\(lakhToCrore)")
        let croreToLakh = await titlesWorkflow("1 crore to lakh")
        XCTAssertEqual(croreToLakh.first?.hasPrefix("100"), true, "\(croreToLakh)")
        let lakhToMillion = await titlesWorkflow("5 lakh to million")
        XCTAssertEqual(lakhToMillion.first?.hasPrefix("0.5"), true, "\(lakhToMillion)")
    }

    // 1.6 compound units
    func testCompoundUnitsNoDuplicates() async {
        let result = await titlesWorkflow("1 m 50 cm")
        XCTAssertEqual(result.count, Set(result).count, "\(result)")
        XCTAssertEqual(result.count, 2)
    }

    // 2.7 minor
    func testKelvinDefaultTargets() async {
        let result = await titlesWorkflow("100 kelvin")
        XCTAssertEqual(result.count, 2, "\(result)")
    }

    func testUpperCaseSpellingsConvert() {
        XCTAssertEqual(firstCase("10 KM to MI"), "6.21371192 mi")
        XCTAssertEqual(firstCase("10 CM to IN"), "3.93700787 in")
        XCTAssertEqual(firstCase("5 MM to IN"), "0.19685039 in")
        XCTAssertEqual(firstCase("1 MI to KM"), "1.609344 km")
        XCTAssertEqual(firstCase("1 MG to KG"), "0.000001 kg")
        XCTAssertEqual(firstCase("1 MS to S"), "0.001 seconds")
        XCTAssertEqual(firstCase("10 KM"), "6.21371192 mi")
        XCTAssertEqual(firstCase("10 KM to mi"), "6.21371192 mi")
    }

    func testMixedCasePrefixClashIsAmbiguous() {
        for query in ["1 Ms to s", "1 pA to A", "1 Nm to m", "5 Ms", "1 MM to m", "1 mM to m", "1 MG to g"] {
            let res = unitsCase(query)
            XCTAssertEqual(res?.count, 1, query)
            XCTAssertEqual(res?.first?.valid, false, query)
            XCTAssertTrue(res?.first?.title.hasPrefix("Ambiguous unit") == true, "\(query): \(res?.first?.title ?? "nil")")
        }
        XCTAssertEqual(firstCase("1 Mm to m"), "1,000,000 m")
        XCTAssertEqual(firstCase("1 mPa to Pa"), "0.001 Pa")
        XCTAssertNil(unitsCase("hello world"))
    }

    func testMegaLitreAndSICompound() {
        XCTAssertEqual(firstCase("1 ML to L"), "1,000,000 l")
        XCTAssertEqual(firstCase("1 Ml to l"), "1,000,000 l")
        XCTAssertEqual(firstCase("1 mL to l"), "0.001 l")
        XCTAssertEqual(firstCase("1 ml to l"), "0.001 l")
        XCTAssertEqual(firstCase("1 Gm 1 Mm to m"), "1,001,000,000 m")
    }

    func testNegativeCompound() {
        XCTAssertEqual(firstCase("-5 ft 3 in to cm"), "-160.02 cm")
        XCTAssertEqual(firstCase("5 ft 3 in to cm"), "160.02 cm")
    }

    func testBareMegajouleHasDefaults() {
        XCTAssertNotNil(unitsCase("5 MJ")?.first(where: { $0.valid }))
        XCTAssertNotNil(unitsCase("5 mj")?.first(where: { $0.valid }))
    }

    func testPrefixedWattHourElectronvoltAndBar() {
        XCTAssertEqual(firstPrefixed("1 mWh to Wh"), "0.001 Wh")
        XCTAssertEqual(firstPrefixed("1 meV to eV"), "0.001 eV")
        XCTAssertEqual(firstPrefixed("1 Mbar to bar"), "1,000,000 bar")
        XCTAssertEqual(firstPrefixed("1 keV to eV"), "1,000 eV")
        XCTAssertEqual(firstPrefixed("1 MWh to kWh"), "1,000 kWh")
        XCTAssertEqual(firstPrefixed("1 MeV to eV"), "1,000,000 eV")
        XCTAssertEqual(firstPrefixed("1 mbar to bar"), "0.001 bar")
        XCTAssertEqual(firstPrefixed("1 kWh to Wh"), "1,000 Wh")
    }

    func testWholeAndRemainderRowUsesUnroundedValue() {
        XCTAssertEqual(titlesPrefixed("5 ft 10 in").dropFirst().first, "5 ft, 10 in")
        XCTAssertEqual(titlesPrefixed("1 m to ft").last, "3 ft, 3.37007874 in")
        XCTAssertEqual(titlesPrefixed("100 ft to m").last, "30 m, 48 cm")
        XCTAssertEqual(titlesPrefixed("6 ft to m").count, 2)
    }

    func testMetricHorsepowerSymbol() {
        XCTAssertEqual(firstPrefixed("1 PS to kW"), "0.73549875 kW")
        XCTAssertEqual(firstPrefixed("1 Ps to kW"), "0.73549875 kW")
        XCTAssertTrue(firstPrefixed("1 Ms to s")?.hasPrefix("Ambiguous unit") == true)
    }

    func testSpacedSymbolsAreNotMerged() {
        XCTAssertNil(firstPrefixed("3 m to m m"))
        XCTAssertEqual(firstPrefixed("1 fl oz to ml"), "29.57352956 ml")
        XCTAssertEqual(firstPrefixed("1 sq m to sq ft"), "10.76391042 sqft")
        XCTAssertEqual(firstPrefixed("1 foot pound to j"), "1.35581795 j")
    }

    func testTinyResultsKeepNineDigits() {
        XCTAssertEqual(firstPrefixed("1 ev to j"), "1.602176634e-19 j")
        XCTAssertEqual(firstPrefixed("1.23456789 nm to m"), "1.23456789e-09 m")
    }

    func testCompoundTotalKeepsTinyPrecision() {
        XCTAssertEqual(titlesPrefixed("0.000000000000001 km 0.000000000000001 m to pm").first, "1.001 pm")
    }

    func testSpacedCompoundSymbolsStillResolve() {
        XCTAssertEqual(firstPrefixed("1 ft lb to j"), "1.35581795 j")
        XCTAssertEqual(firstPrefixed("1 kg f to n"), "9.80665 n")
        XCTAssertEqual(firstPrefixed("1 kW h to J"), "3,600,000 J")
        XCTAssertNil(firstPrefixed("3 m to m m"))
        XCTAssertNil(firstPrefixed("3 m to k m"))
    }

    func testDefaultTargetsShowCasedSymbols() {
        XCTAssertEqual(firstPrefixed("2 kWh"), "7.2 MJ")
        XCTAssertEqual(round2Run("7200000 J").map(\.title).last, "7,200 kJ")
        XCTAssertEqual(firstPrefixed("5000000 W"), "5,000 kW")
        XCTAssertEqual(firstPrefixed("1 MJ"), "0.27777778 kWh")
        XCTAssertEqual(firstPrefixed("1 MWh to kWh"), "1,000 kWh")
        XCTAssertEqual(firstPrefixed("1 keV to eV"), "1,000 eV")
        XCTAssertEqual(firstPrefixed("1 mWh to Wh"), "0.001 Wh")
        XCTAssertEqual(firstPrefixed("1 j to j"), "1 j")
    }

    func testKilobar() {
        XCTAssertEqual(firstPrefixed("1 kbar to bar"), "1,000 bar")
        XCTAssertEqual(firstPrefixed("1 mbar to Pa"), "100 Pa")
    }

    func testHugeFeetRemainderIsExact() {
        XCTAssertEqual(titlesPrefixed("1e15 in to ft").last, "83,333,333,333,333 ft, 4 in")
        XCTAssertEqual(titlesPrefixed("1 m to ft").last, "3 ft, 3.37007874 in")
        XCTAssertEqual(titlesPrefixed("100 ft to m").last, "30 m, 48 cm")
        XCTAssertEqual(titlesPrefixed("6 ft to m").count, 2)
        XCTAssertEqual(titlesPrefixed("1e300 in to ft").count, 1)
    }

    func testTemperatureLandmarksHaveNoRoundingNoise() {
        XCTAssertEqual(firstPrefixed("32 f to c"), "0 c")
        XCTAssertEqual(firstPrefixed("32°F to °C"), "0 c")
        XCTAssertEqual(firstPrefixed("32 f"), "0 c")
        XCTAssertEqual(firstPrefixed("0 c to f"), "32 f")
        XCTAssertEqual(firstPrefixed("212 f to c"), "100 c")
        XCTAssertEqual(firstPrefixed("100 c to f"), "212 f")
        XCTAssertEqual(firstPrefixed("-40 f to c"), "-40 c")
        XCTAssertEqual(firstPrefixed("-40 c to f"), "-40 f")
        XCTAssertEqual(firstPrefixed("-273.15 c to k"), "0 k")
        XCTAssertEqual(firstPrefixed("0 k to c"), "-273.15 c")
        XCTAssertEqual(firstPrefixed("0 k to f"), "-459.67 f")
        XCTAssertEqual(firstPrefixed("-459.67 f to k"), "0 k")
        XCTAssertEqual(firstPrefixed("273.15 k to f"), "32 f")
        XCTAssertEqual(firstPrefixed("32 f to k"), "273.15 k")
    }

    func testFahrenheitSweepHasNoTinyNoise() {
        for degrees in -50...400 {
            for query in ["\(degrees) f to c", "\(degrees) c to f", "\(degrees) f to k", "\(degrees) c to k"] {
                guard let shown = miscBlockingEvaluate(UnitsTool(), query, Settings())?.first?.title else { return XCTFail("\(query) has no result") }
                XCTAssertFalse(shown.contains("e-"), "\(query) -> \(shown)")
            }
        }
    }

    func testMixedCaseStopWordsKeepCapitalsFallback() {
        XCTAssertEqual(firstPrefixed("5 MM To IN"), "0.19685039 in")
        XCTAssertEqual(firstPrefixed("5 MM As IN"), "0.19685039 in")
        XCTAssertEqual(firstPrefixed("5 MM In IN"), "0.19685039 in")
        XCTAssertEqual(firstPrefixed("10 KM To MI"), firstPrefixed("10 KM to MI"))
    }

    func testSpacedNewtonMetreIsNotNanometre() {
        XCTAssertNotEqual(firstPrefixed("10 N m to in"), "0.00000039 in")
        XCTAssertNotEqual(firstPrefixed("10 N m to ft lb")?.hasPrefix("Error"), true)
        XCTAssertNil(round2Run("10 N m to in").first(where: \.valid))
        XCTAssertEqual(firstPrefixed("10 N m to ft lb"), "Ambiguous unit N m: check its capitalisation")
    }

    func testByteRateSlashSpellings() {
        XCTAssertEqual(firstPrefixed("5 Mbps to MB/s"), "0.625 MBps")
        XCTAssertEqual(firstPrefixed("100 MB/s to Gbps"), "0.8 Gbps")
        XCTAssertEqual(firstPrefixed("1 GB/s to MB/s"), "1,000 MBps")
        XCTAssertEqual(firstPrefixed("1 TB/s to GB/s"), "1,000 GBps")
        XCTAssertEqual(firstPrefixed("8 kbps to kB/s"), "1 kBps")
    }

    func testKilobarAndMillibarDefaultTargets() {
        XCTAssertEqual(titlesPrefixed("1 kbar").count, 3)
        XCTAssertEqual(titlesPrefixed("2 mbar").count, 3)
        XCTAssertEqual(firstPrefixed("1 kbar"), "14,503.77377302 psi")
    }

    func testSpacedPrefixRunStillNotMerged() {
        XCTAssertNil(firstPrefixed("3 m to m m"))
        XCTAssertNil(firstPrefixed("3 m to k m"))
    }

    func testSpacedNewtonMetreShowsAmbiguousUnit() {
        XCTAssertEqual(firstPrefixed("10 N m"), "Ambiguous unit N m: check its capitalisation")
        XCTAssertEqual(firstPrefixed("10 N m to in"), "Ambiguous unit N m: check its capitalisation")
        XCTAssertEqual(firstPrefixed("10 Nm"), "Ambiguous unit Nm: check its capitalisation")
        XCTAssertEqual(firstPrefixed("1 ft lb to j"), "1.35581795 j")
        XCTAssertEqual(firstPrefixed("1 kW h to J"), "3,600,000 J")
    }

    func testAllCapsByteRates() {
        XCTAssertEqual(firstPrefixed("5 MB/S TO MBPS"), "40 Mbps")
        XCTAssertEqual(firstPrefixed("5 MB/S TO GB/S"), "0.005 GBps")
        XCTAssertEqual(firstPrefixed("5 Mbps to MB/s"), "0.625 MBps")
        XCTAssertEqual(firstPrefixed("5 MB/s to Mbps"), "40 Mbps")
    }

    func testOldAndImperialUnits() async {
        let cases: [(String, String)] = [
            ("1 thou to mm", "0.0254 mm"), ("1 mil to in", "0.001 in"), ("1 chain to m", "20.1168 m"),
            ("3 chains to ft", "198 ft"), ("1 furlong to m", "201.168 m"), ("2 furlongs to yd", "440 yd"),
            ("1 rod to ft", "16.5 ft"), ("1 perch to m", "5.0292 m"), ("1 pole to ft", "16.5 ft"),
            ("1 league to mi", "3 mi"), ("1 fathom to ft", "6 ft"), ("1 cable to m", "185.2 m"),
            ("1 nautical league to nmi", "3 nmi"), ("1 link to in", "7.92 in"), ("1 hand to in", "4 in"),
            ("1 bushel to l", "35.23907017 l"), ("1 peck to l", "8.80976754 l"), ("1 uk peck to l", "9.09218 l"),
            ("1 grain to mg", "64.79891 mg"), ("1 dram to g", "1.7718452 g"), ("1 cwt to lb", "100 lb"),
            ("1 long hundredweight to lb", "112 lb"), ("1 slug to kg", "14.59390294 kg"),
            ("1 stone to lb", "14 lb"), ("1 acre to sqft", "43,560 sqft"), ("1 ton to kg", "907.18474 kg"),
            ("1 troy ounce to g", "31.1034768 g"), ("1 carat to mg", "200 mg"), ("1 gill to ml", "118.29411825 ml"),
            ("1 pinch to tsp", "0.0625 tsp"), ("1 dash to tsp", "0.125 tsp"), ("1 barrel to l", "158.98729493 l"),
        ]
        for (q, want) in cases { let got = await firstExtra(q); XCTAssertEqual(got, want, q) }
    }

    func testTonStaysAndNonUnitsAreNotUnits() async {
        var got = await firstExtra("1 ton to usd"); XCTAssertNil(got)
        got = await firstExtra("1 link to usd"); XCTAssertNil(got)
        got = await firstExtra("1 ton to ukt"); XCTAssertEqual(got, "0.89285714 long ton")
    }

    func testScientificNotationInUnits() async {
        let cases: [(String, String)] = [
            ("3.2e-5 m to mm", "0.032 mm"), ("1.5e3 m to km", "1.5 km"), ("2E-4 km to m", "0.2 m"),
            ("2e3 m to km", "2 km"), ("1e+3 m to km", "1 km"), ("5 ev to mev", "0.000005 mev"),
        ]
        for (q, want) in cases { let got = await firstExtra(q); XCTAssertEqual(got, want, q) }
    }

    func testExponentGuards() async {
        for q in ["1 em to px", "3 eur", "2e to usd", "2 e to usd"] {
            let got = await firstExtra(q); XCTAssertNil(got, q)
        }
        let g1 = ToolSupport.match("(\(ToolSupport.number))(.*)", in: "2e")
        XCTAssertEqual(g1, ["2", "e"])
        let g2 = ToolSupport.match("(\(ToolSupport.number))\\s*([a-z]+)", in: "1 em")
        XCTAssertEqual(g2, ["1", "em"])
        let g3 = ToolSupport.match("(\(ToolSupport.number))\\s*([a-z]+)", in: "2E-4 kb")
        XCTAssertEqual(g3, ["2E-4", "kb"])
        let g4 = ToolSupport.match("(\(ToolSupport.signedNumber))\\s*([a-z]+)", in: "-1.5e3 mb")
        XCTAssertEqual(g4, ["-1.5e3", "mb"])
        var eu = Settings(); eu.decimalSeparator = ","; eu.thousandsSeparator = "."
        XCTAssertEqual(NumberFormat.parse("1.5e3", settings: Settings()), 1500)
        XCTAssertEqual(NumberFormat.parse("1,5e3", settings: eu), 1500)
        XCTAssertEqual(NumberFormat.parse("2E-4", settings: Settings()), 0.0002)
    }

    func testGoldenLengthMassSpeed() async {
        let cases: [(String, String)] = [
            ("10 km to mi", "6.21371192 mi"),
            ("100oz to kg", "2.83495231 kg"),
            ("1 mi to km", "1.609344 km"),
            ("5 ft to m", "1.524 m"),
            ("72 inches to ft", "6 ft"),
            ("96 in to ft", "8 ft"),
            ("12 in to ft", "1 ft"),
            ("1 gal to l", "3.78541178 l"),
            ("1 l to gal", "0.26417205 gal"),
            ("1 uk pint to ml", "568.26125 ml"),
            ("100 kph to mph", "62.13711922 mph"),
            ("0 c to f", "32 f"),
        ]
        for (q, want) in cases { let got = await firstUnit(q); XCTAssertEqual(got, want, q) }
    }

    func testUpstreamBugFixes() async {
        var got = await firstUnit("100 f to c"); XCTAssertEqual(got, "37.78 c")
        got = await firstUnit("30 c to k"); XCTAssertEqual(got, "303.15 k")
        got = await firstUnit("1 uk gallon to l"); XCTAssertEqual(got, "4.54609 l")
        got = await firstUnit("60 mph to kph"); XCTAssertEqual(got, "96.56064 kph")
        let t = await titlesUnit("84 in to ft"); XCTAssertEqual(t, ["7 ft"])
        got = await firstUnit("10 lb to kg"); XCTAssertEqual(got, "4.5359237 kg")
        got = await firstUnit("70 kg to lb"); XCTAssertEqual(got, "154.32358353 lb")
        got = await firstUnit("-40 f to c"); XCTAssertEqual(got, "-40 c")
    }

    func testFractionRow() async {
        let t = await titlesUnit("5 ft to m")
        XCTAssertEqual(t, ["1.524 m", "1 m, 52.4 cm"])
        let t2 = await titlesUnit("5 mi to km")
        XCTAssertEqual(t2, ["8.04672 km"])
    }

    func testTimeUnits() async {
        var got = await firstUnit("10 years to months"); XCTAssertEqual(got, "120 months")
        got = await firstUnit("1 year to sec"); XCTAssertEqual(got, "31,536,000 seconds")
        got = await firstUnit("1hr s"); XCTAssertEqual(got, "3,600 seconds")
        got = await firstUnit("90 min to hours"); XCTAssertEqual(got, "1.5 hours")
        got = await firstUnit("2 days to hours"); XCTAssertEqual(got, "48 hours")
        got = await firstUnit("1 day to min"); XCTAssertEqual(got, "1,440 minutes")
        got = await firstUnit("60 min to hr"); XCTAssertEqual(got, "1 hour")
        XCTAssertFalse((got ?? "").contains("  "))
    }

    func testNewVolumeUnits() async {
        var got = await firstUnit("1 cup to ml"); XCTAssertEqual(got, "236.5882365 ml")
        got = await firstUnit("1 tbsp to ml"); XCTAssertEqual(got, "14.78676478 ml")
        got = await firstUnit("1 tsp to ml"); XCTAssertEqual(got, "4.92892159 ml")
        got = await firstUnit("1 fl oz to ml"); XCTAssertEqual(got, "29.57352956 ml")
        got = await firstUnit("1 uk fl oz to ml"); XCTAssertEqual(got, "28.4130625 ml")
        got = await firstUnit("1 metric cup to ml"); XCTAssertEqual(got, "250 ml")
        got = await firstUnit("1 l to cup"); XCTAssertEqual(got, "4.22675284 cup")
        got = await firstUnit("1 tbsp to tsp"); XCTAssertEqual(got, "3 tsp")
        got = await firstUnit("1 cup to fl oz"); XCTAssertEqual(got, "8 fl oz")
        got = await firstUnit("3 uk gallon to uk pint"); XCTAssertEqual(got, "24 uk pt")
        got = await firstUnit("1 us pint to ml"); XCTAssertEqual(got, "473.176473 ml")
        got = await firstUnit("1 quart to l"); XCTAssertEqual(got, "0.94635295 l")
        got = await firstUnit("2.5 l to metric cup"); XCTAssertEqual(got, "10 metric cup")
    }

    func testOunceAmbiguity() async {
        var got = await firstUnit("1 ml to oz"); XCTAssertEqual(got, "0.03381402 fl oz")
        got = await firstUnit("500 ml to fl oz"); XCTAssertEqual(got, "16.90701135 fl oz")
        got = await firstUnit("1 oz to ml"); XCTAssertEqual(got, "29.57352956 ml")
        got = await firstUnit("1 oz to g"); XCTAssertEqual(got, "28.34952313 g")
        got = await firstUnit("1 lb to oz"); XCTAssertEqual(got, "16 oz")
        got = await firstUnit("100 oz to kg"); XCTAssertEqual(got, "2.83495231 kg")
        got = await firstUnit("2 l to oz"); XCTAssertEqual(got, "67.6280454 fl oz")
    }

    func testAreaUnits() async {
        var got = await firstUnit("10 acres to sqm"); XCTAssertEqual(got, "40,468.564224 sqm")
        got = await firstUnit("1 sqft to sqm"); XCTAssertEqual(got, "0.09290304 sqm")
        got = await firstUnit("1 hectare to acres"); XCTAssertEqual(got, "2.47105381 ac")
        got = await firstUnit("1 acre to sqft"); XCTAssertEqual(got, "43,560 sqft")
        got = await firstUnit("1 sq mi to sqkm"); XCTAssertEqual(got, "2.58998811 sqkm")
        got = await firstUnit("1 square meter to sq in"); XCTAssertEqual(got, "1,550.00310001 sqin")
        got = await firstUnit("144 sqin to sqft"); XCTAssertEqual(got, "1 sqft")
        got = await firstUnit("1 sq yd to sqft"); XCTAssertEqual(got, "9 sqft")
        got = await firstUnit("1 km2 to ha"); XCTAssertEqual(got, "100 ha")
    }

    func testMassSpeedOthers() async {
        var got = await firstUnit("1 stone to kg"); XCTAssertEqual(got, "6.35029318 kg")
        got = await firstUnit("10 kg to st"); XCTAssertEqual(got, "1.57473044 st")
        got = await firstUnit("1 t to kg"); XCTAssertEqual(got, "1,000 kg")
        got = await firstUnit("1 kg to g"); XCTAssertEqual(got, "1,000 g")
        got = await firstUnit("36 kph to mps"); XCTAssertEqual(got, "10 mps")
        got = await firstUnit("1 knot to kph"); XCTAssertEqual(got, "1.852 kph")
        got = await firstUnit("1 nmi to km"); XCTAssertEqual(got, "1.852 km")
        got = await firstUnit("1 atm to psi"); XCTAssertEqual(got, "14.69594878 psi")
        got = await firstUnit("1 bar to kpa"); XCTAssertEqual(got, "100 kpa")
        got = await firstUnit("1 kwh to kj"); XCTAssertEqual(got, "3,600 kj")
        got = await firstUnit("1 hp to kw"); XCTAssertEqual(got, "0.74569987 kw")
        got = await firstUnit("180 deg to rad"); XCTAssertEqual(got, "3.14159265 rad")
    }

    func testQueryForms() async {
        var got = await firstUnit("1 l = gal"); XCTAssertEqual(got, "0.26417205 gal")
        got = await firstUnit("1 l=gal"); XCTAssertEqual(got, "0.26417205 gal")
        got = await firstUnit("1 l in gal"); XCTAssertEqual(got, "0.26417205 gal")
        got = await firstUnit("10 in in cm"); XCTAssertEqual(got, "25.4 cm")
        got = await firstUnit("100f to c"); XCTAssertEqual(got, "37.78 c")
        got = await firstUnit("1 mile per hour to kph"); XCTAssertEqual(got, "1.609344 kph")
        got = await firstUnit("1 Km TO M"); XCTAssertEqual(got, "1,000 m")
        let multi = await runUnit("10 km to mi, ft, yd")
        XCTAssertEqual(multi?.map(\.title).first, "6.21371192 mi")
        XCTAssertEqual(multi?.map(\.title), ["6.21371192 mi", "32,808.39895013 ft", "32,808 ft, 4.78740157 in", "10,936.13298338 yd"])
    }

    func testItemFields() async {
        let items = await runUnit("10 km to mi")
        XCTAssertEqual(items?.count, 1)
        XCTAssertEqual(items?[0].arg, "6.21371192")
        XCTAssertEqual(items?[0].mods?.cmd?.arg, "6.21371192")
        XCTAssertEqual(items?[0].mods?.alt?.arg, "6.21371192 mi")
        XCTAssertEqual(items?[0].valid, true)
        let big = await runUnit("1 year to sec")
        XCTAssertEqual(big?[0].arg, "31,536,000")
        XCTAssertEqual(big?[0].mods?.cmd?.arg, "31536000")
    }

    func testNilForNonUnitQueries() async {
        for q in ["hello", "10 + 5", "usd 100", "100 usd to eur", "km to mi", "10 gb to mb", "20% of 150"] {
            let r = await runUnit(q)
            XCTAssertNil(r, q)
        }
    }

    func testDimensionMismatchError() async {
        let r = await runUnit("10 kg to km")
        XCTAssertEqual(r?.count, 1)
        XCTAssertEqual(r?.first?.title, "Error, you can not convert from kg to km")
        XCTAssertEqual(r?.first?.valid, false)
        let e = await runUnit("1 s to m")
        XCTAssertEqual(e?.first?.valid, false)
    }

    func testSettingsDecimalsAndSeparators() async {
        var s = Settings(); s.decimalSeparator = ","; s.thousandsSeparator = "."
        let c = Context(settings: s, dataDir: ctx.dataDir)
        let r = await UnitsTool().evaluate("1 km to m", context: c)
        XCTAssertEqual(r?.first?.title, "1.000 m")
        let r2 = await UnitsTool().evaluate("1,5 km to m", context: c)
        XCTAssertEqual(r2?.first?.title, "1.500 m")
        var s3 = Settings(); s3.decimals = 3
        let r3 = await UnitsTool().evaluate("100 f to c", context: Context(settings: s3, dataDir: ctx.dataDir))
        XCTAssertEqual(r3?.first?.title, "37.778 c")
    }

    // 2
    func testUnitsTinyRawCopy() {
        for (q, expected) in [("1 pm to ly", 1.0e-12 / 9_460_730_472_580_800), ("1 ev to kj", 1.602176634e-22)] {
            let r = unitsCased(q)?.first
            XCTAssertTrue(r?.title.contains("e-") == true, q)
            let raw = Double(r?.mods?.cmd?.arg ?? "") ?? 0
            XCTAssertEqual(raw / expected, 1, accuracy: 1e-9, q)
        }
    }

    // 3
    func testOverflowIsInvalid() {
        assertInvalid(unitsCased("1e308 km to m"), "1e308 km to m")
        assertInvalid(data("1e300 yb to b"), "1e300 yb to b")
        assertInvalid(px("1e308rem to px"), "1e308rem to px")
        assertInvalid(unitsCased(String(repeating: "9", count: 10_000) + " km to m"), "10k digits units")
        assertInvalid(data(String(repeating: "9", count: 10_000) + " gb to mb"), "10k digits data")
        assertInvalid(px(String(repeating: "9", count: 10_000) + "px to rem"), "10k digits px")
        assertInvalid(unitsCased("1e999 km to m"), "1e999 km to m")
    }

    func testHugeValuesHaveNoFloatNoise() {
        XCTAssertEqual(data("1 yb to b")?.first?.title, "1e+24 B")
        XCTAssertEqual(data("1 yb to b")?.first?.mods?.cmd?.arg, "1e+24")
        XCTAssertEqual(unitsCased("1 light year to km")?.first?.title, "9,460,730,472,580.8 km")
        XCTAssertEqual(unitsCased("1 km to nm")?.first?.title, "1,000,000,000,000 nm")
        XCTAssertEqual(unitsCased("1 ly to mm")?.first?.title, "9.460730473e+18 mm")
    }

    // 4
    func testBelowAbsoluteZero() {
        for q in ["-300 c to k", "-273.15 k to c", "-500 f to c", "-300 c to f"] { assertInvalid(unitsCased(q), q) }
        XCTAssertEqual(unitsCased("-273.15 c to k")?.first?.title, "0 k")
        XCTAssertEqual(unitsCased("0 k to c")?.first?.title, "-273.15 c")
        XCTAssertEqual(unitsCased("-459.67 f to k")?.first?.title, "0 k")
    }

    // 6
    func testLongQueriesAreFast() {
        assertFast("5 " + String(repeating: "km ", count: 2000) + "to mi")
        assertFast("5 km " + String(repeating: "to ", count: 3000) + "mi")
        assertFast(String(repeating: "5\t", count: 5000) + "km to m")
        assertFast("5" + String(repeating: "mb ", count: 3000) + "to gb")
        assertFast("1" + String(repeating: "e", count: 10_000) + " m to km")
        XCTAssertNil(unitsCased("5 " + String(repeating: "km ", count: 2000) + "to mi"))
    }
}
