import Foundation
import SQLite3

public struct StoreError: LocalizedError {
    public let errorDescription: String?
}

/// Entries in one SQLite file. The phone and the Mac use the same store: the phone reads `unsent`, the Mac reads `waiting`.
public final class Store: @unchecked Sendable {
    private var db: OpaquePointer?
    private let lock = NSRecursiveLock()
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(url: URL?) throws {
        if let url { try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true) }
        guard sqlite3_open(url?.path ?? ":memory:", &db) == SQLITE_OK else { throw failure() }
        sqlite3_busy_timeout(db, 5000)
        try run("PRAGMA journal_mode=WAL")
        try run("""
            CREATE TABLE IF NOT EXISTS entries(
                id TEXT PRIMARY KEY, ends REAL NOT NULL, state TEXT NOT NULL, version INTEGER NOT NULL,
                rev INTEGER NOT NULL, unsent INTEGER NOT NULL, json BLOB NOT NULL)
            """)
        try run("CREATE INDEX IF NOT EXISTS entries_ends ON entries(ends)")
        try run("CREATE INDEX IF NOT EXISTS entries_rev ON entries(rev)")
        try run("""
            CREATE TABLE IF NOT EXISTS uses(device TEXT NOT NULL, app TEXT NOT NULL, starts REAL NOT NULL, ends REAL NOT NULL,
                rev INTEGER NOT NULL, PRIMARY KEY(device, app, starts)) WITHOUT ROWID
            """)
        try run("CREATE INDEX IF NOT EXISTS uses_starts ON uses(starts)")
        try run("CREATE INDEX IF NOT EXISTS uses_rev ON uses(rev)")
        try run("CREATE TABLE IF NOT EXISTS facts(name TEXT PRIMARY KEY, value BLOB NOT NULL)")
    }

    deinit { sqlite3_close(db) }

    // MARK: Entries

    public func save(_ entry: Entry, unsent: Bool = false) throws {
        lock.lock(); defer { lock.unlock() }
        let next = try revision() + 1
        try run("""
            INSERT INTO entries(id, ends, state, version, rev, unsent, json) VALUES(?,?,?,?,?,?,?)
            ON CONFLICT(id) DO UPDATE SET ends=excluded.ends, state=excluded.state, version=excluded.version,
                rev=excluded.rev, unsent=excluded.unsent, json=excluded.json
            """, entry.id.uuidString, entry.end.timeIntervalSince1970, entry.deleted ? "deleted" : entry.state.rawValue,
                 entry.version, next, unsent ? 1 : 0, try encoder.encode(entry))
    }

    public func entry(_ id: UUID) throws -> Entry? {
        try entries("SELECT json FROM entries WHERE id=?", id.uuidString).first
    }

    /// Entries that end within the range, oldest first.
    public func entries(from start: Date, to end: Date) throws -> [Entry] {
        try entries("SELECT json FROM entries WHERE ends>? AND ends<=? AND state<>'deleted' ORDER BY ends",
                    start.timeIntervalSince1970, end.timeIntervalSince1970)
    }

    public func all() throws -> [Entry] {
        try entries("SELECT json FROM entries WHERE state<>'deleted' ORDER BY ends")
    }

    public func waiting() throws -> [Entry] { try entries("SELECT json FROM entries WHERE state='waiting' ORDER BY ends") }

    public func unsent(limit: Int = 200) throws -> [Entry] {
        try entries("SELECT json FROM entries WHERE unsent=1 ORDER BY ends LIMIT ?", limit)
    }

    public func changed(since rev: Int, limit: Int = 200) throws -> (entries: [Entry], rev: Int) {
        lock.lock(); defer { lock.unlock() }
        let found = try entries("SELECT json FROM entries WHERE rev>? ORDER BY rev LIMIT ?", rev, limit)
        guard let last = found.last else { return ([], rev) }
        return (found, try number("SELECT rev FROM entries WHERE id=?", last.id.uuidString))
    }

    /// The other side has these versions. An entry changed since keeps its flag.
    public func markSent(_ sent: [Entry]) throws {
        lock.lock(); defer { lock.unlock() }
        for entry in sent {
            try run("UPDATE entries SET unsent=0 WHERE id=? AND version=?", entry.id.uuidString, entry.version)
        }
    }

    public func markAllUnsent() throws { try run("UPDATE entries SET unsent=1") }

    public func revision() throws -> Int { try number("SELECT COALESCE(MAX(rev),0) FROM entries") }

    /// Takes an entry from the phone. Repeats and older versions change nothing.
    public func accept(_ entry: Entry) throws {
        lock.lock(); defer { lock.unlock() }
        if let known = try self.entry(entry.id), known.version >= entry.version { return }
        try save(entry)
    }

    /// Takes a sorted entry from the Mac unless this side changed it meanwhile. Returns whether it was taken.
    @discardableResult
    public func merge(_ entry: Entry) throws -> Bool {
        lock.lock(); defer { lock.unlock() }
        if let known = try self.entry(entry.id), known.version > entry.version || known == entry { return false }
        try save(entry)
        return true
    }

    /// Stores what sorting produced, unless the entry changed while it ran.
    public func finish(_ entry: Entry) throws {
        lock.lock(); defer { lock.unlock() }
        guard let known = try self.entry(entry.id), known.version == entry.version, !known.deleted, !known.edited else { return }
        try save(entry)
    }

    // MARK: Screen Time

    /// Ones already known change nothing, so a whole file can be handed over every time.
    public func save(_ uses: [AppUse]) throws {
        lock.lock(); defer { lock.unlock() }
        try run("BEGIN IMMEDIATE")
        do {
            var next = try number("SELECT COALESCE(MAX(rev),0) FROM uses")
            for use in uses {
                next += 1
                try run("""
                    INSERT INTO uses VALUES(?,?,?,?,?) ON CONFLICT(device, app, starts) DO UPDATE SET ends=excluded.ends, rev=excluded.rev
                    WHERE uses.ends<>excluded.ends
                    """, use.device.rawValue, use.app, use.start.timeIntervalSince1970, use.end.timeIntervalSince1970, next)
            }
            try run("COMMIT")
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }

    public func uses(from start: Date, to end: Date) throws -> [AppUse] {
        try uses("SELECT device, app, starts, ends, rev FROM uses WHERE ends>? AND starts<? ORDER BY starts", start.timeIntervalSince1970, end.timeIntervalSince1970).map(\.0)
    }

    public func uses(since rev: Int, limit: Int = 4000) throws -> (uses: [AppUse], rev: Int) {
        let found = try uses("SELECT device, app, starts, ends, rev FROM uses WHERE rev>? ORDER BY rev LIMIT ?", rev, limit)
        return (found.map(\.0), found.last?.1 ?? rev)
    }

    private func uses(_ sql: String, _ values: Any...) throws -> [(AppUse, Int)] {
        lock.lock(); defer { lock.unlock() }
        let row = try prepare(sql, values)
        defer { sqlite3_finalize(row) }
        var found = [(AppUse, Int)]()
        while true {
            switch sqlite3_step(row) {
            case SQLITE_ROW:
                guard let device = AppUse.Device(rawValue: String(cString: sqlite3_column_text(row, 0))) else { continue }
                found.append((AppUse(device: device, app: String(cString: sqlite3_column_text(row, 1)), start: Date(timeIntervalSince1970: sqlite3_column_double(row, 2)),
                                     end: Date(timeIntervalSince1970: sqlite3_column_double(row, 3))), Int(sqlite3_column_int64(row, 4))))
            case SQLITE_DONE: return found
            default: throw failure()
            }
        }
    }

    // MARK: Facts

    public func set<T: Encodable>(_ name: String, _ value: T) throws {
        try run("INSERT INTO facts VALUES(?,?) ON CONFLICT(name) DO UPDATE SET value=excluded.value", name, try encoder.encode(value))
    }

    public func fact<T: Decodable>(_ name: String, _ type: T.Type = T.self) -> T? {
        lock.lock(); defer { lock.unlock() }
        guard let row = try? prepare("SELECT value FROM facts WHERE name=?", [name]) else { return nil }
        defer { sqlite3_finalize(row) }
        guard sqlite3_step(row) == SQLITE_ROW else { return nil }
        return try? decoder.decode(T.self, from: blob(row))
    }

    // MARK: SQLite

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private func failure() -> StoreError { StoreError(errorDescription: "Storage: " + String(cString: sqlite3_errmsg(db))) }

    private func prepare(_ sql: String, _ values: [Any]) throws -> OpaquePointer? {
        var row: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &row, nil) == SQLITE_OK else { throw failure() }
        for (i, value) in values.enumerated() {
            let at = Int32(i + 1)
            switch value {
            case let value as String: sqlite3_bind_text(row, at, value, -1, Self.transient)
            case let value as Int: sqlite3_bind_int64(row, at, Int64(value))
            case let value as Double: sqlite3_bind_double(row, at, value)
            case let value as Data: _ = value.withUnsafeBytes { sqlite3_bind_blob(row, at, $0.baseAddress, Int32(value.count), Self.transient) }
            default: preconditionFailure("Unsupported value")
            }
        }
        return row
    }

    private func run(_ sql: String, _ values: Any...) throws {
        lock.lock(); defer { lock.unlock() }
        let row = try prepare(sql, values)
        defer { sqlite3_finalize(row) }
        let status = sqlite3_step(row)
        guard status == SQLITE_DONE || status == SQLITE_ROW else { throw failure() }
    }

    private func number(_ sql: String, _ values: Any...) throws -> Int {
        lock.lock(); defer { lock.unlock() }
        let row = try prepare(sql, values)
        defer { sqlite3_finalize(row) }
        return sqlite3_step(row) == SQLITE_ROW ? Int(sqlite3_column_int64(row, 0)) : 0
    }

    private func entries(_ sql: String, _ values: Any...) throws -> [Entry] {
        lock.lock(); defer { lock.unlock() }
        let row = try prepare(sql, values)
        defer { sqlite3_finalize(row) }
        var found = [Entry]()
        while true {
            switch sqlite3_step(row) {
            case SQLITE_ROW: found.append(try decoder.decode(Entry.self, from: blob(row)))
            case SQLITE_DONE: return found
            default: throw failure()
            }
        }
    }

    private func blob(_ row: OpaquePointer?) -> Data {
        guard let bytes = sqlite3_column_blob(row, 0) else { return Data() }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(row, 0)))
    }
}
