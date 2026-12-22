import Foundation
import SQLite3

/// Keep the last pre-Studio store as one consistent database, including WAL pages.
/// Only publish a complete copy. Never overwrite an earlier recovery point.
public enum StoreBackup {
    public static func beforeUpgrade(at url: URL) throws {
        let fm = FileManager.default
        let backup = url.appendingPathExtension("before-studio")
        guard fm.fileExists(atPath: url.path), !fm.fileExists(atPath: backup.path) else { return }
        let temporary = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: temporary) }
        try snapshot(url, to: temporary)
        try fm.moveItem(at: temporary, to: backup)
    }

    private static func snapshot(_ url: URL, to output: URL) throws {
        var db: OpaquePointer?
        var dest: OpaquePointer?
        defer { sqlite3_close(db); sqlite3_close(dest) }
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              sqlite3_open_v2(output.path, &dest, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK,
              let handle = sqlite3_backup_init(dest, "main", db, "main") else {
            throw CocoaError(.fileWriteUnknown)
        }
        let result = sqlite3_backup_step(handle, -1)
        let finish = sqlite3_backup_finish(handle)
        guard result == SQLITE_DONE, finish == SQLITE_OK else { throw CocoaError(.fileWriteUnknown) }
    }
}
