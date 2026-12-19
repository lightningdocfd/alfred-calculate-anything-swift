import Foundation

/// Command-line argument interpretation for the `calc` executable.
public enum CLIArguments {
    static let flagNames: Set<String> = ["--refresh", "--check"]

    /// The recognised option flags among the arguments, in any order.
    public static func flags(_ args: [String]) -> Set<String> { Set(args).intersection(flagNames) }

    /// True when the arguments are only `--refresh`, optionally with `--check`, in either order.
    public static func isRefresh(_ args: [String]) -> Bool {
        let set = Set(args)
        return set.contains("--refresh") && set.isSubset(of: flagNames)
    }

    /// The query text: arguments joined with spaces, minus an optional leading "calc ".
    public static func query(_ args: [String]) -> String {
        let joined = args.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard joined.lowercased().hasPrefix("calc "), let r = joined.range(of: "calc ", options: [.caseInsensitive, .anchored]) else { return joined }
        return String(joined[r.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
