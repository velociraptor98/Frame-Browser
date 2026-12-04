import Foundation
import OSLog
import SQLite3
import Synchronization

/// A page in the History list: one for each page and day, with that day's latest visit.
nonisolated struct HistoryEntry: Identifiable, Equatable, Sendable {
    let url: URL
    let title: String
    let date: Date

    var id: String { "\(date.timeIntervalSince1970) \(url.absoluteString)" }
}

/// The pages visited in normal windows, kept for a year. Private windows have none.
///
/// In SQLite, on a queue of its own: changes are made in the order they were asked for, and
/// searching a long history doesn't hold up the window. Each visit is a row of `visits`, which the
/// History list reads by day; `pages` has one row for each address, which the address field searches
/// as it is typed in, so that a year of visits doesn't have to be gone through for each key.
nonisolated final class History: @unchecked Sendable {
    static let shared = History(
        // The test host is the app itself, which mustn't add to the user's history.
        file: AppSettings.isTestHost ? nil : .applicationSupportDirectory.appending(path: "Frame/History.sqlite"))

    /// How long a visit is kept.
    static let keepsFor: TimeInterval = 365 * 24 * 60 * 60

    private let queue = DispatchQueue(label: "Frame.History", qos: .utility)
    /// `nil` if it couldn't be opened; then nothing is kept.
    private var db: OpaquePointer?
    /// The latest search from the address field. Older ones still waiting are skipped: they have
    /// been typed past.
    private let latestSuggestions = Mutex(0)

    /// - Parameter file: `nil` keeps it in memory, for as long as it exists.
    init(file: URL?) {
        db = Self.open(file)
        // Not in the way of the launch.
        queue.async {
            self.migrate()
            self.execute("DELETE FROM visits WHERE date < ?", .real(Date.now.timeIntervalSince1970 - Self.keepsFor))
            if sqlite3_changes(self.db) > 0 { self.rebuildPages() }
        }
    }

    deinit { sqlite3_close_v2(db) }

    // MARK: Changing

    /// Pages that can't be opened again, such as plain HTTP ones, aren't kept; nor are user names
    /// and passwords in addresses.
    func record(_ url: URL, title: String, at date: Date = .now) {
        guard let address = SavedTab.address(url)?.absoluteString else { return }
        queue.async {
            self.transaction {
                $0.execute("INSERT INTO visits (url, title, date) VALUES (?, ?, ?)", .text(address), .text(title), .real(date.timeIntervalSince1970))
                $0.execute(
                    """
                    INSERT INTO pages (url, title, visits, last) VALUES (?1, ?2, 1, ?3)
                    ON CONFLICT (url) DO UPDATE SET visits = visits + 1, last = MAX(last, ?3),
                        title = CASE WHEN ?2 = '' THEN title ELSE ?2 END
                    """, .text(address), .text(title), .real(date.timeIntervalSince1970))
            }
        }
    }

    /// The title of the page's latest visit, which a page often has only once it has loaded.
    func setTitle(_ title: String, of url: URL) {
        guard !title.isEmpty, let address = SavedTab.address(url)?.absoluteString else { return }
        queue.async {
            self.transaction {
                $0.execute("UPDATE visits SET title = ? WHERE id = (SELECT MAX(id) FROM visits WHERE url = ?)", .text(title), .text(address))
                $0.execute("UPDATE pages SET title = ? WHERE url = ?", .text(title), .text(address))
            }
        }
    }

    /// Every visit to the page.
    func remove(_ url: URL) async {
        await run { history in
            history.transaction {
                $0.execute("DELETE FROM visits WHERE url = ?", .text(url.absoluteString))
                $0.execute("DELETE FROM pages WHERE url = ?", .text(url.absoluteString))
            }
            history.erase()
        }
    }

    /// - Parameter date: `.distantPast` for everything.
    func remove(since date: Date) async {
        await run { history in
            history.transaction {
                $0.execute("DELETE FROM visits WHERE date >= ?", .real(date.timeIntervalSince1970))
                $0.rebuildPages()
            }
            history.erase()
        }
    }

    /// What was removed is overwritten as it goes (`secure_delete`), but the log of changes keeps
    /// copies of the pages as they were until it is folded back in and emptied.
    private func erase() {
        sqlite3_exec(db, "PRAGMA wal_checkpoint(TRUNCATE)", nil, nil, nil)
    }

    private func rebuildPages() {
        // With MAX the only one of its kind, SQLite takes the title from the latest visit.
        execute("DELETE FROM pages")
        execute("INSERT INTO pages (url, title, visits, last) SELECT url, title, COUNT(*), MAX(date) FROM visits GROUP BY url")
    }

    /// `pages` came after the first version, which only had `visits`.
    private func migrate() {
        let version = query("PRAGMA user_version") { Int(sqlite3_column_int($0.statement, 0)) }.first ?? 0
        guard version < 1 else { return }
        transaction { $0.rebuildPages() }
        execute("PRAGMA user_version = 1")
    }

    // MARK: Reading

    /// Newest first. Matches what the title or the address contains, ignoring case.
    func entries(matching search: String = "", limit: Int = 1000) async -> [HistoryEntry] {
        await run { history in
            let search = search.trimmingCharacters(in: .whitespaces)
            // Without a search, only the latest visits need grouping: enough for the list, using the index.
            let source = search.isEmpty ? "(SELECT * FROM visits ORDER BY date DESC LIMIT ?3)" : "visits"
            return history.query(
                """
                SELECT url, title, MAX(date) FROM \(source)
                WHERE url LIKE ?1 ESCAPE '\\' OR title LIKE ?1 ESCAPE '\\'
                GROUP BY url, date(date, 'unixepoch', 'localtime')
                ORDER BY MAX(date) DESC LIMIT ?2
                """, [.text("%" + Self.escaped(search) + "%"), .int(limit), .int(limit * 20)], row: Self.entry)
        }
    }

    /// Pages for the address field, best first: those whose site starts with what was typed, then
    /// those visited most, recent visits counting for more. Each word typed must be in the title or
    /// the address. Empty if a newer search came before this one could start.
    func suggestions(for text: String, limit: Int = 5) async -> [HistoryEntry] {
        let words = text.split(whereSeparator: \.isWhitespace).prefix(5).map { Self.escaped(String($0)) }
        guard !words.isEmpty else { return [] }
        let request = latestSuggestions.withLock { latest in
            latest += 1
            return latest
        }
        return await run { history in
            guard history.latestSuggestions.withLock({ $0 }) == request else { return [] }
            let now = Date.now.timeIntervalSince1970, day = 24.0 * 60 * 60
            var values: [Value] = [
                .text("https://\(words[0])%"), .text("https://www.\(words[0])%"),
                .real(now - 4 * day), .real(now - 14 * day), .real(now - 90 * day), .int(limit),
            ]
            var conditions: [String] = []
            for word in words {
                values.append(.text("%\(word)%"))
                let position = values.count
                conditions.append("(url LIKE ?\(position) ESCAPE '\\' OR title LIKE ?\(position) ESCAPE '\\')")
            }
            return history.query(
                """
                SELECT url, title, last FROM pages
                WHERE \(conditions.joined(separator: " AND "))
                ORDER BY (url LIKE ?1 ESCAPE '\\' OR url LIKE ?2 ESCAPE '\\') DESC,
                    visits * (CASE WHEN last > ?3 THEN 4 WHEN last > ?4 THEN 2 WHEN last > ?5 THEN 1 ELSE 0.3 END) DESC,
                    last DESC
                LIMIT ?6
                """, values, row: Self.entry)
        }
    }

    /// Only an address that could have been recorded: the file is checked like anything from outside.
    private static func entry(_ row: Row) -> HistoryEntry? {
        guard let url = row.text(0).flatMap(URL.init(string:)), SavedTab.address(url) == url else { return nil }
        return HistoryEntry(url: url, title: row.text(1) ?? "", date: Date(timeIntervalSince1970: row.real(2)))
    }

    /// For a `LIKE` pattern, in which `%` and `_` would otherwise match anything.
    private static func escaped(_ text: String) -> String {
        text.replacing("\\", with: "\\\\").replacing("%", with: "\\%").replacing("_", with: "\\_")
    }

    // MARK: SQLite

    private static func open(_ file: URL?) -> OpaquePointer? {
        let path: String
        if let file {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            path = file.path(percentEncoded: false)
        } else {
            path = ":memory:"
        }
        // NORMAL is safe with WAL, and doesn't wait for the disk on every visit.
        let schema = """
            PRAGMA journal_mode = WAL;
            PRAGMA synchronous = NORMAL;
            PRAGMA secure_delete = ON;
            CREATE TABLE IF NOT EXISTS visits (id INTEGER PRIMARY KEY, url TEXT NOT NULL, title TEXT NOT NULL, date REAL NOT NULL);
            CREATE INDEX IF NOT EXISTS visits_url ON visits (url);
            CREATE INDEX IF NOT EXISTS visits_date ON visits (date);
            CREATE TABLE IF NOT EXISTS pages (url TEXT PRIMARY KEY, title TEXT NOT NULL, visits INTEGER NOT NULL, last REAL NOT NULL) WITHOUT ROWID;
            """
        for attempt in 0..<2 {
            var db: OpaquePointer?
            if sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK,
               sqlite3_exec(db, schema, nil, nil, nil) == SQLITE_OK {
                return db
            }
            Logger.history.error("Can't open the history: \(String(cString: sqlite3_errmsg(db)))")
            sqlite3_close_v2(db)
            // Damaged: history isn't worth refusing to start over.
            guard attempt == 0, let file else { break }
            for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: file.path(percentEncoded: false) + suffix) }
        }
        return nil
    }

    private enum Value {
        case text(String), real(Double), int(Int)
    }

    private struct Row {
        let statement: OpaquePointer?
        func text(_ column: Int32) -> String? { sqlite3_column_text(statement, column).map { String(cString: $0) } }
        func real(_ column: Int32) -> Double { sqlite3_column_double(statement, column) }
    }

    /// On the queue, for those who wait for the answer.
    private func run<T: Sendable>(_ work: @escaping @Sendable (History) -> T) async -> T {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work(self)) }
        }
    }

    private func transaction(_ work: (History) -> Void) {
        sqlite3_exec(db, "BEGIN", nil, nil, nil)
        work(self)
        sqlite3_exec(db, "COMMIT", nil, nil, nil)
    }

    private func execute(_ sql: String, _ values: Value...) {
        _ = query(sql, values) { _ in Void?.none }
    }

    private func query<T>(_ sql: String, _ values: Value..., row: (Row) -> T?) -> [T] {
        query(sql, values, row: row)
    }

    private func query<T>(_ sql: String, _ values: [Value], row: (Row) -> T?) -> [T] {
        guard let db else { return [] }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            Logger.history.error("Can't read the history: \(String(cString: sqlite3_errmsg(db)))")
            return []
        }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (index, value) in values.enumerated() {
            let position = Int32(index + 1)
            switch value {
            case .text(let text): sqlite3_bind_text(statement, position, text, -1, transient)
            case .real(let real): sqlite3_bind_double(statement, position, real)
            case .int(let int): sqlite3_bind_int64(statement, position, Int64(int))
            }
        }
        var rows: [T] = []
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_ROW {
                if let value = row(Row(statement: statement)) { rows.append(value) }
            } else {
                if result != SQLITE_DONE { Logger.history.error("History: \(String(cString: sqlite3_errmsg(db)))") }
                break
            }
        }
        return rows
    }
}

private extension Logger {
    nonisolated static let history = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Frame", category: "History")
}
