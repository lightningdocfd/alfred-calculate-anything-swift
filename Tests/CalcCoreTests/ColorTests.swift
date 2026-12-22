import XCTest
@testable import CalcCore

/// Colour parsing and conversion.
final class ColorTests: XCTestCase {
    private typealias C = ColorMath.RGBA
    private func sampleColours() -> [C] {
        var out: [C] = []
        // Every dark colour (where the 2-decimal xyz output was too coarse) plus a coarse lattice and a seeded pseudo-random walk.
        for r in 0..<16 { for g in 0..<16 { for b in 0..<16 { out.append(C(r: r, g: g, b: b)) } } }
        for r in stride(from: 0, through: 255, by: 15) { for g in stride(from: 0, through: 255, by: 15) {
            for b in stride(from: 0, through: 255, by: 15) { out.append(C(r: r, g: g, b: b)) } } }
        var s: UInt64 = 12345
        for _ in 0..<6000 {
            s = s &* 6364136223846793005 &+ 1442695040888963407
            let v = Int(s >> 40)
            out.append(C(r: v & 255, g: (v >> 8) & 255, b: (v >> 16) & 255))
        }
        return out
    }
    private func runColor(_ q: String) -> [AlfredItem]? { miscBlockingEvaluate(ColorTool(), q, Settings()) }
    private func oneColor(_ q: String) -> String? { runColor(q)?.first?.title }
    private func runColorLocalised(_ q: String, lang: String = "en_EN") -> [AlfredItem]? {
        var s = Settings(); s.language = lang
        let ctx = Context(settings: s, strings: Strings.load(lang), dataDir: FileManager.default.temporaryDirectory)
        final class Box: @unchecked Sendable { var v: [AlfredItem]? }
        let box = Box(), sem = DispatchSemaphore(value: 0)
        Task { box.v = await ColorTool().evaluate(q, context: ctx); sem.signal() }
        sem.wait()
        return box.v
    }
    private func oneColorLocalised(_ q: String) -> String? { runColorLocalised(q)?.first?.title }
    private func runHostile(_ q: String) async -> [String] {
        let s = Settings(environment: ["time_zone": "America/New_York"])
        let ctx = Context(settings: s, now: Date(timeIntervalSince1970: 1_795_488_030), dataDir: URL(fileURLWithPath: NSTemporaryDirectory()))
        return await Engine(tools: DefaultEngine.tools(settings: s)).run(q, context: ctx).items.map(\.title)
    }
    private let fixedNow = Date(timeIntervalSince1970: 1_795_447_845)
    private func items(_ query: String, _ settings: Settings = Settings(), language: String = "en_EN") async
        -> [AlfredItem] {
        let ctx = Context(settings: settings, strings: Strings.load(language), rates: StubRatesWorkflow(),
                          now: fixedNow, dataDir: URL(fileURLWithPath: NSTemporaryDirectory()))
        return await Engine(tools: DefaultEngine.tools(settings: settings)).run(query, context: ctx).items
    }
    private func titlesWorkflow(_ query: String, _ settings: Settings = Settings()) async -> [String] {
        await items(query, settings).map(\.title)
    }
    private func titlesExtreme(_ tool: Tool, _ query: String) -> [String] {
        miscBlockingEvaluate(tool, query, Settings())?.map(\.title) ?? []
    }

    func testXYZRoundTripsExactly() {
        var bad: [String] = []
        for c in sampleColours() {
            let s = ColorMath.format(c, "xyz")
            guard let back = ColorMath.parse(s, allowBareHex: false), back.r == c.r, back.g == c.g, back.b == c.b else {
                bad.append("\(c) -> \(s)"); continue
            }
        }
        XCTAssertTrue(bad.isEmpty, "\(bad.count) failed, e.g. \(bad.prefix(3))")
    }

    func testXYZReferenceStaysShort() {
        XCTAssertEqual(ColorMath.format(C(r: 255, g: 255, b: 255), "xyz"), "color(xyz 0.9505 1 1.0888)")
    }

    func testAlphaSurvivesEverySpace() {
        let c = C(r: 255, g: 0, b: 0, a: 0.5)
        for space in ["hsv", "hwb", "cmyk", "lab", "lch", "xyz", "hsl", "rgb", "hex"] {
            let s = ColorMath.format(c, space)
            let back = ColorMath.parse(s, allowBareHex: false)
            XCTAssertEqual(back?.a ?? -1, 0.5, accuracy: 0.005, "\(space): \(s)")
            XCTAssertEqual(back?.r, 255, s); XCTAssertEqual(back?.g, 0, s); XCTAssertEqual(back?.b, 0, s)
        }
        XCTAssertEqual(ColorMath.format(c, "hsv"), "hsva(0, 100%, 100%, 0.5)")
        XCTAssertEqual(ColorMath.format(c, "hwb"), "hwb(0, 0%, 0%, 0.5)")
        XCTAssertEqual(ColorMath.format(c, "cmyk"), "cmyk(0%, 100%, 100%, 0%, 0.5)")
        XCTAssertEqual(ColorMath.format(c, "lab"), "lab(53.24% 80.09 67.2 / 0.5)")
    }

    func testOpaqueOutputHasNoAlpha() {
        let c = C(r: 255, g: 0, b: 0)
        for space in ["hsv", "hwb", "cmyk", "lab", "lch", "xyz"] {
            XCTAssertFalse(ColorMath.format(c, space).contains("/"), space)
        }
        XCTAssertEqual(ColorMath.format(c, "hsv"), "hsv(0, 100%, 100%)")
    }

    func testAlphaParsedFromEveryFunction() {
        for q in ["hsva(0, 100%, 100%, 0.5)", "hwb(0 0% 0% / 0.5)", "cmyk(0%, 100%, 100%, 0%, 0.5)",
                  "lab(53.24% 80.09 67.2 / 0.5)", "lch(53.24% 104.55 40 / 0.5)", "color(xyz 41.24 21.27 1.93 / 0.5)"] {
            XCTAssertEqual(ColorMath.parse(q, allowBareHex: false)?.a ?? -1, 0.5, accuracy: 0.001, q)
        }
    }

    func testToolCarriesAlpha() {
        let items = miscBlockingEvaluate(ColorTool(), "#ff000080 to hsv", Settings())
        XCTAssertEqual(items?.first?.title, "hsva(0, 100%, 100%, 0.5)")
        let xyz = miscBlockingEvaluate(ColorTool(), "#ff000080 to xyz", Settings())
        XCTAssertTrue(xyz?.first?.title.hasSuffix("/ 0.5)") ?? false)
    }

    func testGoldenRow() {
        let items = runColor("#00ff00 rgb")
        XCTAssertEqual(items?.map(\.title), ["rgb(0, 255, 0)"])
        XCTAssertEqual(items?.first?.arg, "rgb(0, 255, 0)")
    }

    func testReferenceColours() {
        XCTAssertEqual(oneColor("#ff0000 to rgb"), "rgb(255, 0, 0)")
        XCTAssertEqual(oneColor("#ff0000 to hsl"), "hsl(0, 100%, 50%)")
        XCTAssertEqual(oneColor("#ff0000 to cmyk"), "cmyk(0%, 100%, 100%, 0%)")
        XCTAssertEqual(oneColor("#ff0000 to hsv"), "hsv(0, 100%, 100%)")
        XCTAssertEqual(oneColor("#ff0000 to hwb"), "hwb(0, 0%, 0%)")
        XCTAssertEqual(oneColor("#ff0000 to lab"), "lab(53.24% 80.09 67.2)")
        XCTAssertEqual(oneColor("#808080 to hsl"), "hsl(0, 0%, 50%)")
        XCTAssertEqual(oneColor("white to hsl"), "hsl(0, 0%, 100%)")
        XCTAssertEqual(oneColor("black to cmyk"), "cmyk(0%, 0%, 0%, 100%)")
        XCTAssertEqual(oneColor("#1e90ff to hsl"), "hsl(209.6, 100%, 55.9%)")
        XCTAssertEqual(oneColor("#1e90ff to rgb"), "rgb(30, 144, 255)")
        XCTAssertEqual(oneColor("dodgerblue to hex"), "#1e90ff")
        XCTAssertEqual(oneColor("rgb(255,0,0) to hex"), "#ff0000")
        // hsl(210,100%,56%) is (0.12, 0.56, 1) of 255 = (30.6, 142.8, 255), rounded.
        XCTAssertEqual(oneColor("hsl(210, 100%, 56%) to hex"), "#1f8fff")
        XCTAssertEqual(oneColor("red to hsl"), "hsl(0, 100%, 50%)")
        XCTAssertEqual(oneColor("#f00 hex"), "#ff0000")
        XCTAssertEqual(oneColor("#ff8000 to rgb"), "rgb(255, 128, 0)")
        XCTAssertEqual(oneColor("#ff000080 to rgb"), "rgba(255, 0, 0, 0.5)")
        XCTAssertEqual(oneColor("rgba(255,0,0,0.5) to hex"), "#ff000080")
        XCTAssertEqual(oneColor("hsb(120, 100%, 100%) to hex"), "#00ff00")
        XCTAssertEqual(oneColor("hwb(0 0% 0%) to hex"), "#ff0000")
        XCTAssertEqual(oneColor("cmyk(0%, 100%, 100%, 0%) to hex"), "#ff0000")
        XCTAssertEqual(oneColor("lab(53.24% 80.09 67.2) to hex"), "#ff0000")
        XCTAssertEqual(oneColor("white to xyz"), "color(xyz 0.9505 1 1.0888)")
    }

    func testBareColourListsAllSpaces() {
        let items = runColor("#1e90ff")
        XCTAssertEqual(items?.map(\.subtitle), ["HEX", "RGB", "HSL", "HSV", "HWB", "CMYK", "LAB", "LCH", "XYZ"])
        XCTAssertEqual(items?[1].title, "rgb(30, 144, 255)")
        XCTAssertEqual(runColor("red")?.count, 9)
        XCTAssertEqual(runColor("rgb(255,0,0)")?.first?.title, "#ff0000")
    }

    func testNamedTable() {
        XCTAssertEqual(ColorNames.table.count, 148)
        let known = ["rebeccapurple": "663399", "tomato": "ff6347", "teal": "008080", "gold": "ffd700",
                     "lime": "00ff00", "navy": "000080", "salmon": "fa8072", "khaki": "f0e68c"]
        for (n, h) in known { XCTAssertEqual(ColorNames.table[n], h, n) }
    }

    func testNamedRoundTripHexRgbHslHex() {
        for (name, hex) in ColorNames.table {
            let h = "#" + hex
            guard let rgb = oneColor("\(h) to rgb"), let hsl = oneColor("\(rgb) to hsl"), let back = oneColor("\(hsl) to hex") else {
                XCTFail(name); continue
            }
            XCTAssertEqual(back, h, "\(name): \(rgb) -> \(hsl)")
            for space in ["hsv", "hwb", "cmyk"] {
                guard let s = oneColor("\(h) to \(space)") else { XCTFail("\(name) \(space)"); continue }
                XCTAssertEqual(oneColor("\(s) to hex"), h, "\(name) via \(space): \(s)")
            }
        }
    }

    func testSampleRoundTrip() {
        for v in stride(from: 0, through: 255, by: 5) {
            let h = String(format: "#%02x%02x%02x", v, 255 - v, (v * 7) % 256)
            XCTAssertEqual(oneColor("\(oneColor("\(h) to hsl")!) to hex"), h)
        }
    }

    func testContrast() {
        let bw = runColor("#fff on #000")?.first
        XCTAssertEqual(bw?.title, "21:1")
        XCTAssertEqual(bw?.subtitle, "AA pass, AA large pass, AAA pass, AAA large pass")
        XCTAssertEqual(runColor("contrast white vs black")?.first?.title, "21:1")
        XCTAssertEqual(runColor("#fff on #fff")?.first?.title, "1:1")
        // #777777 on white is 4.48:1, just below the AA threshold.
        let grey = runColor("#777 on white")?.first
        XCTAssertEqual(grey?.title, "4.48:1")
        XCTAssertEqual(grey?.subtitle, "AA fail, AA large pass, AAA fail, AAA large fail")
        XCTAssertEqual(runColor("#595959 on white")?.first?.subtitle, "AA pass, AA large pass, AAA pass, AAA large pass")
    }

    func testLightenDarken() {
        XCTAssertEqual(runColor("lighten #336699 20%")?.map(\.title), ["#6699cc", "rgb(102, 153, 204)", "hsl(210, 50%, 60%)"])
        XCTAssertEqual(runColor("darken #336699 20%")?.first?.title, "#1a334d")
        XCTAssertEqual(runColor("lighten black 150%")?.first?.title, "#ffffff")
        XCTAssertEqual(runColor("darken red by 10")?.first?.title, "#cc0000")
    }

    func testNotOurs() {
        for q in ["red 5", "10 km", "5 + 5", "#", "100", "16px to rem", "1e90ff", "#12345", "rgb(1,2) to hex",
                  "#ff0000 to foo", "ff to rgb", "foo to hex", "lighten #zzz 5%"] {
            XCTAssertNil(runColor(q), q)
        }
    }

    func testBareHexWordsAreNotClaimed() {
        for q in ["dec to hex", "bed to hex", "bad in rgb", "face to hex", "cafe in cmyk", "100000 to rgb", "ff8800 to rgb"] {
            XCTAssertNil(runColorLocalised(q), q)
        }
        XCTAssertEqual(oneColorLocalised("#ff8800 to rgb"), "rgb(255, 136, 0)")
    }

    func testXYZIsCSSScale() {
        XCTAssertEqual(oneColorLocalised("red to xyz"), "color(xyz 0.4125 0.2127 0.0193)")
        XCTAssertEqual(ColorMath.parse("color(xyz 0.4125 0.2127 0.0193)", allowBareHex: false)?.r, 255)
        XCTAssertEqual(ColorMath.parse("color(xyz 0.4125 0.2127 0.0193)", allowBareHex: false)?.g, 0)
        // Legacy 0-100 forms still parse.
        let legacy = ColorMath.parse("xyz(41.24 21.27 1.93)", allowBareHex: false)
        XCTAssertEqual(legacy?.r, 255); XCTAssertEqual(legacy?.g, 0)
        XCTAssertEqual(ColorMath.parse("color(xyz 41.24 21.27 1.93)", allowBareHex: false)?.r, 255)
    }

    func testAlphaNotRoundedAway() {
        XCTAssertEqual(oneColorLocalised("rgba(0,0,255,0.996) to hex"), "#0000fffe")
        XCTAssertEqual(oneColorLocalised("#0000fffe to rgb"), "rgba(0, 0, 255, 0.996)")
        XCTAssertEqual(oneColorLocalised("rgba(0,0,255,0.004) to hex"), "#0000ff01")
        XCTAssertEqual(oneColorLocalised("#0000ff01 to rgb"), "rgba(0, 0, 255, 0.004)")
        XCTAssertEqual(oneColorLocalised("#ff000080 to hsv"), "hsva(0, 100%, 100%, 0.5)")
    }

    func testContrastCompositesAlpha() {
        // Black at 50% over white is mid grey (127.5), not black on white.
        let t = runColorLocalised("rgba(0,0,0,0.5) on white")?.first
        XCTAssertEqual(t?.title, "3.98:1")
        XCTAssertNotEqual(t?.title, "21:1")
        // Translucent background is composited over white first.
        XCTAssertEqual(runColorLocalised("black on rgba(0,0,0,0.5)")?.first?.title, "5.28:1")
        XCTAssertTrue(t?.subtitle.contains("composited") ?? false)
        XCTAssertFalse(runColorLocalised("#fff on #000")?.first?.subtitle.contains("composited") ?? true)
    }

    func testContrastLocalised() {
        XCTAssertEqual(runColorLocalised("#fff on #000", lang: "es_ES")?.first?.subtitle, "AA aprobado, AA grande aprobado, AAA aprobado, AAA grande aprobado")
        XCTAssertTrue(runColorLocalised("#777 on white", lang: "sv_SE")?.first?.subtitle.contains("underkänt") ?? false)
        XCTAssertEqual(runColorLocalised("#fff on #000")?.first?.subtitle, "AA pass, AA large pass, AAA pass, AAA large pass")
    }

    func testShiftLocalisedClampedDefault() {
        XCTAssertEqual(runColorLocalised("lighten #336699 20%")?.first?.subtitle, "HEX, lightened by 20%")
        XCTAssertEqual(runColorLocalised("lighten #336699 20%", lang: "es_ES")?.first?.subtitle, "HEX, aclarado en 20%")
        XCTAssertEqual(runColorLocalised("darken #336699 20%", lang: "sv_SE")?.first?.subtitle, "HEX, mörkare med 20%")
        XCTAssertEqual(runColorLocalised("lighten black 150%")?.first?.subtitle, "HEX, lightened by 100%")
        XCTAssertEqual(runColorLocalised("lighten red")?.first?.title, runColorLocalised("lighten red 10%")?.first?.title)
        XCTAssertEqual(runColorLocalised("darken red")?.first?.title, "#cc0000")
        XCTAssertNil(runColorLocalised("lighten #zzz"))
    }

    func testHsvaTarget() {
        XCTAssertEqual(oneColorLocalised("red to hsva"), "hsva(0, 100%, 100%, 1)")
        XCTAssertEqual(oneColorLocalised("#ff000080 to hsva"), "hsva(0, 100%, 100%, 0.5)")
    }

    func testColourHostileNumbersDoNotCrash() async {
        for q in ["lab(1e200 0 0)", "lab(1e308 1e308 1e308)", "xyz(1e308 0 0)", "lch(1e308 1e308 1e308)", "rgb(1e999, 0, 0)", "hsl(nan, 1, 1)"] {
            _ = await runHostile(q)
        }
    }

    func testPercentRgbRoundsLikeCSS() async {
        let r = await runHostile("rgb(50%,50%,50%) to hex")
        XCTAssertEqual(r, ["#808080"])
        let r2 = await runHostile("rgb(90%,0%,0%) to rgb")
        XCTAssertEqual(r2, ["rgb(230, 0, 0)"])
    }

    func testColorEqualsWithoutSpaces() async {
        let result = await titlesWorkflow("#ff8800=rgb")
        XCTAssertEqual(result.count, 1, "\(result)")
    }

    func testHugeHueWraps() {
        let wrapped = 1e308.truncatingRemainder(dividingBy: 360)
        let expected = titlesExtreme(ColorTool(), "lch(50 40 \(wrapped)) to hex").first
        XCTAssertEqual(titlesExtreme(ColorTool(), "lch(50 40 1e308) to hex").first, expected)
        XCTAssertNotEqual(titlesExtreme(ColorTool(), "lch(50 40 1e308) to hex").first, "#000000")
    }
}
