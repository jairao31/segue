import Foundation
import Observation
import SegueKit

/// Finds the songs of a DJ set: takes the list from the set's page, then looks for each song on YouTube.
@Observable final class SetFinder {
    enum Match: Equatable {
        case waiting, searching, missing
        /// The Crate has this song.
        case owned
        case found(PlaylistEntry)
    }

    struct Row: Identifiable, Equatable {
        let song: SetSong
        var match: Match
        var chosen = false
        var id: Int { song.id }
    }

    private(set) var title = ""
    var rows: [Row] = []
    var isOpen = false
    private(set) var isSearching = false
    private var task: Task<Void, Never>?

    var chosen: [PlaylistEntry] {
        rows.compactMap { if $0.chosen, case .found(let entry) = $0.match { entry } else { nil } }
    }
    var searched: Int { rows.filter { $0.match != .waiting && $0.match != .searching }.count }

    /// Opens the list and starts looking. `owned` says whether the Crate has a song.
    func open(_ preview: MediaPreview, tools: ToolsManager, owned: (SetSong) -> Bool) {
        stop()
        title = preview.title
        rows = preview.songs.map { Row(song: $0, match: $0.isUnknown ? .missing : owned($0) ? .owned : .waiting) }
        isOpen = true
        search(tools)
    }

    func search(_ tools: ToolsManager) {
        guard !isSearching else { return }
        isSearching = true
        let program = tools.ytDlp, folder = tools.directory.path
        let work = rows.filter { $0.match == .waiting }.map(\.song)
        task = Task { [weak self] in
            await withTaskGroup(of: (SetSong, PlaylistEntry?).self) { @MainActor group in
                var next = 0
                @MainActor func launch() {
                    guard next < work.count, !Task.isCancelled else { return }
                    let song = work[next]
                    next += 1
                    self?.set(song.id, .searching)
                    group.addTask {
                        let result = await ProcessRunner.run(
                            program, arguments: DownloadOptions.playlistLookupArguments() + ["ytsearch5:" + song.search],
                            toolsPath: folder, timeout: 40)
                        return (song, (try? PlaylistParser.parse(result.stdout)).flatMap { SongMatcher.best(for: song, in: $0.entries) })
                    }
                }
                // Three at a time is quick without looking like a robot to the site.
                for _ in 0..<3 { launch() }
                for await (song, entry) in group {
                    if Task.isCancelled { group.cancelAll(); break }
                    self?.set(song.id, entry.map { .found($0) } ?? .missing)
                    launch()
                }
            }
            if !Task.isCancelled { self?.isSearching = false }
        }
    }

    private func set(_ id: Int, _ match: Match) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[index].match = match
        if case .found = match { rows[index].chosen = true }
    }

    func setAll(_ on: Bool) {
        for index in rows.indices { if case .found = rows[index].match { rows[index].chosen = on } }
    }

    func stop() {
        task?.cancel()
        task = nil
        isSearching = false
        for index in rows.indices where rows[index].match == .searching { rows[index].match = .waiting }
    }
}

extension AppModel {
    /// The songs of the set in the link field, when its page lists them.
    var setInField: MediaPreview? {
        guard case .loaded(_, let preview) = composer.lookup, !preview.songs.isEmpty else { return nil }
        return preview
    }

    func findSetSongs() {
        guard let preview = setInField else { return }
        let names = Set(tracks.map { DuplicateFinder.normalize($0.artist + $0.title) })
        setFinder.open(preview, tools: tools) { names.contains(DuplicateFinder.normalize($0.artist + $0.title)) }
    }

    /// Downloads the ticked songs into a collection named after the set.
    func downloadSetSongs() {
        let entries = setFinder.chosen, name = setFinder.title
        setFinder.stop()
        setFinder.isOpen = false
        queueEntries(entries, name: name)
    }
}

/// Changes to several tracks at once. A nil value leaves that field alone.
struct TrackChanges {
    var genre: String?
    var collection: String?
    /// Added to the tags each track has.
    var addTags = ""
    var energy: Int?
    var stars: Int?
    var favourite: Bool?
}

extension AppModel {
    var tracksToEdit: [Track] { crateMulti.isEmpty ? [] : tracks.filter { crateMulti.contains($0.uuid) } }

    func apply(_ changes: TrackChanges, to targets: [Track]) {
        func list(_ text: String) -> [String] { text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        let extra = list(changes.addTags)
        for track in targets {
            if let genre = changes.genre { track.genre = genre }
            if let collection = changes.collection { track.collection = collection }
            if let energy = changes.energy { track.energy = energy }
            if let stars = changes.stars { track.stars = stars }
            if let favourite = changes.favourite { track.favourite = favourite }
            if !extra.isEmpty {
                let has = list(track.tags)
                track.tags = (has + extra.filter { tag in !has.contains { $0.localizedCaseInsensitiveCompare(tag) == .orderedSame } }).joined(separator: ", ")
            }
        }
        saveChanges()
    }
}
