import Foundation
import OSLog
import SQLite3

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
/// searching a long history doesn't hold up the window.
nonisolated final class History: @unchecked Sendable {
    static let shared = History(
        // The test host is the app itself, which mustn't add to the user's history.
        file: AppSettings.isTestHost ? nil : .applicationSupportDirectory.appending(path: "Frame/History.sqlite"))

    /// How long a visit is kept.
    static let keepsFor: TimeInterval = 365 * 24 * 60 * 60

    private let queue = DispatchQueue(label: "Frame.History", qos: .utility)
    /// `nil` if it couldn't be opened; then nothing is kept.
    private var db: OpaquePointer?

    /// - Parameter file: `nil` keeps it in memory, for as long as it exists.
    init(file: URL?) {
        db = Self.open(file)
        execute("DELETE FROM visits WHERE date < ?", .real(Date.now.timeIntervalSince1970 - Self.keepsFor))
    }

    deinit { sqlite3_close_v2(db) }

    // MARK: Changing

    /// Pages that can't be opened again, such as plain HTTP ones, aren't kept; nor are user names
    /// and passwords in addresses.
    func record(_ url: URL, title: String, at date: Date = .now) {
        guard let address = SavedTab.address(url) else { return }
        queue.async {
            self.execute(
                "INSERT INTO visits (url, title, date) VALUES (?, ?, ?)",
                .text(address.absoluteString), .text(title), .real(date.timeIntervalSince1970))
        }
    }

    /// The title of the page's latest visit, which a page often has only once it has loaded.
    func setTitle(_ title: String, of url: URL) {
        guard !title.isEmpty, let address = SavedTab.address(url) else { return }
        queue.async {
            self.execute(
                "UPDATE visits SET title = ? WHERE id = (SELECT MAX(id) FROM visits WHERE url = ?)",
                .text(title), .text(address.absoluteString))
        }
    }

    /// Every visit to the page.
    func remove(_ url: URL) async {
        await run { $0.execute("DELETE FROM visits WHERE url = ?", .text(url.absoluteString)) }
    }

    /// - Parameter date: `.distantPast` for everything.
    func remove(since date: Date) async {
        await run { $0.execute("DELETE FROM visits WHERE date >= ?", .real(date.timeIntervalSince1970)) }
    }

    // MARK: Reading

    /// Newest first. Matches what the title or the address contains, ignoring case.
    func entries(matching search: String = "", limit: Int = 1000) async -> [HistoryEntry] {
        await run { history in
            let pattern = "%" + search.trimmingCharacters(in: .whitespaces)
                .replacing("\\", with: "\\\\").replacing("%", with: "\\%").replacing("_", with: "\\_") + "%"
            // With MAX, SQLite takes the title from the row that has the latest date.
            return history.query(
                """
                SELECT url, title, MAX(date) FROM visits
                WHERE url LIKE ?1 ESCAPE '\\' OR title LIKE ?1 ESCAPE '\\'
                GROUP BY url, date(date, 'unixepoch', 'localtime')
                ORDER BY MAX(date) DESC LIMIT ?2
                """, .text(pattern), .int(limit)
            ) { row in
                guard let url = row.text(0).flatMap(URL.init(string:)) else { return nil }
                return HistoryEntry(url: url, title: row.text(1) ?? "", date: Date(timeIntervalSince1970: row.real(2)))
            }
        }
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
        let schema = """
            PRAGMA journal_mode = WAL;
            CREATE TABLE IF NOT EXISTS visits (id INTEGER PRIMARY KEY, url TEXT NOT NULL, title TEXT NOT NULL, date REAL NOT NULL);
            CREATE INDEX IF NOT EXISTS visits_url ON visits (url);
            CREATE INDEX IF NOT EXISTS visits_date ON visits (date);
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
