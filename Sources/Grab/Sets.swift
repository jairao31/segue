import AppKit
import Foundation
import SwiftData
import GrabKit

extension Track {
    var setItem: SetItem {
        SetItem(id: uuid.uuidString, title: title, artist: artist, key: key, bpm: bpmValue, durationSeconds: durationSeconds, path: path)
    }
}

extension AppModel {
    var sets: [MixSet] {
        (try? context.fetch(FetchDescriptor<MixSet>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
    }

    var currentSet: MixSet? {
        let all = sets
        return all.first { $0.uuid == currentSetID } ?? all.first
    }

    /// The tracks of a set, in order. A track that left the Crate drops out.
    func items(of set: MixSet) -> [Track] {
        let byID = Dictionary(uniqueKeysWithValues: tracks.map { ($0.uuid.uuidString, $0) })
        return set.trackIDs.compactMap { byID[$0] }
    }

    // MARK: Create, rename, delete

    func beginNewSet() {
        setNameRenames = false
        setNameDraft = "Set \(sets.count + 1)"
        sidebar = .sets
    }

    func beginRenameSet() {
        guard let set = currentSet else { return }
        setNameRenames = true
        setNameDraft = set.name
        sidebar = .sets
    }

    /// Finishes the name alert: makes a new set or renames the open one.
    func commitSetName() {
        defer { setNameDraft = nil }
        let name = (setNameDraft ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if setNameRenames {
            currentSet?.name = name
        } else {
            let set = MixSet(name: name)
            context.insert(set)
            currentSetID = set.uuid
        }
        try? context.save()
    }

    @discardableResult
    func createSet(named name: String) -> MixSet {
        let set = MixSet(name: name)
        context.insert(set)
        try? context.save()
        currentSetID = set.uuid
        return set
    }

    func deleteCurrentSet() {
        guard let set = currentSet else { return }
        context.delete(set)
        try? context.save()
        currentSetID = sets.first?.uuid
    }

    // MARK: Tracks in a set

    /// Adds tracks to a set, at the end. A track already in the set is not added twice. Returns how many were added.
    @discardableResult
    func add(_ tracks: [Track], to set: MixSet) -> Int {
        var added = 0
        for track in tracks where !set.trackIDs.contains(track.uuid.uuidString) {
            set.trackIDs.append(track.uuid.uuidString)
            added += 1
        }
        try? context.save()
        return added
    }

    /// Adds to the open set, making "Set 1" first if there is none.
    func addToCurrentSet(_ tracks: [Track]) {
        let set = currentSet ?? createSet(named: "Set 1")
        currentSetID = set.uuid
        let added = add(tracks, to: set)
        setStatus = added == 0 ? "Already in \(set.name)" : "Added \(added) to \(set.name)"
    }

    func remove(_ track: Track, from set: MixSet) {
        set.trackIDs.removeAll { $0 == track.uuid.uuidString }
        try? context.save()
    }

    func moveTracks(in set: MixSet, from offsets: IndexSet, to destination: Int) {
        // The visible list skips tracks that left the Crate, so move within the ids that still exist.
        let live = items(of: set).map { $0.uuid.uuidString }
        var order = live
        order.move(fromOffsets: offsets, toOffset: destination)
        set.trackIDs = order
        try? context.save()
    }

    func suggestOrderForCurrentSet() {
        guard let set = currentSet else { return }
        let ordered = SetPlanner.suggestedOrder(items(of: set).map(\.setItem))
        set.trackIDs = ordered.map(\.id)
        try? context.save()
        setStatus = "Reordered \(ordered.count) tracks"
    }

    /// Opens the Learn drills with this join as the Practice Pair.
    func practiseJoin(from a: Track, to b: Track) {
        practicePair = (a.uuid, b.uuid)
        practiceMessage = nil
        learnSection = .drills
        learnDrill = "match-ear"
        sidebar = .learn
    }

    // MARK: Export

    func exportCurrentSet() {
        guard let set = currentSet else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(set.name).m3u8"
        panel.message = "Save the set as a playlist. In rekordbox, drag the file into a playlist, or open it from the file browser."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        setStatus = writePlaylist(for: set, to: url) ? "Saved \(url.lastPathComponent)" : "Could not save the playlist"
    }

    @discardableResult
    func writePlaylist(for set: MixSet, to url: URL) -> Bool {
        let text = SetPlanner.m3u(items(of: set).map(\.setItem))
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }
}
