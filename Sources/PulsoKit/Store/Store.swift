import Foundation
import SQLite3

public struct Project: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var source: URL
    public var info: MediaInfo
    public var created: Date
}

/// SQLite library. Each pipeline stage is one row holding its result and a fingerprint of what produced it.
public final class Store: @unchecked Sendable {
    private var db: OpaquePointer?
    private let lock = NSLock()
    public let home: URL
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    public init(home: URL = Paths.home) throws {
        self.home = home
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard sqlite3_open(home.appending(path: "library.sqlite").path, &db) == SQLITE_OK else { throw PulsoError("Could not open the PULSO library") }
        sqlite3_busy_timeout(db, 5000)
        try exec("PRAGMA journal_mode=WAL")
        try exec("PRAGMA foreign_keys=ON")
        try exec("CREATE TABLE IF NOT EXISTS projects(id TEXT PRIMARY KEY, title TEXT NOT NULL, source TEXT NOT NULL UNIQUE, info BLOB NOT NULL, created REAL NOT NULL, opened REAL NOT NULL, deleted REAL)")
        try exec("CREATE TABLE IF NOT EXISTS stages(project TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE, stage TEXT NOT NULL, fingerprint TEXT NOT NULL, result BLOB NOT NULL, updated REAL NOT NULL, PRIMARY KEY(project, stage))")
        try exec("PRAGMA user_version=1")
    }
    deinit { sqlite3_close(db) }

    private func exec(_ sql: String, _ args: [Any] = []) throws { _ = try query(sql, args) }
    @discardableResult private func query(_ sql: String, _ args: [Any] = []) throws -> [[Any?]] {
        try lock.withLock {
            var st: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { throw PulsoError("Library error: \(String(cString: sqlite3_errmsg(db)))") }
            defer { sqlite3_finalize(st) }
            for (i, a) in args.enumerated() {
                let n = Int32(i + 1)
                switch a {
                case let v as String: sqlite3_bind_text(st, n, v, -1, Self.transient)
                case let v as Double: sqlite3_bind_double(st, n, v)
                case let v as Data: _ = v.withUnsafeBytes { sqlite3_bind_blob(st, n, $0.baseAddress, Int32(v.count), Self.transient) }
                default: sqlite3_bind_null(st, n)
                }
            }
            var rows: [[Any?]] = []
            while true {
                let rc = sqlite3_step(st)
                if rc == SQLITE_DONE { return rows }
                guard rc == SQLITE_ROW else { throw PulsoError("Library error: \(String(cString: sqlite3_errmsg(db)))") }
                rows.append((0..<sqlite3_column_count(st)).map { c in
                    switch sqlite3_column_type(st, c) {
                    case SQLITE_TEXT: String(cString: sqlite3_column_text(st, c))
                    case SQLITE_FLOAT, SQLITE_INTEGER: sqlite3_column_double(st, c)
                    case SQLITE_BLOB: Data(bytes: sqlite3_column_blob(st, c), count: Int(sqlite3_column_bytes(st, c)))
                    default: nil
                    }
                })
            }
        }
    }

    /// Reopens the project for this file if there is one. The original is referenced, never moved or copied.
    public func project(for source: URL, title: String? = nil, info: MediaInfo) throws -> Project {
        let path = source.standardizedFileURL.path, now = Date()
        try exec("INSERT INTO projects(id,title,source,info,created,opened) VALUES(?,?,?,?,?,?) ON CONFLICT(source) DO UPDATE SET info=excluded.info, opened=excluded.opened, deleted=NULL",
                 [UUID().uuidString.lowercased(), title ?? source.deletingPathExtension().lastPathComponent, path, try JSONEncoder().encode(info), now.timeIntervalSince1970, now.timeIntervalSince1970])
        return try projects(where: "source=?", [path])[0]
    }
    public func projects() throws -> [Project] { try projects(where: "deleted IS NULL", []) }
    /// Projects taken off the list. They can be put back.
    public func hidden() throws -> [Project] { try projects(where: "deleted IS NOT NULL", []) }
    public func restore(_ p: Project) throws { try exec("UPDATE projects SET deleted=NULL WHERE id=?", [p.id]) }
    private func projects(where w: String, _ args: [Any]) throws -> [Project] {
        try query("SELECT id,title,source,info,created FROM projects WHERE \(w) ORDER BY opened DESC", args).map {
            Project(id: $0[0] as! String, title: $0[1] as! String, source: URL(fileURLWithPath: $0[2] as! String), info: try JSONDecoder().decode(MediaInfo.self, from: $0[3] as! Data), created: Date(timeIntervalSince1970: $0[4] as! Double))
        }
    }
    /// Hides a project from the library. Nothing on disk is removed, and importing the same file again brings it back.
    public func hide(_ p: Project) throws { try exec("UPDATE projects SET deleted=? WHERE id=?", [Date().timeIntervalSince1970, p.id]) }
    public func folder(_ p: Project) throws -> URL {
        let u = home.appending(path: "projects/\(p.id)"); try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u
    }

    public func load<T: Decodable>(_ type: T.Type, _ p: Project, _ stage: String, fingerprint: String? = nil) throws -> T? {
        guard let r = try query("SELECT fingerprint,result FROM stages WHERE project=? AND stage=?", [p.id, stage]).first, fingerprint == nil || r[0] as? String == fingerprint, let d = r[1] as? Data else { return nil }
        return try? JSONDecoder().decode(T.self, from: d) // an older format counts as not done yet
    }
    public func save<T: Encodable>(_ v: T, _ p: Project, _ stage: String, fingerprint: String) throws {
        try exec("INSERT OR REPLACE INTO stages VALUES(?,?,?,?,?)", [p.id, stage, fingerprint, try JSONEncoder().encode(v), Date().timeIntervalSince1970])
    }
}
