import Foundation

/// Which songs of the Crate look deleted, and not only out of reach for now.
/// Paths are compared as given, so pass them resolved (no symbolic links).
public enum MissingSongs {
    /// `missing` holds the paths where no file is. Nothing counts as deleted while the main music folder is away,
    /// and a song on another drive counts only while that drive is connected.
    public static func deleted(_ missing: [String], mainFolder: String?, exists: (String) -> Bool) -> [String] {
        guard !missing.isEmpty else { return [] }
        if let mainFolder, !exists(mainFolder) { return [] }
        var drives: [String: Bool] = [:]
        return missing.filter { path in
            guard let drive = drive(of: path) else { return true }
            if let known = drives[drive] { return known }
            let isHere = exists(drive)
            drives[drive] = isHere
            return isHere
        }
    }

    /// "/Volumes/Music" for a file on that drive, nil for one on the Mac's own disk.
    static func drive(of path: String) -> String? {
        let parts = path.split(separator: "/", maxSplits: 2)
        return parts.count == 3 && parts[0] == "Volumes" ? "/Volumes/\(parts[1])" : nil
    }
}
