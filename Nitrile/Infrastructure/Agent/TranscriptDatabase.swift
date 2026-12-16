import Foundation
import SQLite3

struct TranscriptPage {
    static let size = 30
    static let window = 150
    var messages: [ChatMessage] = []
    var start = 0
    var total = 0
    var end: Int { start + messages.count }
    var older: Bool { start > 0 }
    var newer: Bool { end < total }
}

// Each owner uses its own connection off the main actor. Positions are dense
// and one-based in SQLite, so even the last page needs no OFFSET scan.
final class TranscriptDatabase {
    private let db: OpaquePointer
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    // Only SQLite's internal integer key is interpolated into queries. Project
    // data (including arbitrary CLI session IDs) is bound as parameters.
    private var key: Int64 = 0

    // Initialize both tables without inventing a conversation for a new project.
    static func prepare(at url: URL) throws {
        _ = try TranscriptDatabase(url)
    }

    private init(_ url: URL) throws {
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOFOLLOW
        let path = try Self.sqlitePath(url)
        guard sqlite3_open_v2(path, &handle, flags, nil) == SQLITE_OK, let handle else {
            sqlite3_close(handle)
            throw AgentError(String(localized: "Could not open chat history."))
        }
        db = handle
        encoder.outputFormatting = .sortedKeys
        sqlite3_busy_timeout(db, 1500)
        try execute("""
            PRAGMA trusted_schema = OFF;
            PRAGMA foreign_keys = ON;
            CREATE TABLE IF NOT EXISTS conversations (
                key INTEGER PRIMARY KEY AUTOINCREMENT,
                provider TEXT NOT NULL,
                conversation_id TEXT NOT NULL,
                modified REAL NOT NULL DEFAULT 0,
                synced INTEGER,
                revision INTEGER NOT NULL DEFAULT 0,
                UNIQUE(provider, conversation_id)
            );
            CREATE TABLE IF NOT EXISTS messages (
                conversation INTEGER NOT NULL REFERENCES conversations(key) ON DELETE CASCADE,
                position INTEGER NOT NULL,
                body BLOB NOT NULL,
                PRIMARY KEY(conversation, position)
            ) WITHOUT ROWID;
            """)
    }

    convenience init(_ url: URL, provider: AgentProvider, id: String) throws {
        try self.init(url)
        func find() throws -> Int64? {
            try statement("SELECT key FROM conversations WHERE provider = ? AND conversation_id = ?") { query in
                try bind(provider.rawValue, to: query, at: 1)
                try bind(id, to: query, at: 2)
                switch sqlite3_step(query) {
                case SQLITE_ROW: return sqlite3_column_int64(query, 0)
                case SQLITE_DONE: return nil
                default: throw error
                }
            }
        }
        if let existing = try find() {
            key = existing
        } else {
            key = try transaction {
                if let existing = try find() { return existing }
                return try statement("INSERT INTO conversations(provider, conversation_id) VALUES (?, ?)") { query in
                    try bind(provider.rawValue, to: query, at: 1)
                    try bind(id, to: query, at: 2)
                    guard sqlite3_step(query) == SQLITE_DONE else { throw error }
                    return sqlite3_last_insert_rowid(db)
                }
            }
        }
    }

    // SQLite NOFOLLOW checks parent components too. Resolve macOS aliases
    // such as /var -> /private/var, without following a database symlink.
    private static func sqlitePath(_ file: URL) throws -> String {
        guard let parent = realpath(file.deletingLastPathComponent().path, nil) else {
            throw CocoaError(.fileNoSuchFile)
        }
        defer { free(parent) }
        return String(cString: parent) + "/" + file.lastPathComponent
    }

    private func bind(_ value: String, to query: OpaquePointer, at index: Int32) throws {
        let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        guard sqlite3_bind_text(query, index, value, Int32(value.utf8.count), copy) == SQLITE_OK else { throw error }
    }

    func modified() throws -> Date {
        try statement("SELECT modified FROM conversations WHERE key = \(key)") { query in
            guard sqlite3_step(query) == SQLITE_ROW else { throw error }
            return Date(timeIntervalSince1970: sqlite3_column_double(query, 0))
        }
    }

    func remove() throws {
        try execute("DELETE FROM conversations WHERE key = \(key)")
    }

    deinit { sqlite3_close(db) }

    private var error: AgentError { AgentError(String(cString: sqlite3_errmsg(db))) }

    private func execute(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw error }
    }

    private func statement<T>(_ sql: String, _ work: (OpaquePointer) throws -> T) throws -> T {
        var query: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK, let query else { throw error }
        defer { sqlite3_finalize(query) }
        return try work(query)
    }

    private func integer(_ sql: String) throws -> Int {
        try statement(sql) { query in
            guard sqlite3_step(query) == SQLITE_ROW else { throw error }
            return Int(sqlite3_column_int64(query, 0))
        }
    }

    private func transaction<T>(_ begin: String = "BEGIN IMMEDIATE", _ work: () throws -> T) throws -> T {
        try execute(begin)
        do {
            let value = try work()
            try execute("COMMIT")
            return value
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    func page(before: Int? = nil, after: Int? = nil, limit: Int = TranscriptPage.size) throws -> TranscriptPage {
        try transaction("BEGIN") {
            let total = try integer("SELECT coalesce(max(position), 0) FROM messages WHERE conversation = \(key)")
            let start = max(0, min(total, after ?? (min(before ?? total, total) - limit)))
            return try statement("SELECT body FROM messages WHERE conversation = \(key) AND position > ? ORDER BY position LIMIT ?") { query in
                sqlite3_bind_int64(query, 1, Int64(start))
                sqlite3_bind_int64(query, 2, Int64(min(limit, max(0, (before ?? total) - start))))
                var page = TranscriptPage(start: start, total: total)
                while true {
                    switch sqlite3_step(query) {
                    case SQLITE_ROW:
                        guard let ptr = sqlite3_column_blob(query, 0) else { throw error }
                        let data = Data(bytes: ptr, count: Int(sqlite3_column_bytes(query, 0)))
                        page.messages.append(try decoder.decode(ChatMessage.self, from: data))
                    case SQLITE_DONE: return page
                    default: throw error
                    }
                }
            }
        }
    }

    private func insert(_ messages: [ChatMessage], staging: Bool = false) throws {
        let count = staging ? 0 : try integer("SELECT coalesce(max(position), 0) FROM messages WHERE conversation = \(key)")
        let sql = staging ? "INSERT INTO incoming(body) VALUES (?)"
            : "INSERT INTO messages(body, conversation, position) VALUES (?, \(key), ?)"
        try statement(sql) { query in
            for (index, message) in messages.enumerated() {
                if !staging { sqlite3_bind_int64(query, 2, Int64(count + index + 1)) }
                let data = try encoder.encode(message)
                try data.withUnsafeBytes { bytes in
                    guard sqlite3_bind_blob(query, 1, bytes.baseAddress, Int32(bytes.count), nil) == SQLITE_OK,
                          sqlite3_step(query) == SQLITE_DONE else { throw error }
                    sqlite3_reset(query)
                    sqlite3_clear_bindings(query)
                }
            }
        }
    }

    private func touch(_ date: Date = Date(), synced: Int? = nil) throws {
        let marker = synced.map(String.init) ?? "NULL"
        try execute("""
            UPDATE conversations SET modified = \(date.timeIntervalSince1970), synced = \(marker),
                revision = revision + 1 WHERE key = \(key)
            """)
    }

    func append(_ messages: [ChatMessage]) throws {
        try transaction {
            try insert(messages)
            try touch()
        }
    }

    // Copy the previous per-session SQLite rows directly, without decoding a
    // large transcript. Only retire legacy files after this transaction commits.
    func migrate(from file: URL) throws -> Bool {
        let date = try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? Date()
        let sqlite = file.pathExtension == "sqlite"
        if sqlite {
            try statement("ATTACH DATABASE ? AS legacy") { query in
                try bind(Self.sqlitePath(file), to: query, at: 1)
                guard sqlite3_step(query) == SQLITE_DONE else { throw error }
            }
        }
        defer { if sqlite { try? execute("DETACH DATABASE legacy") } }
        return try transaction {
            guard try revision() == 0 else { return false }
            if sqlite {
                try execute("""
                    INSERT INTO messages(conversation, position, body)
                    SELECT \(key), position, body FROM legacy.messages
                    """)
            } else {
                try insert(decoder.decode([ChatMessage].self, from: Data(contentsOf: file)))
            }
            try touch(date)
            return true
        }
    }

    private func revision() throws -> Int {
        try integer("SELECT coalesce((SELECT revision FROM conversations WHERE key = \(key)), -1)")
    }

    // A turn written to this session invalidates staging. Other sessions in the
    // same project remain independent.
    private var version = 0

    func beginSync(updated: Int) throws -> Bool {
        version = try revision()
        guard version >= 0 else { return false }
        if updated > 0, try integer("SELECT coalesce(synced, -1) FROM conversations WHERE key = \(key)") == updated { return false }
        try execute("PRAGMA temp_store = FILE")
        try execute("CREATE TEMP TABLE incoming (position INTEGER PRIMARY KEY, body BLOB NOT NULL)")
        return true
    }

    func stage(_ messages: [ChatMessage]) throws {
        try insert(messages, staging: true)
    }

    func finishSync(updated: Int) throws -> Bool {
        try transaction {
            try Task.checkCancellation()
            guard try revision() == version,
                  try integer("SELECT EXISTS(SELECT 1 FROM incoming)") == 1 else { return false }
            try execute("""
                INSERT INTO messages(conversation, position, body)
                SELECT \(key), (SELECT max(position) FROM incoming) + 1 - position, body
                FROM incoming WHERE true ORDER BY position DESC
                ON CONFLICT(conversation, position) DO UPDATE SET body = excluded.body WHERE messages.body != excluded.body;
                DELETE FROM messages WHERE conversation = \(key) AND position > (SELECT max(position) FROM incoming);
                """)
            try touch(synced: updated)
            return true
        }
    }
}
