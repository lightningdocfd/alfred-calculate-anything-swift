import Foundation

enum UnitDimension: String {
    case length, area, volume, mass, speed, time, temperature, pressure, energy, power, angle, count, fuel, force, datarate
}

struct UnitDef {
    let id: String
    let dim: UnitDimension
    let symbol: String
    let plural: String?
    let factor: Double   // multiplier to the dimension's base unit (unused for temperature)
    let aliases: [String]
    var baseId: String? = nil   // for prefixed SI units: the table unit they scale
}

/// Unit table and alias index.
enum UnitsTable {
    private static func u(_ id: String, _ dim: UnitDimension, _ symbol: String, _ factor: Double, _ aliases: [String], plural: String? = nil) -> UnitDef {
        UnitDef(id: id, dim: dim, symbol: symbol, plural: plural, factor: factor, aliases: [id] + aliases)
    }

    static let au = 149_597_870_700.0

    static let all: [UnitDef] = [
        // length (base m)
        u("m", .length, "m", 1, ["meter", "metre", "meters", "metres"]),
        u("km", .length, "km", 1000, ["kilometer", "kilometers", "kms"]),
        u("dm", .length, "dm", 0.1, ["decimeter"]),
        u("cm", .length, "cm", 0.01, ["centimeter", "centimeters"]),
        u("mm", .length, "mm", 0.001, ["millimeter", "milimeter", "milimeters"]),
        u("μm", .length, "μm", 1e-6, ["um", "micrometer", "micron", "microns"]),
        u("nm", .length, "nm", 1e-9, ["nanometer"]),
        u("pm", .length, "pm", 1e-12, ["picometer"]),
        u("in", .length, "in", 0.0254, ["inch", "inches", "″", "\""]),
        u("ft", .length, "ft", 0.3048, ["foot", "feet", "feets", "foots", "′", "'"]),
        u("yd", .length, "yd", 0.9144, ["yard", "yards"]),
        u("mi", .length, "mi", 1609.344, ["mile", "miles"]),
        u("nmi", .length, "nmi", 1852, ["nauticalmile", "nauticalmiles"]),
        u("hand", .length, "hand", 0.1016, ["hands"]),
        u("thou", .length, "thou", 2.54e-5, ["mil", "mils"]),
        u("link", .length, "link", 0.201168, ["links"]),
        u("rod", .length, "rod", 5.0292, ["rods", "perch", "perches", "pole", "poles"]),
        u("chain", .length, "chain", 20.1168, ["chains", "ch"]),
        u("furlong", .length, "furlong", 201.168, ["furlongs", "fur"]),
        u("league", .length, "league", 4828.032, ["leagues"]),
        u("fathom", .length, "fathom", 1.8288, ["fathoms", "ftm", "fth"]),
        u("cable", .length, "cable", 185.2, ["cables"]),
        u("nleague", .length, "nautical league", 5556, ["nauticalleague", "nauticalleagues"]),
        u("ly", .length, "ly", 9_460_730_472_580_800, ["lightyear", "lightyears"]),
        u("au", .length, "au", au, ["astronomicalunit"]),
        u("pc", .length, "pc", au * 648_000 / Double.pi, ["parsec"]),
        // area (base m2)
        u("sqm", .area, "sqm", 1, ["m2", "sqmeter", "sqmeters"]),
        u("sqkm", .area, "sqkm", 1e6, ["km2", "sqkilometer"]),
        u("sqcm", .area, "sqcm", 1e-4, ["cm2", "sqcentimeter"]),
        u("sqmm", .area, "sqmm", 1e-6, ["mm2", "sqmillimeter"]),
        u("sqft", .area, "sqft", 0.09290304, ["ft2", "sqfoot", "sqfeet"]),
        u("sqin", .area, "sqin", 0.00064516, ["in2", "sqinch", "sqinches"]),
        u("sqyd", .area, "sqyd", 0.83612736, ["yd2", "sqyard"]),
        u("sqmi", .area, "sqmi", 2_589_988.110336, ["mi2", "sqmile"]),
        u("acre", .area, "ac", 4046.8564224, ["ac", "acres"]),
        u("hectare", .area, "ha", 10000, ["ha", "hectares"]),
        // volume (base l)
        u("l", .volume, "l", 1, ["liter", "litre", "liters", "litres", "ltr"]),
        u("dm3", .volume, "dm3", 1, ["cudecimeter"]),
        u("ml", .volume, "ml", 0.001, ["milliliter", "mililiter", "mililiters"]),
        u("cm3", .volume, "cm3", 0.001, ["cc", "cucentimeter"]),
        u("cl", .volume, "cl", 0.01, ["centiliter"]),
        u("dl", .volume, "dl", 0.1, ["deciliter"]),
        u("hl", .volume, "hl", 100, ["hectoliter"]),
        u("kl", .volume, "kl", 1000, ["kiloliter"]),
        u("m3", .volume, "m3", 1000, ["cumeter"]),
        u("gal", .volume, "gal", 3.785411784, ["gallon", "usgal", "usgallon"]),
        u("qt", .volume, "qt", 0.946352946, ["quart", "usqt", "usquart"]),
        u("pt", .volume, "pt", 0.473176473, ["pint", "uspt", "uspint"]),
        u("cup", .volume, "cup", 0.2365882365, ["uscup"]),
        u("floz", .volume, "fl oz", 0.0295735295625, ["fluidounce", "usfloz", "usfluidounce"]),
        u("tbsp", .volume, "tbsp", 0.01478676478125, ["tablespoon", "tbs"]),
        u("tsp", .volume, "tsp", 0.00492892159375, ["teaspoon"]),
        u("ukgal", .volume, "uk gal", 4.54609, ["ukgallon"]),
        u("ukqt", .volume, "uk qt", 1.1365225, ["ukquart"]),
        u("ukpt", .volume, "uk pt", 0.56826125, ["ukpint"]),
        u("ukfloz", .volume, "uk fl oz", 0.0284130625, ["ukfluidounce"]),
        u("metriccup", .volume, "metric cup", 0.25, []),
        u("yd3", .volume, "yd3", 764.554857984, ["cuyard"]),
        u("ft3", .volume, "ft3", 28.316846592, ["cufoot", "cufeet"]),
        u("in3", .volume, "in3", 0.016387064, ["cuinch", "cuinches"]),
        u("peck", .volume, "peck", 8.80976754172, ["pecks", "uspeck", "pk"]),
        u("bushel", .volume, "bushel", 35.23907016688, ["bushels", "usbushel", "bu"]),
        u("ukpeck", .volume, "uk peck", 9.09218, ["ukpecks"]),
        u("ukbushel", .volume, "uk bushel", 36.36872, ["ukbushels"]),
        u("gill", .volume, "gill", 0.11829411825, ["gills", "usgill"]),
        u("ukgill", .volume, "uk gill", 0.1420653125, ["ukgills"]),
        u("barrel", .volume, "barrel", 158.987294928, ["barrels", "bbl", "oilbarrel"]),
        u("dessertspoon", .volume, "dessertspoon", 0.00985784318750, ["dessertspoons", "dsp"]),
        u("pinch", .volume, "pinch", 0.00030805759960937, ["pinches"]),
        u("dash", .volume, "dash", 0.00061611519921875, ["dashes"]),
        // mass (base kg)
        u("kg", .mass, "kg", 1, ["kilogram", "kilo", "kilos", "kgs"]),
        u("g", .mass, "g", 0.001, ["gram", "gm"]),
        u("mg", .mass, "mg", 1e-6, ["milligram", "miligram", "miligrams"]),
        u("μg", .mass, "μg", 1e-9, ["ug", "mcg", "microgram"]),
        u("lb", .mass, "lb", 0.45359237, ["pound", "lbs", "pounds"]),
        u("ozmass", .mass, "oz", 0.028349523125, ["oz", "ounce"]),
        u("st", .mass, "st", 6.35029318, ["stone", "stones"]),
        u("t", .mass, "t", 1000, ["tonne", "tonnes", "metricton"]),
        u("ukt", .mass, "long ton", 1016.0469088, ["longton", "ukton"]),
        u("ust", .mass, "short ton", 907.18474, ["shortton", "uston", "ton"]),
        u("grain", .mass, "grain", 6.479891e-5, ["grains", "gr"]),
        u("dram", .mass, "dram", 0.0017718451953125, ["drams", "dr"]),
        u("cwt", .mass, "cwt", 45.359237, ["hundredweight", "hundredweights", "cwts", "ushundredweight", "shorthundredweight"]),
        u("ukcwt", .mass, "uk cwt", 50.80234544, ["longhundredweight", "ukhundredweight"]),
        u("slug", .mass, "slug", 14.593902937206364, ["slugs"]),
        u("ozt", .mass, "ozt", 0.0311034768, ["troyounce", "troyounces", "troyoz"]),
        u("carat", .mass, "carat", 0.0002, ["carats", "ct"]),
        u("dwt", .mass, "dwt", 0.00155517384, ["pennyweight", "pennyweights"]),
        // speed (base m/s)
        u("mps", .speed, "mps", 1, ["m/s", "meterspersecond", "meterpersecond"]),
        u("kph", .speed, "kph", 1000.0 / 3600.0, ["km/h", "kmh", "kmph", "kilometersperhour", "kilometerperhour"]),
        u("mph", .speed, "mph", 0.44704, ["mi/h", "milesperhour", "mileperhour", "milehour"]),
        u("fps", .speed, "fps", 0.3048, ["ft/s", "feetpersecond"]),
        u("knot", .speed, "knot", 1852.0 / 3600.0, ["kn", "kt", "kts"]),
        // time (base s)
        u("s", .time, "second", 1, ["sec", "second", "secs", "seconds"], plural: "seconds"),
        u("ms", .time, "millisecond", 0.001, ["millisecond", "milliseconds"], plural: "milliseconds"),
        u("μs", .time, "microsecond", 1e-6, ["us", "microsecond", "microseconds"], plural: "microseconds"),
        u("ns", .time, "nanosecond", 1e-9, ["nanosecond", "nanoseconds"], plural: "nanoseconds"),
        u("min", .time, "minute", 60, ["minute", "mins", "minutes"], plural: "minutes"),
        u("hr", .time, "hour", 3600, ["h", "hour", "hrs", "hours"], plural: "hours"),
        u("day", .time, "day", 86400, ["d", "days"], plural: "days"),
        u("week", .time, "week", 604800, ["wk", "wks", "weeks"], plural: "weeks"),
        u("month", .time, "month", 2_628_000, ["mo", "months"], plural: "months"),
        u("year", .time, "year", 31_536_000, ["y", "yr", "yrs", "years"], plural: "years"),
        // count words (base unit 1)
        u("thousand", .count, "thousand", 1e3, []),
        u("lakh", .count, "lakh", 1e5, ["lac", "lakhs", "lacs"]),
        u("million", .count, "million", 1e6, []),
        u("crore", .count, "crore", 1e7, ["crores"]),
        u("billion", .count, "billion", 1e9, []),
        // temperature (base K, converted by formula)
        u("k", .temperature, "k", 1, ["kelvin", "kelvins"]),
        u("c", .temperature, "c", 1, ["celsius", "°c", "degc"]),
        u("f", .temperature, "f", 1, ["fahrenheit", "fahrenheits", "°f", "degf"]),
        // fuel economy (base km/l; l/100km is the inverse, handled in the converter)
        u("kmpl", .fuel, "km/l", 1, ["km/l", "kpl", "kmperl", "kilometersperliter"]),
        u("mpg", .fuel, "mpg", 1.609344 / 3.785411784, ["mpgus", "usmpg", "milespergallon"]),
        u("ukmpg", .fuel, "mpg (uk)", 1.609344 / 4.54609, ["mpguk", "mpgimp", "impmpg", "ukmilespergallon"]),
        u("l100km", .fuel, "l/100km", 1, ["l/100km", "lper100km", "litersper100km", "lp100km"]),
        // pressure (base Pa)
        u("pa", .pressure, "pa", 1, ["pascal"]),
        u("hpa", .pressure, "hpa", 100, ["hectopascal"]),
        u("kpa", .pressure, "kpa", 1000, ["kilopascal"]),
        u("mpa", .pressure, "mpa", 1e6, ["megapascal"]),
        u("bar", .pressure, "bar", 1e5, []),
        u("mbar", .pressure, "mbar", 100, ["millibar"]),
        u("kbar", .pressure, "kbar", 1e8, ["kilobar"]),
        u("psi", .pressure, "psi", 6894.757293168361, []),
        u("atm", .pressure, "atm", 101_325, ["atmosphere"]),
        u("mmhg", .pressure, "mmhg", 133.322387415, []),
        u("torr", .pressure, "torr", 101_325.0 / 760.0, []),
        // energy (base J)
        u("j", .energy, "j", 1, ["joule"]),
        u("kj", .energy, "kj", 1000, ["kilojoule"]),
        u("mj", .energy, "mj", 1e6, ["megajoule"]),
        u("cal", .energy, "cal", 4.184, ["calorie", "calories"]),
        u("kcal", .energy, "kcal", 4184, ["kilocalorie", "kilocalories", "foodcalorie", "foodcalories"]),
        u("ftlb", .energy, "ftlb", 1.3558179483314004, ["footpound"]),
        u("whr", .energy, "whr", 3600, ["wh", "watthour"]),
        u("kwhr", .energy, "kwhr", 3_600_000, ["kwh", "kilowatthour"]),
        u("mwhr", .energy, "mwhr", 3_600_000_000, ["mwh", "megawatthour"]),
        u("btu", .energy, "btu", 1055.05585262, []),
        u("ev", .energy, "ev", 1.602176634e-19, ["electronvolt"]),
        u("mev", .energy, "mev", 1.602176634e-13, []),
        // power (base W)
        u("w", .power, "w", 1, ["watt"]),
        u("kw", .power, "kw", 1000, ["kilowatt"]),
        u("megawatt", .power, "megawatt", 1e6, ["megawatts"]),
        u("ps", .power, "ps", 735.49875, ["metrichorsepower"]),
        u("hp", .power, "hp", 745.69987158227022, ["horsepower"]),
        // force (base N)
        u("n", .force, "n", 1, ["newton", "newtons"]),
        u("kilonewton", .force, "kN", 1000, ["kilonewtons", "kn"]),
        u("lbf", .force, "lbf", 4.4482216152605, ["poundforce"]),
        u("kgf", .force, "kgf", 9.80665, ["kilogramforce"]),
        u("dyne", .force, "dyn", 1e-5, ["dynes", "dyn"]),
        // data rate (base bit/s)
        u("bps", .datarate, "bps", 1, ["bit/s", "bitpersecond", "bitspersecond"]),
        u("kbps", .datarate, "kbps", 1e3, ["kbit/s", "kilobitpersecond", "kilobitspersecond"]),
        u("mbps", .datarate, "Mbps", 1e6, ["mbit/s", "megabitpersecond", "megabitspersecond"]),
        u("gbps", .datarate, "Gbps", 1e9, ["gbit/s", "gigabitpersecond", "gigabitspersecond"]),
        u("tbps", .datarate, "Tbps", 1e12, ["tbit/s", "terabitpersecond", "terabitspersecond"]),
        // byte rates are matched by exact case only (MBps is megabytes, Mbps megabits)
        u("byte/s", .datarate, "B/s", 8, ["bytepersecond", "bytespersecond"]),
        u("kbyte/s", .datarate, "kBps", 8e3, ["kilobytepersecond", "kilobytespersecond"]),
        u("mbyte/s", .datarate, "MBps", 8e6, ["megabytepersecond", "megabytespersecond"]),
        u("gbyte/s", .datarate, "GBps", 8e9, ["gigabytepersecond", "gigabytespersecond"]),
        u("tbyte/s", .datarate, "TBps", 8e12, ["terabytepersecond", "terabytespersecond"]),
        // angle (base degree)
        u("deg", .angle, "deg", 1, ["degree", "°"]),
        u("rad", .angle, "rad", 180 / Double.pi, ["radian"]),
        u("grad", .angle, "grad", 0.9, ["gon"]),
        u("turn", .angle, "turn", 360, ["rev", "revolution"]),
        u("arcmin", .angle, "arcmin", 1.0 / 60.0, ["arcminute"]),
        u("arcsec", .angle, "arcsec", 1.0 / 3600.0, ["arcsecond"]),
    ]

    /// Lowercases and strips spacing and punctuation so "Fl. Oz", "fl-oz" and "floz" share one key.
    static func normalize(_ s: String) -> String {
        var t = s.lowercased()
        // the replacements run only on text that can contain their targets
        if !t.isPlainASCII { t = t.replacingOccurrences(of: "µ", with: "μ").replacingOccurrences(of: "²", with: "2").replacingOccurrences(of: "³", with: "3") }
        t.removeAll { " .-^_".contains($0) }
        let bytes = Array(t.utf8)
        if bytes.indices.dropLast(2).contains(where: { bytes[$0] == UInt8(ascii: "t") && bytes[$0 + 1] == UInt8(ascii: "r") && bytes[$0 + 2] == UInt8(ascii: "e") }) {
            t = t.replacingOccurrences(of: "metre", with: "meter").replacingOccurrences(of: "litre", with: "liter")
        }
        if t.hasPrefix("square") { t = "sq" + t.dropFirst(6) }
        if t.hasPrefix("cubic") { t = "cu" + t.dropFirst(5) }
        return t
    }

    static let byId: [String: UnitDef] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    /// Normalised alias to candidate unit ids, in table order ("oz" has two).
    static let index: [String: [String]] = {
        var d: [String: [String]] = [:]
        for unit in all {
            for alias in unit.aliases {
                let key = normalize(alias)
                if !(d[key] ?? []).contains(unit.id) { d[key, default: []].append(unit.id) }
            }
        }
        d["oz", default: []].append("floz")
        return d
    }()

    /// Properly cased symbols for units whose table symbol is lowercase.
    private static let casedSymbols: [String: String] = [
        "pa": "Pa", "hpa": "hPa", "kpa": "kPa", "mpa": "MPa", "j": "J", "kj": "kJ", "mj": "MJ", "w": "W", "kw": "kW", "n": "N",
        "whr": "Wh", "kwhr": "kWh", "mwhr": "MWh", "ev": "eV", "mev": "MeV"
    ]

    /// Case-sensitive SI prefixes ("m" milli, "M" mega) and the base symbols they attach to.
    private static let siPrefixes: [String: Double] = [
        "Y": 1e24, "Z": 1e21, "E": 1e18, "P": 1e15, "T": 1e12, "G": 1e9, "M": 1e6, "k": 1e3, "h": 1e2,
        "d": 1e-1, "c": 1e-2, "m": 1e-3, "μ": 1e-6, "µ": 1e-6, "u": 1e-6, "n": 1e-9, "p": 1e-12, "f": 1e-15, "a": 1e-18,
    ]
    private static let siBases: [String: (id: String, scale: Double)] = [
        "m": ("m", 1), "g": ("g", 1), "Pa": ("pa", 1), "J": ("j", 1), "W": ("w", 1), "N": ("n", 1), "l": ("l", 1), "L": ("l", 1),
        "Wh": ("whr", 1), "eV": ("ev", 1), "bar": ("bar", 1),
    ]

    /// "mPa", "Mm", "MJ": a prefix plus a case-sensitive SI symbol, resolved before lowercasing; only for text with a capital letter.
    private static func siUnit(_ text: String) -> UnitDef? {
        guard text.contains(where: { $0.isUppercase }) else { return nil }
        for (symbol, base) in siBases where text.hasSuffix(symbol) && text.count > symbol.count {
            let prefix = String(text.dropLast(symbol.count))
            guard let mult = siPrefixes[prefix], let unit = byId[base.id] else { continue }
            let factor = unit.factor * mult
            // a table unit with the same meaning keeps its default conversions
            if let same = index[normalize(text)]?.compactMap({ byId[$0] }).first(where: { $0.dim == unit.dim && abs($0.factor - factor) <= 1e-12 * factor }) { return cased(same, typed: text) }
            return UnitDef(id: "si:" + text, dim: unit.dim, symbol: text, plural: nil, factor: factor, aliases: [], baseId: unit.id)
        }
        return nil
    }

    /// A table unit by id with its properly cased symbol, for targets the user did not type.
    static func displayUnit(_ id: String) -> UnitDef? {
        byId[id].map { cased($0, typed: "") }
    }

    /// The unit with a properly cased symbol, unless the user typed the lowercase table symbol itself.
    private static func cased(_ unit: UnitDef, typed: String) -> UnitDef {
        guard let symbol = casedSymbols[unit.id], typed != unit.symbol else { return unit }
        return UnitDef(id: unit.id, dim: unit.dim, symbol: symbol, plural: unit.plural, factor: unit.factor, aliases: unit.aliases)
    }

    /// Case-exact spellings of byte rates (capital B) and slash bit rates (small b), whose other cases would be misread.
    private static let byteRateSymbols: [String: String] = [
        "b/s": "bps", "kb/s": "kbps", "Kb/s": "kbps", "Mb/s": "mbps", "Gb/s": "gbps", "Tb/s": "tbps",
        "B/s": "byte/s", "Bps": "byte/s", "kBps": "kbyte/s", "KBps": "kbyte/s", "MBps": "mbyte/s", "GBps": "gbyte/s", "TBps": "tbyte/s",
        "kB/s": "kbyte/s", "KB/s": "kbyte/s", "MB/s": "mbyte/s", "GB/s": "gbyte/s", "TB/s": "tbyte/s",
        "B/S": "byte/s", "KB/S": "kbyte/s", "MB/S": "mbyte/s", "GB/S": "gbyte/s", "TB/S": "tbyte/s",
    ]

    /// Lowercase SI base symbols that take a one-letter prefix, with the dimension a prefixed unit of each has.
    private static let prefixableBases: [String: UnitDimension] = [
        "m": .length, "g": .mass, "s": .time, "pa": .pressure, "j": .energy, "w": .power, "n": .force,
    ]

    /// True when the symbol is a one-letter SI prefix plus a base symbol of the unit's own dimension ("mm", "ms", "mg"; not "ps" horsepower).
    private static func isPrefixedSymbol(_ symbol: String, _ dim: UnitDimension? = nil) -> Bool {
        guard symbol.count >= 2, let first = symbol.first, let baseDim = prefixableBases[String(symbol.dropFirst()).lowercased()] else { return false }
        return siPrefixes[String(first)] != nil && (dim == nil || dim == baseDim)
    }

    /// True when `typed` differs from the unit's cased symbol at an m/M, p/P or N letter: anywhere if mixed case ("Ms", "mM", "Nm"), in the prefix slot if all capitals ("MM", not "KM").
    private static func prefixClash(_ typed: String, _ unit: UnitDef) -> Bool {
        guard typed.contains(where: \.isUppercase),
              casedSymbols[unit.id] != nil || unit.dim == .datarate || isPrefixedSymbol(unit.symbol, unit.dim) || isPrefixedSymbol(unit.id, unit.dim) else { return false }
        let canonical = casedSymbols[unit.id] ?? (isPrefixedSymbol(unit.symbol, unit.dim) ? unit.symbol : isPrefixedSymbol(unit.id, unit.dim) ? unit.id : unit.symbol)
        guard canonical.count == typed.count else { return false }
        let pairs = typed.contains(where: \.isLowercase) ? Array(zip(typed, canonical)) : Array(zip(typed, canonical).prefix(1))
        return pairs.contains { $0 != $1 && "mMpPN".contains($0) }
    }

    /// True when the text names a table unit only under a case reading that clashes with how it was typed ("Ms", "pA").
    static func isAmbiguous(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard candidates(trimmed).isEmpty else { return false }
        let key = normalize(trimmed)
        return !(index[key] ?? []).compactMap({ byId[$0] }).isEmpty
    }

    /// True while a query is read with `cal`, `calorie` and `calories` as the small calorie (4.184 J).
    @TaskLocal static var smallCalorie = false

    static func candidates(_ text: String) -> [UnitDef] {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if let id = byteRateSymbols[trimmed], let unit = byId[id] { return [unit] }
        if ["Cal", "Calorie", "Calories"].contains(trimmed), let kcal = byId["kcal"] { return [kcal] }
        if !smallCalorie, ["cal", "calorie", "calories"].contains(trimmed.lowercased()), let kcal = byId["kcal"] { return [kcal] }
        if let si = siUnit(trimmed) { return [si] }
        if isSpacedSymbolRun(trimmed) { return [] }
        let key = normalize(text)
        guard !key.isEmpty else { return [] }
        var ids = index[key]
        if ids == nil, key.count > 2, key.hasSuffix("s") { ids = index[String(key.dropLast())] }
        // a spaced form is checked as typed and merged, so "N m" clashes with nm as "Nm" does
        let merged = trimmed.filter { !$0.isWhitespace }
        return (ids ?? []).compactMap { byId[$0] }.filter { !prefixClash(trimmed, $0) && !prefixClash(merged, $0) }
            .map { cased($0, typed: trimmed) }
    }

    /// True when a lone SI prefix letter is spaced off a base symbol ("m m", "k m"); "ft lb" and "kW h" pass.
    private static func isSpacedSymbolRun(_ text: String) -> Bool {
        let pieces = text.split(whereSeparator: \.isWhitespace).map(String.init)
        return zip(pieces, pieces.dropFirst()).contains { prefix, base in
            let isBase = prefixableBases[base.lowercased()] != nil || siBases[base] != nil
            return prefix.count == 1 && siPrefixes[prefix] != nil && isBase
        }
    }

    /// A readable unit name for messages: one-letter symbols use their first word alias.
    static func displayName(_ unit: UnitDef) -> String {
        guard unit.symbol.count == 1, let word = unit.aliases.dropFirst().first(where: { $0.count > 2 && $0.allSatisfy(\.isLetter) }) else { return unit.symbol }
        return word
    }

    /// What a bare "10 km" shows: a few common units, mostly the other measuring system. Units not listed are left alone.
    static let defaultTargets: [String: [String]] = [
        "km": ["mi", "m"], "m": ["ft", "yd"], "cm": ["in", "mm"], "mm": ["in", "cm"], "mi": ["km", "m"], "ft": ["m", "cm"],
        "in": ["cm", "mm"], "yd": ["m", "ft"],
        "kg": ["lb", "ozmass"], "g": ["ozmass", "lb"], "lb": ["kg", "ozmass"], "ozmass": ["g", "kg"], "st": ["kg", "lb"],
        "t": ["kg", "lb"], "ust": ["kg", "lb"], "mg": ["g", "ozmass"],
        "l": ["gal", "floz", "ml"], "ml": ["floz", "tsp"], "gal": ["l", "ml"], "qt": ["l", "ml"], "pt": ["ml", "l"],
        "cup": ["ml", "floz", "tbsp"], "floz": ["ml", "tbsp"], "tbsp": ["ml", "tsp"], "tsp": ["ml"],
        "c": ["f", "k"], "f": ["c", "k"], "k": ["c", "f"],
        "kph": ["mph", "mps"], "mph": ["kph", "mps"], "mps": ["kph", "mph"], "knot": ["kph", "mph"], "fps": ["mps", "kph"],
        "sqm": ["sqft", "sqyd"], "sqft": ["sqm", "sqin"], "sqkm": ["sqmi", "acre"], "sqmi": ["sqkm", "acre"],
        "acre": ["hectare", "sqm", "sqft"], "hectare": ["acre", "sqm"], "sqcm": ["sqin"], "sqin": ["sqcm"],
        "kcal": ["kj", "whr"], "kj": ["kcal", "j"], "j": ["cal", "kj"], "cal": ["j", "kj"], "kwhr": ["mj", "kcal"], "mj": ["kwhr", "kj"],
        "w": ["kw", "hp"], "kw": ["hp", "w"], "hp": ["kw", "w"],
        "psi": ["bar", "kpa", "atm"], "bar": ["psi", "kpa", "atm"],
        "kbar": ["psi", "mpa", "atm"], "mbar": ["psi", "kpa", "mmhg"], "atm": ["kpa", "psi", "bar"], "kpa": ["psi", "bar"], "mmhg": ["kpa", "psi"],
        "deg": ["rad"], "rad": ["deg"],
        "s": ["min", "hr"], "min": ["s", "hr"], "hr": ["min", "day"], "day": ["hr", "week"], "week": ["day", "hr"], "month": ["day", "week"], "year": ["month", "day"],
        "mpg": ["l100km", "kmpl"], "l100km": ["mpg", "kmpl"], "kmpl": ["mpg", "l100km"],
        "bps": ["kbps"], "kbps": ["mbps", "bps"], "mbps": ["kbps", "gbps"], "gbps": ["mbps", "tbps"], "tbps": ["gbps"],
        "n": ["lbf", "kgf"], "lbf": ["n", "kgf"], "kgf": ["n", "lbf"], "kilonewton": ["lbf", "kgf"],
    ]

    /// Whole-unit fraction row: converting x of a unit leaves a remainder expressed in the smaller unit.
    static let fraction: [String: String] = [
        "m": "cm", "km": "m", "dm": "cm", "cm": "mm", "mm": "μm", "μm": "nm", "nm": "pm",
        "ft": "in", "yd": "in", "mi": "ft", "l": "ml", "pt": "floz", "ukpt": "ukfloz",
        "gal": "qt", "qt": "pt", "ukqt": "ukpt", "ukgal": "ukqt", "g": "mg", "st": "lb",
    ]
    /// Targets that get a fraction row (upstream shows it only for units that are themselves a fraction unit).
    static let fractionTargets: Set<String> = Set(fraction.keys).intersection(Set(fraction.values))
}
