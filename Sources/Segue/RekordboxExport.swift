import AppKit
import SegueKit
import UniformTypeIdentifiers

/// Which songs go to rekordbox.
enum RekordboxScope: Hashable { case song, folder, playlist, crate }

enum Rekordbox {
    static let bundleID = "com.pioneerdj.rekordboxdj"
    /// Always the same file, so rekordbox has to be shown it only once.
    static var file: URL {
        Store.isOverridden ? URL(fileURLWithPath: "/tmp/Segue-rekordbox/Segue.xml") : URL.homeDirectory.appending(path: "Music/Segue.xml")
    }

    /// Brings rekordbox to the front, or shows the file when rekordbox is not on this Mac.
    static func open() {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return NSWorkspace.shared.activateFileViewerSelecting([file]) }
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }

    /// The library file someone chose, read.
    struct Library: Sendable {
        let url: URL
        let date: Date
        let content: RekordboxLibrary
    }

    /// What an export would do, before it runs.
    struct Plan: Sendable {
        /// Songs that rekordbox knows, or that are new to it.
        var songs: [RekordboxSong] = []
        /// rekordbox still has these in an old folder.
        var moved: [RekordboxSong] = []
        var withoutCues = 0
        var missing = 0
    }

    struct Done: Equatable {
        let songs: Int
        let cues: Int
        let left: Int
        let playlists: [String]
    }
}

extension AppModel {
    /// The songs the export window starts with: the ones marked in the list, or the selected one.
    var songsForRekordbox: [Track] {
        crateMulti.count > 1 ? tracks.filter { crateMulti.contains($0.uuid) } : selectedTrack.map { [$0] } ?? []
    }

    /// `fromList` is the Export button over the list: it starts with what the list shows, not with the selected song.
    func beginRekordboxExport(fromList: Bool = false) {
        rekordboxScope = (fromList ? crateMulti.count > 1 : !songsForRekordbox.isEmpty) ? .song : crateFolder != nil ? .folder : .crate
        rekordboxDone = nil
        showsRekordboxExport = true
    }

    func beginRekordboxExport(of playlist: Playlist) {
        playlistID = playlist.uuid
        rekordboxScope = .playlist
        rekordboxDone = nil
        showsRekordboxExport = true
    }

    func songs(for scope: RekordboxScope, folder: String?, playlist: UUID?) -> [Track] {
        switch scope {
        case .song: return songsForRekordbox
        case .crate: return tracks
        case .folder: return tracks.filter { crateFolder(of: $0) == folder }
        case .playlist:
            let byID = Dictionary(tracks.map { ($0.uuid, $0) }, uniquingKeysWith: { a, _ in a })
            return playlists.first { $0.uuid == playlist }?.trackIDs.compactMap { byID[$0] } ?? []
        }
    }

    /// The playlists an export makes. The whole Crate gets one for each folder, so nothing has to be sorted again in rekordbox.
    func rekordboxPlaylists(of songs: [RekordboxSong], scope: RekordboxScope, folder: String, playlist: UUID?) -> [RekordboxPlaylist] {
        switch scope {
        case .song: return [RekordboxPlaylist("Segue", songs)]
        case .folder: return [RekordboxPlaylist("Segue - \(folder.isEmpty ? "Main folder" : folder)", songs)]
        case .playlist: return [RekordboxPlaylist("Segue - \(playlists.first { $0.uuid == playlist }?.name ?? "")", songs)]
        case .crate:
            let places = Dictionary(tracks.compactMap { track in crateFolder(of: track).map { (track.path, $0) } }, uniquingKeysWith: { a, _ in a })
            return RekordboxPlaylist.perFolder(songs, folders: crateFolders, folder: places)
        }
    }

    /// Asks for the file that rekordbox writes with Export Collection in xml format.
    func chooseRekordboxLibrary() -> Bool {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.xml]
        panel.prompt = "Choose"
        panel.message = "Choose the file you saved in rekordbox with File > Export Collection in xml format"
        guard panel.runModal() == .OK, let url = panel.url, let mark = try? url.bookmarkData() else { return false }
        Preferences.rekordboxLibrary = mark
        return true
    }

    /// Reads the chosen library file. Nil when none was chosen or it is gone.
    func rekordboxLibrary() async throws -> Rekordbox.Library? {
        guard let mark = Preferences.rekordboxLibrary else { return nil }
        return try await Task.detached(priority: .userInitiated) {
            var isStale = false
            guard let url = try? URL(resolvingBookmarkData: mark, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &isStale), let data = try? Data(contentsOf: url) else { return nil }
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .now
            return Rekordbox.Library(url: url, date: date, content: try RekordboxLibrary(data: data))
        }.value
    }

    func rekordboxPlan(for songs: [Track], suggestions: Bool, library: RekordboxLibrary?) async -> Rekordbox.Plan {
        let all = songs.map {
            RekordboxSong(path: $0.path, title: $0.title, artist: $0.artist, genre: $0.shownGenre, seconds: $0.durationSeconds, cues: $0.cues.cues.filter { suggestions || $0.isMine })
        }
        return await Task.detached(priority: .userInitiated) {
            var plan = Rekordbox.Plan()
            let exists = { FileManager.default.fileExists(atPath: $0) }
            for var song in all {
                if song.cues.isEmpty { plan.withoutCues += 1; continue }
                guard exists(song.path) else { plan.missing += 1; continue }
                if case .moved(let old)? = library?.match(song.path, exists: exists) {
                    song.oldPath = old
                    plan.moved.append(song)
                } else { plan.songs.append(song) }
            }
            return plan
        }.value
    }

    /// Writes the file and brings rekordbox to the front.
    func exportToRekordbox(_ songs: [RekordboxSong], left: Int, playlists: [RekordboxPlaylist], library: RekordboxLibrary?) async -> Rekordbox.Done? {
        let file = Rekordbox.file
        do {
            try await Task.detached(priority: .userInitiated) {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try RekordboxFile.make(songs, playlists: playlists, library: library).write(to: file, options: .atomic)
            }.value
        } catch {
            problem = "Unable to write \(file.lastPathComponent). \(error.localizedDescription)"
            return nil
        }
        openRekordbox()
        return Rekordbox.Done(songs: songs.count, cues: songs.reduce(0) { $0 + $1.cues.count }, left: left, playlists: playlists.map(\.name))
    }
}
