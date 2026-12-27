import Foundation

/// Follows folders that were renamed or moved in Finder.
/// Paths are compared as given, so pass them resolved (no symbolic links).
public enum FolderMoves {
    /// The new path of a file or folder, when it or a folder around it moved. Nil when nothing changed for it.
    /// `moves` holds the new path of each old one. The closest folder counts.
    public static func path(_ path: String, after moves: [String: String]) -> String? {
        var folder = path
        while folder.count > 1 {
            if let new = moves[folder] { return new + path.dropFirst(folder.count) }
            guard let slash = folder.lastIndex(of: "/") else { return nil }
            folder = String(folder[..<slash])
        }
        return nil
    }

    /// The watched folder after the moves. A subfolder that is switched off stays off under its new name.
    public static func folder(_ folder: WatchedFolder, after moves: [String: String]) -> WatchedFolder {
        let root = path(folder.root, after: moves) ?? folder.root
        return WatchedFolder(root: root, skipped: Set(folder.skipped.map { name($0, in: folder.root, after: moves, newRoot: root) }),
                             ignored: Set(folder.ignored.map { path($0, after: moves) ?? $0 }))
    }

    /// The new name of a subfolder. It keeps the old one when the folder left the main folder.
    public static func name(_ name: String, in root: String, after moves: [String: String], newRoot: String) -> String {
        guard !name.isEmpty, let new = path(root + "/" + name, after: moves), new.hasPrefix(newRoot + "/") else { return name }
        let rest = new.dropFirst(newRoot.count + 1)
        return rest.contains("/") ? name : String(rest)
    }

    /// The folders worth remembering: every folder that holds one of the files, and the ones around it up to the main folder.
    public static func folders(of files: [String], root: String?) -> Set<String> {
        var found: Set<String> = []
        for file in files {
            var folder = parent(file)
            while folder.count > 1, found.insert(folder).inserted, let root, folder.hasPrefix(root + "/") { folder = parent(folder) }
        }
        if let root { found.insert(root) }
        return found
    }

    static func parent(_ path: String) -> String { path.lastIndex(of: "/").map { String(path[..<$0]) } ?? "" }

    /// Finds the main folder again when Segue did not see the rename: the folder that holds the songs at the same places.
    /// Nil while most songs are where they should be, or when no folder has nearly all of the lost ones.
    public static func mainFolder(_ root: String, songs: [String], candidates: () -> [String], exists: (String) -> Bool) -> String? {
        let inside = songs.filter { $0.hasPrefix(root + "/") }
        // A few songs from all over the list are enough to tell.
        let sample = stride(from: 0, to: inside.count, by: max(1, inside.count / 24)).map { inside[$0] }
        let lost = sample.filter { !exists($0) }
        guard lost.count >= 3, lost.count * 2 > sample.count else { return nil }
        return candidates().first { folder in
            folder != root && lost.count { exists(folder + $0.dropFirst(root.count)) } * 10 >= lost.count * 9
        }
    }
}
