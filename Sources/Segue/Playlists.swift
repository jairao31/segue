import Foundation
import SwiftData
import SegueKit

/// The user's own list of tracks from the Crate.
@Model
nonisolated final class Playlist {
    var uuid: UUID = UUID()
    var name: String = ""
    var createdAt: Date = Date.now
    /// `Track.uuid` values, in the order the user gave them.
    var trackIDs: [UUID] = []

    init(name: String) { self.name = name }
}

/// Two tracks that sound good together, with a note about how.
@Model
nonisolated final class GoodMix {
    var uuid: UUID = UUID()
    /// The track that plays first, then the one that comes in.
    var a: UUID = UUID()
    var b: UUID = UUID()
    var note: String = ""
    var createdAt: Date = Date.now

    init(a: UUID, b: UUID, note: String = "") {
        self.a = a
        self.b = b
        self.note = note
    }

    func joins(_ one: UUID, _ two: UUID) -> Bool { (a == one && b == two) || (a == two && b == one) }
}

/// What the name window is for: a new playlist, with the tracks to put in it, or another name for one.
struct PlaylistNaming {
    var name = ""
    var tracks: [UUID] = []
    var renames: UUID?
}

extension AppModel {
    var playlists: [Playlist] {
        (try? context.fetch(FetchDescriptor<Playlist>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
    }

    var goodMixes: [GoodMix] {
        (try? context.fetch(FetchDescriptor<GoodMix>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []
    }

    /// The playlist the user opened or added to last.
    var currentPlaylist: Playlist? { playlists.first { $0.uuid == playlistID } }

    // MARK: Playlists

    func beginNewPlaylist(with tracks: [Track] = []) {
        playlistNaming = PlaylistNaming(tracks: tracks.map(\.uuid))
    }

    func beginRename(_ playlist: Playlist) {
        playlistNaming = PlaylistNaming(name: playlist.name, renames: playlist.uuid)
    }

    /// Finishes the name window. A name that is taken adds to that playlist instead of making a second one.
    func commitPlaylistName() {
        guard let naming = playlistNaming else { return }
        playlistNaming = nil
        let name = naming.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if let id = naming.renames {
            playlists.first { $0.uuid == id }?.name = name
            saveChanges()
            return
        }
        let playlist = playlists.first { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame } ?? {
            let new = Playlist(name: name)
            context.insert(new)
            return new
        }()
        playlistID = playlist.uuid
        if naming.tracks.isEmpty { saveChanges() } else { add(naming.tracks.compactMap(track), to: playlist) }
    }

    /// Adds tracks at the end. A track that is in the playlist already is not added twice.
    @discardableResult
    func add(_ tracks: [Track], to playlist: Playlist) -> Int {
        var added = 0
        for track in tracks where !playlist.trackIDs.contains(track.uuid) {
            playlist.trackIDs.append(track.uuid)
            added += 1
        }
        playlistID = playlist.uuid
        saveChanges()
        notice(added == 0 ? "Already in \(playlist.name)" : added == 1 ? "Added to \(playlist.name)" : "Added \(added) to \(playlist.name)")
        return added
    }

    func remove(_ ids: Set<UUID>, from playlist: Playlist) {
        playlist.trackIDs.removeAll { ids.contains($0) }
        saveChanges()
    }

    func delete(_ playlist: Playlist) {
        if playlistID == playlist.uuid { playlistID = nil }
        context.delete(playlist)
        saveChanges()
    }

    /// Makes a Set with the same tracks, to plan the order and check each join.
    func makeSet(from playlist: Playlist) {
        let set = createSet(named: playlist.name)
        add(playlist.trackIDs.compactMap(track), to: set)
        sidebar = .sets
    }

    /// The tracks for these IDs, in the same order. A track that left the Crate drops out.
    func tracks(_ ids: [UUID]) -> [Track] {
        let found = (try? context.fetch(FetchDescriptor<Track>(predicate: #Predicate { ids.contains($0.uuid) }))) ?? []
        let byID = Dictionary(found.map { ($0.uuid, $0) }) { first, _ in first }
        return ids.compactMap { byID[$0] }
    }

    // MARK: Good Mixes

    func goodMix(_ a: UUID, _ b: UUID) -> GoodMix? { goodMixes.first { $0.joins(a, b) } }

    /// Saves two tracks as a Good Mix. The same two are saved once, in either order; a new note replaces an empty one.
    @discardableResult
    func saveGoodMix(_ a: Track, _ b: Track, note: String = "") -> GoodMix? {
        guard a.uuid != b.uuid else { return nil }
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if let old = goodMix(a.uuid, b.uuid) {
            if !note.isEmpty { old.note = old.note.isEmpty ? note : old.note + "\n" + note }
            saveChanges()
            notice(note.isEmpty ? "Already in Good Mixes" : "Added the note to Good Mixes")
            return old
        }
        let mix = GoodMix(a: a.uuid, b: b.uuid, note: note)
        context.insert(mix)
        saveChanges()
        notice("Saved in Good Mixes")
        return mix
    }

    func remove(_ mix: GoodMix) {
        removedMix = (mix.a, mix.b, mix.note, mix.createdAt)
        context.delete(mix)
        saveChanges()
        notice("Removed from Good Mixes")
    }

    func undoRemoveMix() {
        guard let old = removedMix else { return }
        removedMix = nil
        guard goodMix(old.a, old.b) == nil else { return }
        let mix = GoodMix(a: old.a, b: old.b, note: old.note)
        mix.createdAt = old.date
        context.insert(mix)
        saveChanges()
    }

    /// The thumb button. A mix with a note is shown, not removed, so one click never loses the note.
    func toggleGoodMix(_ a: Track, _ b: Track, note: String = "") {
        guard let mix = goodMix(a.uuid, b.uuid) else { saveGoodMix(a, b, note: note); return }
        if mix.note.isEmpty { remove(mix) } else { showGoodMixes() }
    }

    func showGoodMixes() {
        playlistID = nil
        sidebar = .playlists
    }

    // MARK: Shared

    /// Where a track is used, by name. The Crate keeps these tracks.
    func uses(of track: Track) -> [String] {
        sets.filter { $0.trackIDs.contains(track.uuid.uuidString) }.map(\.name)
            + playlists.filter { $0.trackIDs.contains(track.uuid) }.map(\.name)
            + (goodMixes.contains { $0.a == track.uuid || $0.b == track.uuid } ? ["Good Mixes"] : [])
    }

    /// Every track in a set, a playlist, or a Good Mix.
    var usedTrackIDs: Set<UUID> {
        Set(sets.flatMap(\.trackIDs).compactMap(UUID.init) + playlists.flatMap(\.trackIDs) + goodMixes.flatMap { [$0.a, $0.b] })
    }

    /// Words that show under the Crate's title for a moment.
    func notice(_ text: String) {
        crateNotice = text
        noticeTask?.cancel()
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            crateNotice = nil
        }
    }
}
