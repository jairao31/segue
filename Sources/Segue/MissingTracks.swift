import Foundation
import SegueKit
import SwiftData
import SwiftUI

/// Tracks whose file was deleted, as the last check of the folders found them.
struct MissingTracks: Equatable {
    /// These can leave the Crate, by `Track.uuid`.
    var removable: Set<UUID> = []
    /// How many more are in a playlist, a set or a Good Mix. They stay.
    var kept = 0
}

extension AppModel {
    /// The line about missing songs shows until they are removed or the person closes it.
    /// A song that goes missing later opens it again.
    var showsMissing: Bool { !missing.removable.isSubset(of: hiddenMissing) }

    /// Looks for tracks without a file, in the background. Songs on a drive that is not connected do not count,
    /// and nothing counts while the main music folder is away.
    func findMissing() async {
        // Until the tools are ready, moved songs cannot be followed and would look deleted.
        guard watched == nil || tools.isReady, !isMovingSongs else { return }
        let places = tracks.map { ($0.uuid, $0.path) }
        let root = watched?.root
        let found = await Task.detached(priority: .utility) { () -> Set<UUID> in
            let files = FileManager.default
            let gone = places.filter { !files.fileExists(atPath: $0.1) }.map { ($0.0, Self.resolved($0.1)) }
            let deleted = Set(MissingSongs.deleted(gone.map(\.1), mainFolder: root) { files.fileExists(atPath: $0) })
            return Set(gone.filter { deleted.contains($0.1) }.map(\.0))
        }.value
        guard !isMovingSongs else { return }
        let used = usedTrackIDs
        let now = MissingTracks(removable: found.subtracting(used), kept: found.intersection(used).count)
        if missing != now { missing = now; ownedEdition += 1 }
    }

    /// Closes the line. It comes back when another song goes missing.
    func hideMissing() {
        hiddenMissing = missing.removable
        Preferences.hiddenMissing = hiddenMissing
    }

    /// Shows only the missing songs in the Crate.
    func showMissing() {
        showCrate()
        shelf = .missing
    }

    /// The Remove Missing Songs command: looks again, then asks. Says so when there is nothing to remove.
    func askToRemoveMissing() async {
        sidebar = .crate
        followFolders()
        await findMainFolder()
        await addNewSongs()
        await findMissing()
        if !missing.removable.isEmpty { asksToRemoveMissing = true }
        else if let root = watched?.root, !FileManager.default.fileExists(atPath: root) { notice("Can’t find your music folder") }
        else if missing.kept > 0 { notice("Missing songs are in playlists, sets or Good Mixes") }
        else { notice("No missing songs") }
    }

    /// Takes the missing songs out of the Crate. Unlike Remove from Crate, a file that comes back may join again.
    func removeMissing() async {
        guard !isRemovingMissing else { return }
        isRemovingMissing = true
        defer { isRemovingMissing = false }
        // Look once more: a song can be back, moved, or in a playlist by now.
        await folderCheck?.value
        await addNewSongs()
        await findMissing()
        let gone = tracks.filter { missing.removable.contains($0.uuid) }
        guard !gone.isEmpty else { return notice("No missing songs") }
        removedMissing = gone.map { $0.copy() }
        for track in gone {
            letGo(of: track)
            context.delete(track)
        }
        missing.removable = []
        crateEdition += 1
        saveChanges()
    }

    /// Brings back what Remove took out, with notes, cues, ratings and practice history.
    func undoRemoveMissing() async {
        let taken = Set(tracks.map(\.path))
        for track in removedMissing where !taken.contains(track.path) { context.insert(track) }
        removedMissing = []
        crateEdition += 1
        saveChanges()
        await findMissing()
    }
}

extension Track {
    /// The same track outside the database, to bring it back later. A new property of Track belongs here too:
    /// the self-test counts them.
    func copy() -> Track {
        let new = Track(TrackInfo(path: path))
        new.uuid = uuid
        new.title = title
        new.artist = artist
        new.genre = genre
        new.bpm = bpm
        new.keyCode = keyCode
        new.durationSeconds = durationSeconds
        new.addedAt = addedAt
        new.analysisState = analysisState
        new.originalTitle = originalTitle
        new.originalArtist = originalArtist
        new.namesCleaned = namesCleaned
        new.locked = locked
        new.keyConfidence = keyConfidence
        new.energy = energy
        new.stars = stars
        new.favourite = favourite
        new.tags = tags
        new.notes = notes
        new.source = source
        new.collection = collection
        new.lastPlayed = lastPlayed
        new.markers = markers
        new.cueData = cueData
        new.smallWave = smallWave
        new.codec = codec
        new.bitrate = bitrate
        new.analysisVersion = analysisVersion
        return new
    }

    /// How many properties `copy` takes over, with the path.
    static let copiedProperties = 29
}

/// The line over the Crate's list: how many songs are missing, or that they were removed.
struct MissingBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.showsMissing {
            let count = model.missing.removable.count
            CrateNote(title: "\(songs(count)) \(count == 1 ? "is" : "are") missing", symbol: "questionmark.folder",
                detail: model.missing.kept == 0 ? "The \(count == 1 ? "file is" : "files are") gone from your Mac."
                    : "\(model.missing.kept) more \(model.missing.kept == 1 ? "is" : "are") in a playlist, set or Good Mix and will stay.") {
                if model.shelf != .missing {
                    Button("Show") { model.showMissing() }.help("Show only the missing songs")
                }
                Button("Remove") { Task { await model.removeMissing() } }
                    .disabled(model.isRemovingMissing)
                    .help("Remove these songs from the Crate. You can undo this (⌃⌥⌘⌫)")
                close("Hide until another song goes missing") { model.hideMissing() }
            }
        } else if !model.removedMissing.isEmpty {
            CrateNote(title: "Removed \(songs(model.removedMissing.count))", symbol: "checkmark.circle", detail: "Undo brings back their notes and cues too.") {
                Button("Undo") { Task { await model.undoRemoveMissing() } }.help("Bring the removed songs back (⌥⌘Z)")
                close("Close. The songs stay removed") { model.removedMissing = [] }
            }
        }
    }

    private func songs(_ count: Int) -> String { "\(count.formatted()) \(count == 1 ? "song" : "songs")" }

    private func close(_ help: String, action: @escaping () -> Void) -> some View {
        Button("Close", systemImage: "xmark", action: action).labelStyle(.iconOnly).help(help)
    }

}

/// A line over the Crate's list that says what happened, with buttons.
struct CrateNote<Buttons: View>: View {
    let title: String
    let symbol: String
    let detail: String
    @ViewBuilder let buttons: Buttons

    var body: some View {
        HStack(spacing: Space.md) {
            Image(systemName: symbol).foregroundStyle(.tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).fontWeight(.medium).lineLimit(1)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }.accessibilityElement(children: .combine)
            Spacer(minLength: Space.sm)
            HStack(spacing: Space.sm) { buttons }.fixedSize()
        }
        .padding(.horizontal, Space.lg).padding(.vertical, Space.md).surface()
        .padding(.horizontal, Space.margin).padding(.top, Space.md)
        .gridProbe("missing-bar", area: "crate", edge: nil)
    }
}
