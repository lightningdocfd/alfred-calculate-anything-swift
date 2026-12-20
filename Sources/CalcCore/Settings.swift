import Foundation

/// User settings. Values come from Alfred workflow variables (environment) with defaults; no API keys exist.
/// Digit grouping for display: 1,234,567 (western) or 12,34,567 (indian).
public enum NumberGrouping: String, Equatable, Sendable { case western, indian }
/// How a bare `b` in a data size (`8 Mb`, `kb`, `b`) is read: bytes, or bits with `B` for bytes.
public enum SizeBUnit: String, Equatable, Sendable { case bytes, bits }
/// What `cal`, `calorie` and `calories` mean: the kilocalorie (4184 J) or the small calorie (4.184 J).
public enum CalorieUnit: String, Equatable, Sendable { case kcal, small }

public struct Settings: Equatable, Sendable {
    public var decimals = 2
    public var decimalSeparator: Character = "."
    public var thousandsSeparator: Character = ","
    public var baseCurrency = "USD"
    public var fiatCacheHours = 6.0
    public var cryptoCacheMinutes = 5.0
    public var basePixels = 16.0
    public var vatPercentage = 16.0
    public var numberGrouping = NumberGrouping.western
    public var language = "en_EN"
    public var timezone: String?
    public var timeFormat: String?
    public var sizeBUnit = SizeBUnit.bytes
    public var calorieUnit = CalorieUnit.kcal

    public init() {}

    public init(environment rawEnv: [String: String]) {
        self.init()
        let env = rawEnv.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let v = env["decimals"].flatMap(Int.init) { decimals = min(max(v, 0), 12) }
        if let v = env["decimal_separator"], v == "," { decimalSeparator = ","; thousandsSeparator = "." }
        if let v = env["base_currency"], !v.isEmpty { baseCurrency = v.uppercased() }
        if let v = env["currency_cache_hours"].flatMap(Self.parseNumber), v.isFinite, v >= 0 { fiatCacheHours = v }
        if let v = env["crypto_cache_minutes"].flatMap(Self.parseNumber), v.isFinite, v >= 0 { cryptoCacheMinutes = v }
        if let v = (env["base_pixels"] ?? env["pixels_base"]).flatMap(Self.parseNumber), v.isFinite, (1e-6...1e6).contains(v) { basePixels = v }
        if let v = (env["vat_percentage"] ?? env["vat_value"]).flatMap(Self.parseVatPercentage) { vatPercentage = v }
        if let v = env["number_grouping"]?.lowercased(), let g = NumberGrouping(rawValue: v) { numberGrouping = g }
        if let v = env["language"], !v.isEmpty { language = v }
        if let v = env["timezone"] ?? env["time_zone"], !v.isEmpty { timezone = v }
        if let v = env["time_format"], !v.isEmpty { timeFormat = v }
        if let v = env["size_b_unit"]?.lowercased(), let u = SizeBUnit(rawValue: v) { sizeBUnit = u }
        if let v = env["calorie_unit"]?.lowercased(), let u = CalorieUnit(rawValue: v) { calorieUnit = u }
    }

    /// A decimal written with "." or ",", e.g. "21.5" or "21,5"; nil otherwise.
    static func parseNumber(_ text: String) -> Double? {
        let t = text.trimmingCharacters(in: .whitespaces)
        let parts = t.split(separator: ",", omittingEmptySubsequences: false)
        if parts.count > 2 || (parts.count == 2 && (t.contains(".") || parts[1].count == 3)) { return Double(t) }
        return Double(t.replacingOccurrences(of: ",", with: "."))
    }

    /// A finite rate above -100, written like "20", " 20 " or "20%"; anything else is nil.
    static func parseVatPercentage(_ text: String) -> Double? {
        var t = text.trimmingCharacters(in: .whitespaces)
        if t.hasSuffix("%") { t.removeLast(); t = t.trimmingCharacters(in: .whitespaces) }
        guard let v = parseNumber(t), v.isFinite, v > -100 else { return nil }
        return v
    }
}
