import Foundation
import SQLite3

struct SourceError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

// Only used on the monitor's serial executor. Never migrate, checkpoint or write to a source.
final class Database {
    private var handle: OpaquePointer?
    init(_ url: URL, standalone: Bool = false) throws {
        // Antigravity can leave a WAL-mode database with no WAL or SHM. SQLite
        // otherwise tries to create sidecars. Reopen for each changed snapshot.
        let location = standalone ? url.absoluteString + "?immutable=1" : url.path
        guard sqlite3_open_v2(location, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else {
            let reason = String(cString: sqlite3_errmsg(handle))
            sqlite3_close(handle)
            handle = nil
            throw SourceError(url.lastPathComponent + " • " + reason)
        }
        sqlite3_busy_timeout(handle, 250)
    }
    deinit { sqlite3_close(handle) }

    // Attach another source file read-only. A WAL-mode file with no -wal/-shm (its
    // writer has it closed) can't be opened by a read-only connection, which can't
    // create them. With no sidecars there is nothing unwritten, so reopen it as immutable.
    func attach(_ url: URL, as name: String) throws {
        do {
            try query("ATTACH DATABASE ? AS \(name)", [url.absoluteString + "?mode=ro"]) { _ in }
        } catch {
            try query("ATTACH DATABASE ? AS \(name)", [url.absoluteString + "?immutable=1"]) { _ in }
        }
    }

    func query(_ sql: String, _ parameters: [String] = [], row: (Row) -> Void) throws {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw SourceError(String(cString: sqlite3_errmsg(handle)))
        }
        defer { sqlite3_finalize(stmt) }
        for (i, text) in parameters.enumerated() {
            sqlite3_bind_text(stmt, Int32(i + 1), text, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        }
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_ROW: row(Row(stmt: stmt))
            case SQLITE_DONE: return
            default: throw SourceError(String(cString: sqlite3_errmsg(handle)))
            }
        }
    }
}

struct Row {
    let stmt: OpaquePointer
    func text(_ col: Int32) -> String {
        guard let value = sqlite3_column_text(stmt, col) else { return "" }
        return String(cString: value)
    }
    func int(_ col: Int32) -> Int64 { sqlite3_column_int64(stmt, col) }
    func bool(_ col: Int32) -> Bool? {
        sqlite3_column_type(stmt, col) == SQLITE_NULL ? nil : int(col) != 0
    }
}

struct Stamp: Equatable {
    var date: Date
    var size: Int
    var inode: UInt64
    init?(_ url: URL) {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { return nil }
        self.date = Date(timeIntervalSince1970: Double(info.st_mtimespec.tv_sec)
                         + Double(info.st_mtimespec.tv_nsec) / 1e9)
        size = Int(info.st_size)
        inode = info.st_ino
    }
}

final class Snapshot {
    private var previous: [Stamp?] = []
    private var value = [Chat]()
    func load(files: [URL], read: () throws -> [Chat]) throws -> [Chat] {
        let stamps = files.flatMap { [Stamp($0), Stamp(URL(fileURLWithPath: $0.path + "-wal"))] }
        if stamps != previous {
            value = try read()
            previous = stamps
        }
        return value
    }
}
