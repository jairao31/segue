import Foundation
import SegueKit
import SwiftData

/// What Segue keeps of a folder, to find it again after a rename: a bookmark, which macOS resolves to the new place.
struct FolderMark: Codable, Equatable {
    /// The folder's number on its disk. A new folder with the same name has another one.
    let number: UInt64
    let bookmark: Data

    nonisolated init?(_ path: String, before: FolderMark?) {
        guard let number = (try? FileManager.default.attributesOfItem(atPath: path))?[.systemFileNumber] as? UInt64 else { return nil }
        if let before, before.number == number { self = before; return }
        guard let data = try? URL(fileURLWithPath: path, isDirectory: true).bookmarkData() else { return nil }
        self.number = number
        bookmark = data
    }

    /// The folder's new path. Nil when it is still at `path`, was deleted, or is on a drive that is away.
    nonisolated func newPath(from path: String) -> String? {
        if FileManager.default.fileExists(atPath: path) {
            // "house" and "House" are the same place for the disk, but not for the names Segue shows.
            guard let real = (try? URL(fileURLWithPath: path, isDirectory: true).resourceValues(forKeys: [.canonicalPathKey]))?.canonicalPath else { return nil }
            let new = AppModel.resolved(real)
            return new != path && new.lowercased() == path.lowercased() ? new : nil
        }
        var isStale = false, isFolder: ObjCBool = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &isStale),
              !url.pathComponents.contains(where: { $0 == ".Trash" || $0 == ".Trashes" }),
              FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue else { return nil }
        let new = AppModel.resolved(url.path)
        return new == path ? nil : new
    }
}

/// Folders that get another name in Finder: the Crate, Watched Folders, Downloads and Save to follow them.
extension AppModel {
    /// Looks whether a folder moved. Quick enough to run before each download.
    @discardableResult
    func followFolders() -> Bool {
        var moves: [String: String] = [:]
        for (path, mark) in Preferences.folderTrail { if let new = mark.newPath(from: path) { moves[path] = new } }
        guard !moves.isEmpty else { return false }
        Preferences.folderTrail = Dictionary(Preferences.folderTrail.map { (moves[$0.key] ?? $0.key, $0.value) }, uniquingKeysWith: { a, _ in a })
        var folder = watched
        if let old = watched {
            let new = FolderMoves.folder(old, after: moves)
            crateFolder = crateFolder.map { FolderMoves.name($0, in: old.root, after: moves, newRoot: new.root) }
            if let name = suggestions.folder, case let now = FolderMoves.name(name, in: old.root, after: moves, newRoot: new.root), now != name { suggestions.rename(name, to: now) }
            folder = new
        }
        use(folder) { FolderMoves.path($0, after: moves) }
        return true
    }

    /// Finds the main music folder when it got its new name before Segue could remember it. Looks next to the old one only.
    func findMainFolder() async {
        guard let root = watched?.root else { return }
        let songs = tracks.map(\.path)
        let found = await Task.detached(priority: .userInitiated) {
            FolderMoves.mainFolder(root, songs: songs, candidates: { Self.neighbours(of: root) }) { FileManager.default.fileExists(atPath: $0) }
        }.value
        if let found, watched?.root == root { reconnect(to: found) }
    }

    /// The same music in another main folder: each song that is gone here and is there keeps its notes, cues and playlists.
    func reconnect(to root: String) {
        guard let old = watched, old.root != root else { return }
        let files = FileManager.default
        func new(_ path: String) -> String? {
            guard path == old.root || path.hasPrefix(old.root + "/") else { return nil }
            let there = root + path.dropFirst(old.root.count)
            return files.fileExists(atPath: there) ? there : nil
        }
        // Save to can exist at both places: a download makes the old one again.
        let save = new(FolderList.clean(saveFolder.path))
        let ignored = Set(old.ignored.map { new($0) ?? $0 })
        use(WatchedFolder(root: root, skipped: old.skipped, ignored: ignored)) { files.fileExists(atPath: $0) ? nil : new($0) }
        if let save { saveFolderMoved(to: URL(fileURLWithPath: save, isDirectory: true)) }
    }

    /// True when `root` holds the songs of the main folder that is gone.
    nonisolated static func holdsSameMusic(_ root: String, as old: String, songs: [String]) -> Bool {
        FolderMoves.mainFolder(old, songs: songs, candidates: { [root] }) { FileManager.default.fileExists(atPath: $0) } != nil
    }

    /// Puts the new places everywhere Segue keeps one.
    private func use(_ folder: WatchedFolder?, _ new: (String) -> String?) {
        for track in tracks { if let path = new(track.path) { track.path = path } }
        for item in (try? context.fetch(FetchDescriptor<Download>())) ?? [] {
            if !item.filePath.isEmpty, let path = new(item.filePath) { item.filePath = path }
            if !item.folderPath.isEmpty, let path = new(item.folderPath) { item.folderPath = path }
        }
        saveChanges()
        if let path = new(FolderList.clean(saveFolder.path)) { saveFolderMoved(to: URL(fileURLWithPath: path, isDirectory: true)) }
        if let before = folderBefore, let path = new(FolderList.clean(before.path)) { folderBefore = URL(fileURLWithPath: path, isDirectory: true) }
        Preferences.recentFolders = Preferences.recentFolders.reversed().reduce([]) { FolderList.adding(new($1) ?? $1, to: $0) }
        if let moved = movedSongs { movedSongs?.moves = moved.moves.map { MovedSongs.Move(song: $0.song, from: new($0.from) ?? $0.from, to: new($0.to) ?? $0.to) } }
        if let notice = saveNotice, let path = new(FolderList.clean(notice.folder.path)) { saveNotice?.folder = URL(fileURLWithPath: path, isDirectory: true) }
        if folder != watched {
            let isElsewhere = folder?.root != watched?.root
            watched = folder
            Preferences.watchedFolder = folder
            if isElsewhere, let folder {
                notice("Your music folder is now “\(URL(fileURLWithPath: folder.root).lastPathComponent)”")
                if watcher != nil { startWatching() }
            }
        }
        crateEdition += 1
        ownedEdition += 1
    }

    /// Remembers every folder in use, for the next time one gets another name.
    func rememberFolders() async {
        let files = tracks.map(\.path), root = watched?.root, skipped = watched?.skipped ?? []
        let others = [saveFolder, folderBefore].compactMap { $0.map { FolderList.clean($0.path) } } + Preferences.recentFolders
            + ((try? context.fetch(FetchDescriptor<Download>())) ?? []).map(\.folderPath).filter { !$0.isEmpty }
        let before = Preferences.folderTrail
        let now = await Task.detached(priority: .utility) {
            var folders = FolderMoves.folders(of: files, root: root).union(others)
            if let root { folders.formUnion((Self.folderNames(in: root) + skipped).filter { !$0.isEmpty }.map { root + "/" + $0 }) }
            // A folder that is away keeps its mark: the drive may come back.
            return folders.reduce(into: [String: FolderMark]()) { $0[$1] = FolderMark($1, before: before[$1]) ?? before[$1] }
        }.value
        if now != before, Preferences.folderTrail == before { Preferences.folderTrail = now }
    }

    /// Save to is in the main music folder, and that is gone. Downloading would make an empty copy of it.
    func isAway(_ folder: URL) -> Bool {
        guard let root = watched?.root else { return false }
        let path = FolderList.clean(folder.path)
        return (path == root || path.hasPrefix(root + "/")) && !FileManager.default.fileExists(atPath: root)
    }

    var awayMessage: String {
        "Segue can't find your music folder “\(URL(fileURLWithPath: watched?.root ?? "").lastPathComponent)”. Connect its drive, or choose it again in Crate > Watched Folders."
    }

    /// The folders beside this one. Folders macOS asks about before an app may look inside are left out.
    nonisolated private static func neighbours(of root: String) -> [String] {
        let parent = URL(fileURLWithPath: root).deletingLastPathComponent().path
        let asks: Set<String> = parent == NSHomeDirectory() ? ["Desktop", "Documents", "Downloads", "Library", "Movies", "Music", "Pictures"] : []
        return folderNames(in: parent).filter { !asks.contains($0) }.map { (parent == "/" ? "" : parent) + "/" + $0 }
    }
}
