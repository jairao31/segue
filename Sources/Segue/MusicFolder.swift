import AppKit
import Foundation
import SegueKit

/// One subfolder in the Watched Folders sheet.
struct SubfolderChoice: Identifiable, Equatable {
    /// The folder's name. "" stands for the songs directly in the main folder.
    let name: String
    let songs: Int
    let newSongs: Int
    var isOn: Bool
    var id: String { name }
}

/// Watched Folders: new songs in the chosen folders join the Crate and are analysed.
extension AppModel {
    /// Starts watching the saved folder and looks for songs that came while Segue was closed.
    func startWatching() {
        watcher?.stop()
        watcher = nil
        guard let watched else { return }
        watcher = FolderWatcher(watched.root) { [weak self] in self?.checkFolders() }
        checkFolders()
    }

    func setWatched(_ folder: WatchedFolder?) {
        watched = folder
        Preferences.watchedFolder = folder
        startWatching()
    }

    /// Looks for new songs in the background. A change during a check starts one more check after it.
    func checkFolders() {
        guard folderCheck == nil else { folderChanged = true; return }
        folderCheck = Task { @MainActor [weak self] in
            await self?.addNewSongs()
            guard let self else { return }
            self.folderCheck = nil
            if self.folderChanged { self.folderChanged = false; self.checkFolders() }
        }
    }

    /// The Check for New Songs command: says what it found, even when that is nothing.
    func checkFoldersNow() async {
        guard watched != nil else { showsWatchedFolders = true; return }
        sidebar = .crate
        let added = await addNewSongs()
        crateNotice = added == 0 ? "No new songs" : "\(added) new \(added == 1 ? "song" : "songs")"
        try? await Task.sleep(for: .seconds(4))
        crateNotice = nil
    }

    /// Adds the songs in the chosen folders that are not in the Crate. A song that only moved keeps its notes and cues.
    @discardableResult
    func addNewSongs() async -> Int {
        guard let folder = watched, tools.isReady else { return 0 }
        let paths = tracks.map(\.path)
        let scan = await Task.detached(priority: .utility) { () -> (new: [String], moved: [String: String]) in
            let known = Set(paths.map(Self.resolved))
            func look() -> [String: Int] {
                let new = folder.newFiles(in: Self.audioFiles(in: URL(fileURLWithPath: folder.root)).map(Self.resolved), known: known)
                return Dictionary(new.map { ($0, Self.fileSize($0)) }, uniquingKeysWith: { a, _ in a })
            }
            let first = look()
            guard !first.isEmpty else { return ([], [:]) }
            // A file that is still being copied grows. Leave it for the next change.
            try? await Task.sleep(for: .seconds(1.5))
            let ready = first.filter { $0.value > 0 && Self.fileSize($0.key) == $0.value }.keys.sorted()
            let missing = paths.filter { !FileManager.default.fileExists(atPath: $0) }
            return (ready, WatchedFolder.moved(missing: missing, new: ready))
        }.value
        guard !scan.new.isEmpty else { return 0 }
        let infos = await readTags(of: scan.new)
        // The choice can change while the tags are read.
        guard let now = watched, now.root == folder.root else { return 0 }
        var fresh: [TrackInfo] = []
        for info in infos where now.includes(info.path) && !now.ignored.contains(info.path) {
            if let old = scan.moved[info.path], let track = tracks.first(where: { $0.path == old }), abs(track.durationSeconds - info.durationSeconds) <= 2 {
                track.path = info.path
            } else { fresh.append(info) }
        }
        saveChanges()
        return addTracks(fresh)
    }

    /// Removing a track keeps its file, so remember not to add it again.
    func keepOut(_ path: String) {
        let path = Self.resolved(path)
        guard watched?.subfolder(of: path) != nil else { return }
        watched?.ignored.insert(path)
        Preferences.watchedFolder = watched
    }

    /// A song someone adds by hand is welcome again.
    func letIn(_ paths: [String]) {
        guard let ignored = watched?.ignored, !ignored.isEmpty else { return }
        watched?.ignored = ignored.subtracting(paths.map(Self.resolved))
        if watched?.ignored != ignored { Preferences.watchedFolder = watched }
    }

    // MARK: Choosing

    /// The main folder to show first: the watched one, or the folder that holds everything in the Crate.
    var suggestedMusicFolder: String? {
        watched?.root ?? WatchedFolder.commonFolder(of: tracks.map { Self.resolved($0.path) }, home: NSHomeDirectory())
    }

    /// The subfolders of a main folder with their songs. The first time, folders the Crate already uses are ticked.
    func subfolders(of root: String) async -> [SubfolderChoice] {
        let paths = tracks.map(\.path)
        let saved = watched?.root == root ? watched : nil
        return await Task.detached(priority: .userInitiated) {
            let folder = WatchedFolder(root: root, ignored: saved?.ignored ?? [])
            let known = Set(paths.map(Self.resolved))
            let files = Self.audioFiles(in: URL(fileURLWithPath: root)).map(Self.resolved)
            let songs = Dictionary(grouping: files) { folder.subfolder(of: $0) ?? "" }
            let new = Set(folder.newFiles(in: files, known: known))
            let used = Set(known.compactMap { folder.subfolder(of: $0) })
            let contents = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: root), includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
            var names = contents.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }.map(\.lastPathComponent)
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            if songs[""] != nil { names.insert("", at: 0) }
            return names.map { name in
                SubfolderChoice(name: name, songs: songs[name]?.count ?? 0, newSongs: songs[name]?.count { new.contains($0) } ?? 0,
                                isOn: saved.map { !$0.skipped.contains(name) } ?? (used.isEmpty || used.contains(name)))
            }
        }.value
    }

    func pickMusicFolder(from current: String?) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.prompt = "Choose"
        panel.message = "Choose the main folder that holds your music"
        if let current { panel.directoryURL = URL(fileURLWithPath: current) }
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return Self.resolved(url.path)
    }

    nonisolated static func resolved(_ path: String) -> String { URL(fileURLWithPath: path).resolvingSymlinksInPath().path }

    nonisolated private static func fileSize(_ path: String) -> Int {
        ((try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int) ?? 0
    }
}
