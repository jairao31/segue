import Foundation

/// What a name typed for a new folder means, next to the folders that are there already.
public enum FolderName: Equatable, Sendable {
    /// Nothing typed yet.
    case empty
    /// The name cannot be used. Says why.
    case refused(String)
    /// A folder has this name already, spelled like this on the disk.
    case taken(String)
    case new(String)

    /// The disk sees "house" and "House" as one folder, so this does too. Spaces around the name do not count.
    public static func check(_ typed: String, among names: [String]) -> FolderName {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return .empty }
        if let same = names.first(where: { isSame($0, name) }) { return .taken(same) }
        if name.contains("/") || name.contains(":") { return .refused("A folder name can’t have / or : in it.") }
        if name.hasPrefix(".") { return .refused("A name that starts with a dot is hidden in Finder.") }
        if name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) }) { return .refused("A folder name is one line of text.") }
        // The most a disk keeps for one name.
        if name.utf8.count > 255 { return .refused("This name is too long.") }
        return .new(name)
    }

    /// One folder for the disk: capitals, and the way an accent is stored, make no difference.
    public static func isSame(_ a: String, _ b: String) -> Bool { a.compare(b, options: .caseInsensitive) == .orderedSame }

    /// The folders whose name has the typed words, for a list that gets shorter while someone types.
    public static func matching(_ typed: String, in names: [String]) -> [String] {
        let words = typed.split(whereSeparator: \.isWhitespace)
        return names.filter { name in words.allSatisfy { name.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil } }
    }
}

extension WatchedFolder {
    /// Watches a subfolder: new songs in it join the Crate. Also clears an old untick of a folder that was deleted since.
    public mutating func tick(_ name: String) {
        skipped = skipped.filter { !FolderName.isSame($0, name) }
    }

    public func isTicked(_ name: String) -> Bool { !skipped.contains { FolderName.isSame($0, name) } }
}
