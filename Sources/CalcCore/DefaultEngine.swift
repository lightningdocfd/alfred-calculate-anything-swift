import Foundation

public enum DefaultEngine {
    /// The tools in dispatch order. Ports register themselves here.
    public static func tools(settings: Settings = Settings()) -> [Tool] {
        return [TipTool(), VatTool(), PercentageTool(), DiscountTool(), InterestTool(), FractionTool(), PxEmRemTool(), DataStorageTool(), DeferredTimeTool(settings: settings), RadixTool(), UnitsTool(), CryptoTool(),
                CurrencyTool(), ColorTool(), MathTool()]
    }

    /// The time tool's zone and format from the settings.
    static func timeOptions(settings: Settings) -> TimeOptions {
        var time = TimeOptions()
        if let id = settings.timezone, !["none", "default", "system", "auto"].contains(id.lowercased()) {
            // "EST" is also a fixed-offset identifier, so a typed standard abbreviation is read first
            let named = ZoneResolver.resolve(id)
            if let named, named.standard {
                time.zone = named.zone
                time.prefersStandard = true
            } else if let zone = TimeZone(identifier: id) ?? named?.zone { time.zone = zone } else { time.invalidZone = id }
        }
        if let format = settings.timeFormat { time.formats = [format] }
        return time
    }

    /// Where cached rates and settings live: alfred_workflow_data, else ./.data next to the working directory.
    public static func dataDir(environment env: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let p = env["alfred_workflow_data"], !p.isEmpty { return URL(fileURLWithPath: p, isDirectory: true) }
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true).appendingPathComponent(".data")
    }
}

/// The time tool, built only for a query it may answer because reading the system time zone is slow.
struct DeferredTimeTool: Tool {
    let name = "time"
    let settings: Settings

    func evaluate(_ query: String, context: Context) async -> [AlfredItem]? {
        guard query.mayBeTime else { return nil }
        return await TimeTool(options: DefaultEngine.timeOptions(settings: settings)).evaluate(query, context: context)
    }
}
