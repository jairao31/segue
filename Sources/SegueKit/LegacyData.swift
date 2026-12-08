import Foundation

/// The app was called Grab until December 2026. On first launch Segue copies what Grab saved.
/// Everything is copied, never moved, so Grab's folder stays as a backup.
public enum LegacyData {
    public static let oldName = "Grab"
    public static let newName = "Segue"
    public static let oldBundleID = "com.jaiganeshrao.grab"
    private static let settingsFlag = "carriedOverFromGrab"

    /// The database to open, given the Application Support folder. Copies Grab's database and tools the first time.
    /// If the copy fails, this returns Grab's database, so an empty one never hides the person's music.
    public static func store(in support: URL) -> URL {
        let fm = FileManager.default
        let oldDir = support.appendingPathComponent(oldName, isDirectory: true)
        let newDir = support.appendingPathComponent(newName, isDirectory: true)
        let old = oldDir.appendingPathComponent("\(oldName).store")
        let new = newDir.appendingPathComponent("\(newName).store")
        try? fm.createDirectory(at: newDir, withIntermediateDirectories: true)
        guard !fm.fileExists(atPath: new.path), fm.fileExists(atPath: old.path) else { return new }
        do {
            // The database file goes last: until it is there, the next launch copies everything again.
            for suffix in ["-wal", "-shm", ""] {
                let from = old.path + suffix, to = new.path + suffix
                try? fm.removeItem(atPath: to)
                if fm.fileExists(atPath: from) { try fm.copyItem(atPath: from, toPath: to) }
            }
        } catch {
            return old
        }
        let tools = newDir.appendingPathComponent("tools")
        if !fm.fileExists(atPath: tools.path) { try? fm.copyItem(at: oldDir.appendingPathComponent("tools"), to: tools) }
        return new
    }

    /// Copies Grab's settings once. Anything already set in Segue wins.
    public static func carryOverSettings(_ old: [String: Any]?, into defaults: UserDefaults) {
        guard !defaults.bool(forKey: settingsFlag) else { return }
        for (key, value) in old ?? [:] where defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
        }
        defaults.set(true, forKey: settingsFlag)
    }
}
