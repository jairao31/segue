import Foundation

/// The folders a person saves songs in, newest first.
public enum FolderList {
    /// Puts a folder at the front. Each folder is listed once.
    public static func adding(_ path: String, to recent: [String], limit: Int = 6) -> [String] {
        let path = clean(path)
        return Array(([path] + recent.map(clean).filter { $0 != path }).prefix(limit))
    }

    /// The folder's name. Two folders with the same name also get the folder they are in: "House (Old)".
    public static func title(of path: String, among paths: [String]) -> String {
        let url = URL(fileURLWithPath: path), name = url.lastPathComponent
        let same = Set(paths.map(clean)).filter { URL(fileURLWithPath: $0).lastPathComponent == name }
        return same.count > 1 ? "\(name) (\(url.deletingLastPathComponent().lastPathComponent))" : name
    }

    public static func clean(_ path: String) -> String { URL(fileURLWithPath: path).standardizedFileURL.path }
}
