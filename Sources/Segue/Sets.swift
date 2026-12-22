import AppKit
import Foundation
import SwiftData
import SegueKit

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
        set.previousOrder = []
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
        set.previousOrder = []
        set.pins.removeAll { $0 == track.uuid.uuidString }
        set.trackIDs.removeAll { $0 == track.uuid.uuidString }
        try? context.save()
    }

    func moveTracks(in set: MixSet, from offsets: IndexSet, to destination: Int) {
        // The visible list skips tracks that left the Crate, so move within the ids that still exist.
        let live = items(of: set).map { $0.uuid.uuidString }
        var order = live
        order.move(fromOffsets: offsets, toOffset: destination)
        set.previousOrder = set.trackIDs
        set.trackIDs = order
        try? context.save()
    }

    func suggestOrderForCurrentSet() {
        guard let set = currentSet else { return }
        let live = items(of: set).map(\.setItem)
        guard live.count == set.trackIDs.count else { problem = "This set contains missing references."; return }
        let pinned = Set(set.pins)
        let ordered = SetPlanner.suggestedOrder(live.filter { !pinned.contains($0.id) })
        var iterator = ordered.makeIterator()
        set.previousOrder = set.trackIDs
        set.trackIDs = live.map { pinned.contains($0.id) ? $0.id : iterator.next()?.id ?? $0.id }
        try? context.save()
        setStatus = "Reordered \(ordered.count) tracks"
    }

    /// Opens the transition coach for the selected join.
    func practiseJoin(from a: Track, to b: Track) {
        coach(a,b)
    }

    func validate(_ set: MixSet) -> Bool {
        let items = items(of: set).map(\.setItem)
        guard !items.isEmpty, items.count == set.trackIDs.count else {
            problem = "The set is empty or some tracks left the Crate. Check the track list."
            return false
        }
        let failed = SetPlanner.exportIssues(items)
        guard failed.isEmpty else {
            problem = "Relink these files before exporting. " + failed.joined(separator: ", ")
            return false
        }
        return true
    }

    func exportNotes() {
        guard let set = currentSet else { return }
        let items = items(of: set).map(\.setItem)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = SetPlanner.safeName(set.name) + " — cues.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var lines = [set.name, "\(set.bars)-bar overlaps · about \(StatusText.duration(SetPlanner.playingTime(items, bars: set.bars)))"]
        for (index, track) in items.enumerated() {
            lines.append("\n\(index + 1). \(track.artist) — \(track.title) · \(track.key?.code ?? "Check key")")
            if index > 0 {
                lines.append(SetPlanner.join(from: items[index-1], to: track).note)
                lines += Transition.plan(items[index-1], track, bars: set.bars)
            }
        }
        do { try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8) }
        catch { problem = error.localizedDescription }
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
        guard validate(set) else { return false }
        let text = SetPlanner.m3u(items(of: set).map(\.setItem))
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }

    // MARK: Export as a folder

    func exportCurrentSetAsFolder() {
        guard let set = currentSet else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Export Here"
        panel.message = "Choose where to put the folder. It holds the tracks in set order and a playlist. Drag the folder into rekordbox."
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        Task { await exportSetAsFolder(set, into: parent) }
    }

    /// Copies the set's tracks, numbered in set order, into a new folder with a playlist that points at the copies.
    /// The originals are never touched.
    @discardableResult
    func exportSetAsFolder(_ set: MixSet, into parent: URL, reveal: Bool = true) async -> (folder: URL, copied: Int, skipped: Int)? {
        guard validate(set) else { return nil }
        let all = items(of: set).map(\.setItem)
        let plan = SetPlanner.copyPlan(all)
        guard !plan.isEmpty else { setStatus = "No tracks to export"; return nil }
        let name = SetPlanner.safeName(set.name)
        setStatus = "Copying 0 of \(plan.count)…"
        let progress: @Sendable (Int) -> Void = { [weak self] done in
            Task { @MainActor in self?.setStatus = "Copying \(done) of \(plan.count)…" }
        }
        let result: (URL, [SetPlanner.Copy])? = await Task.detached {
            let fm = FileManager.default
            var folder = parent.appendingPathComponent(name, isDirectory: true)
            var n = 2
            while fm.fileExists(atPath: folder.path) {
                folder = parent.appendingPathComponent("\(name) \(n)", isDirectory: true)
                n += 1
            }
            do { try fm.createDirectory(at: folder, withIntermediateDirectories: false) } catch { return nil }
            var done: [SetPlanner.Copy] = []
            for (index, copy) in plan.enumerated() {
                let target = folder.appendingPathComponent(copy.fileName)
                if (try? fm.copyItem(atPath: copy.item.path, toPath: target.path)) != nil { done.append(copy) }
                progress(index + 1)
            }
            let text = SetPlanner.m3u(for: done, in: folder.path)
            let list = folder.appendingPathComponent("\(name).m3u8")
            do { try text.write(to: list, atomically: true, encoding: .utf8) } catch { return nil }
            return (folder, done)
        }.value
        guard let (folder, done) = result else { setStatus = "Could not export the folder"; return nil }
        let skipped = plan.count - done.count
        setStatus = skipped == 0 ? "Exported \(done.count) tracks to \(folder.lastPathComponent)"
                                 : "Exported \(done.count) tracks to \(folder.lastPathComponent), \(skipped) could not be copied"
        if reveal { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
        return (folder, done.count, skipped)
    }
}
