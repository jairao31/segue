import Foundation

/// The main music folder Segue watches, and which of its subfolders count.
/// Paths are compared as given, so pass them resolved (no symbolic links).
public struct WatchedFolder: Codable, Equatable, Sendable {
    public var root: String
    /// Subfolders that are switched off, by name. A subfolder that shows up later is on.
    public var skipped: Set<String>
    /// Files someone removed from the Crate. They stay out until added by hand.
    public var ignored: Set<String>

    public init(root: String, skipped: Set<String> = [], ignored: Set<String> = []) {
        self.root = root.count > 1 && root.hasSuffix("/") ? String(root.dropLast()) : root
        self.skipped = skipped
        self.ignored = ignored
    }

    /// The first folder under the main one that holds this file. "" for a file directly in the main folder, nil outside it.
    public func subfolder(of path: String) -> String? {
        guard path.hasPrefix(root + "/") else { return nil }
        let parts = path.dropFirst(root.count + 1).split(separator: "/")
        return parts.count > 1 ? String(parts[0]) : ""
    }

    /// The folders to pick from in the Crate: the ones that are switched on, in the order Finder shows them.
    /// "" is for songs directly in the main folder, and comes first when there are any.
    public func ticked(of names: [String], hasLooseSongs: Bool) -> [String] {
        let on = names.filter { !$0.isEmpty && !skipped.contains($0) }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return (hasLooseSongs && !skipped.contains("") ? [""] : []) + on
    }

    /// In a subfolder that is switched on.
    public func includes(_ path: String) -> Bool {
        subfolder(of: path).map { !skipped.contains($0) } ?? false
    }

    /// In a subfolder that is switched off. Files outside the main folder are not.
    public func skips(_ path: String) -> Bool {
        subfolder(of: path).map { skipped.contains($0) } ?? false
    }

    /// The files that should join the Crate.
    public func newFiles(in found: [String], known: Set<String>) -> [String] {
        found.filter { includes($0) && !known.contains($0) && !ignored.contains($0) }
    }

    /// Files that were moved to another folder: a missing track's file name shows up once among the new files.
    /// Returns the old path for each new path.
    public static func moved(missing: [String], new: [String]) -> [String: String] {
        func name(_ path: String) -> String { path.split(separator: "/").last.map(String.init) ?? path }
        let old = Dictionary(grouping: missing, by: name), fresh = Dictionary(grouping: new, by: name)
        var result: [String: String] = [:]
        for (key, paths) in fresh where paths.count == 1 {
            if let from = old[key], from.count == 1 { result[paths[0]] = from[0] }
        }
        return result
    }

    /// The deepest folder that holds every file, to suggest as the main folder. nil when that is the home folder or above.
    public static func commonFolder(of paths: [String], home: String) -> String? {
        guard var shared = paths.first.map({ Array($0.split(separator: "/").dropLast()) }) else { return nil }
        for path in paths.dropFirst() {
            let parts = path.split(separator: "/").dropLast()
            shared = zip(shared, parts).prefix { $0 == $1 }.map(\.0)
        }
        let folder = "/" + shared.joined(separator: "/")
        return folder == "/" || folder == home || home.hasPrefix(folder + "/") ? nil : folder
    }
}
