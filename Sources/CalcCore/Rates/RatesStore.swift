import Foundation
import Darwin

extension RatesService {
    // MARK: Validation

    /// A finite positive JSON number; booleans (which bridge to NSNumber) are rejected.
    static func positive(_ v: Any?) -> Double? {
        guard let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
        let d = n.doubleValue
        return d.isFinite && d > 0 ? d : nil
    }

    // MARK: Freshness

    func isFresh(_ date: Date, ttl: Double) -> Bool {
        let age = now().timeIntervalSince(date)
        return age >= 0 && age < ttl
    }

    func stamp(_ t: RateTable, _ code: String) -> Date { t.stamps?[code] ?? t.refreshedAt ?? t.fetchedAt }

    func oldestStamp(_ t: RateTable) -> Date { t.rates.keys.map { stamp(t, $0) }.min() ?? t.fetchedAt }

    func staleOrThrow(_ cached: RateTable?, _ what: String) throws -> RateTable {
        guard var c = cached else { throw RatesError.unavailable("No \(what) rates: network unavailable and nothing cached") }
        c.stale = true
        return c
    }

    /// Runs `op` with a deadline; nil when the deadline passes first.
    func withDeadline<T>(_ seconds: Double, _ op: @escaping () async -> T) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { await op() }
            group.addTask { try? await Task.sleep(nanoseconds: UInt64(max(seconds, 0) * 1e9)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    // MARK: Cache files

    private func decoder() -> JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }

    func readCache(_ name: String) -> RateTable? {
        guard let data = try? Data(contentsOf: dataDir.appendingPathComponent(name)) else { return nil }
        guard var t = try? decoder().decode(RateTable.self, from: data) else { return nil }
        t.rates = t.rates.filter { $0.value > 0 && $0.value.isFinite }
        t.stamps = t.stamps?.filter { t.rates[$0.key] != nil }
        return t.rates.isEmpty ? nil : t
    }

    func writeCache(_ table: RateTable, _ name: String) {
        var t = table; t.stale = false
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = [.sortedKeys]
        guard let data = try? enc.encode(t) else { return }
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        try? data.write(to: dataDir.appendingPathComponent(name), options: .atomic)
    }

    // MARK: Locking

    /// Holds an advisory flock on a lockfile in the data directory while `body` runs.
    func withLock<T>(_ name: String, _ body: () -> T) -> T {
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        let fd = open(dataDir.appendingPathComponent(name).path, O_CREAT | O_RDWR, 0o644)
        if fd >= 0 { flock(fd, LOCK_EX) }
        defer { if fd >= 0 { flock(fd, LOCK_UN); close(fd) } }
        return body()
    }

    // MARK: Background refresh

    /// Launches the detached refresher unless one was started within the backoff window or another process holds the claim.
    func spawnRefreshIfDue() {
        guard let launcher = refreshLauncher else { return }
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        let fd = open(dataDir.appendingPathComponent(".refresh.lock").path, O_CREAT | O_RDWR, 0o644)
        guard fd >= 0 else { return }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { return }
        defer { flock(fd, LOCK_UN) }
        let file = dataDir.appendingPathComponent(".lastattempt")
        let t = now().timeIntervalSince1970
        if let s = try? String(contentsOf: file, encoding: .utf8), let last = Double(s.trimmingCharacters(in: .whitespacesAndNewlines)),
           t - last >= 0, t - last < Self.backoff { return }
        try? String(t).write(to: file, atomically: true, encoding: .utf8)
        launcher()
    }

    /// Spawns this binary with `--refresh`; nil under tests and inside the refresher itself, where refreshes run in-process.
    public static func defaultLauncher() -> (() -> Void)? {
        let args = CommandLine.arguments
        guard let exe = Bundle.main.executablePath ?? args.first, !args.contains("--refresh"),
              ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
              !exe.contains("xctest") else { return nil }
        return { spawnDetached(exe) }
    }

    /// posix_spawn into a new session with stdio on /dev/null so Alfred killing the parent leaves the refresh running.
    private static func spawnDetached(_ exe: String) {
        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID))
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
        var argv: [UnsafeMutablePointer<CChar>?] = [strdup(exe), strdup("--refresh"), nil]
        defer { argv.forEach { free($0) } }
        var pid = pid_t()
        posix_spawn(&pid, exe, &actions, &attr, argv, environ)
        posix_spawn_file_actions_destroy(&actions)
        posix_spawnattr_destroy(&attr)
    }
}
