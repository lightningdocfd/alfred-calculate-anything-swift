import Foundation
import Darwin

extension RatesService {
    // MARK: Validation

    /// A finite positive JSON number whose inverse is finite too; booleans (which bridge to NSNumber) are rejected.
    static func positive(_ v: Any?) -> Double? {
        guard let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
        let d = n.doubleValue
        return usable(d) ? d : nil
    }

    /// True for a rate that can be used and inverted: finite, positive and not so small that 1/rate overflows.
    static func usable(_ d: Double) -> Bool { d.isFinite && d > 0 && (1 / d).isFinite }

    // MARK: Freshness

    func isFresh(_ date: Date, ttl: Double) -> Bool {
        let age = now().timeIntervalSince(date)
        return age >= 0 && age < ttl
    }

    /// Whole nanoseconds for a deadline; negative or NaN is 0 and anything past UInt64 is clamped to its maximum.
    static func nanos(_ seconds: Double) -> UInt64 {
        guard seconds > 0 else { return 0 }
        let n = seconds * 1e9
        return n >= Double(UInt64.max) ? UInt64.max : UInt64(n)
    }

    func staleOrThrow(_ cached: RateTable?, _ what: String) throws -> RateTable {
        guard var c = cached else { throw RatesError.unavailable("No \(what) rates: network unavailable and nothing cached") }
        c.stale = true; c.staleCodes = nil
        return c
    }

    /// Runs `op` with a deadline; nil when the deadline passes first.
    func withDeadline<T: Sendable>(_ seconds: Double, _ op: @escaping @Sendable () async -> T) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { await op() }
            group.addTask { try? await Task.sleep(nanoseconds: Self.nanos(seconds)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    /// Runs `op` but returns nil once `seconds` pass, even when `op` ignores cancellation; a late result is discarded.
    func withHardDeadline<T: Sendable>(_ seconds: Double, _ op: @escaping @Sendable () async -> T?) async -> T? {
        await withCheckedContinuation { (cont: CheckedContinuation<T?, Never>) in
            let done = Box(false)
            let finish: @Sendable (T?) -> Void = { value in
                var first = false
                done.update { if !$0 { $0 = true; first = true } }
                if first { cont.resume(returning: value) }
            }
            let work = Task { finish(await op()) }
            Task {
                try? await Task.sleep(nanoseconds: Self.nanos(seconds))
                work.cancel()
                finish(nil)
            }
        }
    }

    // MARK: Cache files

    private func decoder() -> JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }

    func readCache(_ name: String) -> RateTable? {
        guard let data = try? Data(contentsOf: dataDir.appendingPathComponent(name)) else { return nil }
        guard var t = try? decoder().decode(RateTable.self, from: data) else { return nil }
        t.rates = t.rates.filter { Self.usable($0.value) }
        t.stamps = t.stamps?.filter { t.rates[$0.key] != nil }
        return t.rates.isEmpty ? nil : t
    }

    /// Writes a cache file and records a failed write so a forced refresh can report it.
    func writeCache(_ table: RateTable, _ name: String) {
        var t = table; t.stale = false; t.staleCodes = nil
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = [.sortedKeys]
        guard let data = try? enc.encode(t) else { cacheWriteFailed.set(true); return }
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        do { try data.write(to: dataDir.appendingPathComponent(name), options: .atomic) } catch { cacheWriteFailed.set(true) }
    }

    // MARK: Locking

    /// Runs `body` under an flock on a data-directory lockfile, polling because flock has no timeout; nil after `lockWait`.
    func withLock<T>(_ name: String, _ body: () -> T) -> T? {
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        let fd = open(dataDir.appendingPathComponent(name).path, O_CREAT | O_RDWR | O_CLOEXEC, 0o644)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        let end = Date().addingTimeInterval(lockWait)
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK, Date() < end else { return nil }
            usleep(10_000)
        }
        defer { flock(fd, LOCK_UN) }
        return body()
    }

    // MARK: Background refresh

    /// Takes the exclusive claim held for the whole of a refresh run: an fd to release, -1 when no claim file can be opened, nil when another refresh holds it.
    func claimRefresh() -> Int32? {
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        let fd = open(dataDir.appendingPathComponent(".refresh.run").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o644)
        guard fd >= 0 else { return -1 }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { close(fd); return nil }
        return fd
    }

    func releaseRefresh(_ fd: Int32) {
        guard fd >= 0 else { return }
        flock(fd, LOCK_UN); close(fd)
    }

    /// True while another process holds the refresh claim.
    private func refreshRunning() -> Bool {
        guard let fd = claimRefresh() else { return true }
        releaseRefresh(fd)
        return false
    }

    /// Launches the detached refresher unless one is running, was started within the backoff window, or another process holds the spawn lock.
    func spawnRefreshIfDue() {
        guard let launcher = refreshLauncher else { return }
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        let fd = open(dataDir.appendingPathComponent(".refresh.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o644)
        guard fd >= 0 else { return }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { return }
        defer { flock(fd, LOCK_UN) }
        guard !refreshRunning() else { return }
        let file = dataDir.appendingPathComponent(".lastattempt")
        let t = now().timeIntervalSince1970
        if let s = try? String(contentsOf: file, encoding: .utf8), let last = Double(s.trimmingCharacters(in: .whitespacesAndNewlines)),
           t - last >= 0, t - last < Self.backoff { return }
        Self.spawnFailed.set(false)
        launcher()
        guard !Self.spawnFailed.get() else { return }
        try? String(t).write(to: file, atomically: true, encoding: .utf8)
    }

    /// Set by a launcher whose spawn did not start a process, so no backoff is recorded for it.
    private static let spawnFailed = Box(false)
    static func noteSpawnFailure() { spawnFailed.set(true) }

    /// Spawns this binary with `--refresh`; nil under tests and inside the refresher itself, where refreshes run in-process.
    public static func defaultLauncher() -> (@Sendable () -> Void)? {
        let args = CommandLine.arguments
        guard let exe = executablePath() ?? args.first, !args.contains("--refresh"),
              ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
              !exe.contains("xctest") else { return nil }
        return { if !spawnDetached(exe) { noteSpawnFailure() } }
    }

    /// This program's path; `Bundle.main` gives the same but takes about half a millisecond to load.
    static func executablePath() -> String? {
        var size = UInt32(MAXPATHLEN)
        var buffer = [CChar](repeating: 0, count: Int(size))
        guard _NSGetExecutablePath(&buffer, &size) == 0 else { return nil }
        return String(bytes: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), encoding: .utf8)
    }

    /// posix_spawn into a new session with stdio on /dev/null so Alfred killing the parent leaves the refresh running.
    @discardableResult static func spawnDetached(_ exe: String) -> Bool {
        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT))
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
        let argv: [UnsafeMutablePointer<CChar>?] = [strdup(exe), strdup("--refresh"), nil]
        defer { argv.forEach { free($0) } }
        var pid = pid_t()
        let rc = posix_spawn(&pid, exe, &actions, &attr, argv, environ)
        posix_spawn_file_actions_destroy(&actions)
        posix_spawnattr_destroy(&attr)
        return rc == 0
    }
}

/// A lock-protected value shared between concurrent tasks.
final class Box<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T
    init(_ value: T) { self.value = value }
    func get() -> T { lock.lock(); defer { lock.unlock() }; return value }
    func set(_ new: T) { lock.lock(); value = new; lock.unlock() }
    func update(_ change: (inout T) -> Void) { lock.lock(); change(&value); lock.unlock() }
}
