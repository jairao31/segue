import CoreTransferable
import Foundation
import SegueKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Songs that went to another folder, for Undo.
struct MovedSongs: Equatable {
    struct Move: Equatable {
        let song: UUID
        var from: String
        var to: String
    }
    /// How long the line about them stays.
    static let lineStays = Duration.seconds(10)
    let id = UUID()
    var moves: [Move]
    var folder: String
    /// The line over the list closes by itself. Undo in the File menu stays.
    var showsLine = true
}

/// A song dragged out of the Crate's list. Only Segue's folders take it.
nonisolated struct DraggedSong: Codable, Transferable {
    let id: UUID
    static var transferRepresentation: some TransferRepresentation { CodableRepresentation(contentType: .segueSong) }
}

extension UTType {
    /// Declared in Info.plist.in too.
    nonisolated static let segueSong = UTType(exportedAs: "com.jaiganeshrao.segue.song")
}

/// Moving songs of the Crate to another watched folder. The files move, and the songs keep everything Segue knows about them.
extension AppModel {
    /// The songs a drag stands for: all selected ones when it started on one of them.
    func songs(dragged ids: [UUID]) -> [UUID] {
        crateMulti.isDisjoint(with: ids) ? ids : Array(crateMulti.union(ids))
    }

    /// The Move to Folder command.
    func askToMoveSongs() {
        let ids = crateMulti.count > 1 ? Array(crateMulti) : [crateSelection].compactMap { $0 }
        guard watched != nil else { sidebar = .crate; showsWatchedFolders = true; return }
        if !ids.isEmpty { folderRequest = FolderRequest(job: .move(ids)) }
    }

    /// Moves the files into a watched folder. "" is the main folder itself. Songs that are there already stay where they are.
    func moveSongs(_ ids: [UUID], to name: String) async {
        guard !isMovingSongs, !ids.isEmpty else { return }
        followFolders()
        guard let watched, let folder = url(ofFolder: name) else { return }
        guard FileManager.default.fileExists(atPath: watched.root) else { problem = awayMessage; return }
        let title = folder.lastPathComponent
        guard FileManager.default.fileExists(atPath: folder.path) else { problem = "“\(title)” is not in “\(URL(fileURLWithPath: watched.root).lastPathComponent)” any more."; return }
        let wanted = Set(ids), songs = tracks.filter { wanted.contains($0.uuid) && crateFolder(of: $0) != name }
        guard !songs.isEmpty else { return notice("Already in “\(title)”") }
        let here = songs.filter(\.fileExists)
        let done = await relocate(here.map { MovedSongs.Move(song: $0.uuid, from: $0.path, to: folder.appending(path: $0.fileURL.lastPathComponent).path) })
        if !done.isEmpty { movedSongs = MovedSongs(moves: done, folder: title) }
        var words: [String] = []
        let failed = here.count - done.count, missing = songs.count - here.count
        if failed > 0 { words.append("Unable to move \(count(failed)) to “\(title)”. Check that you can write to that folder.") }
        if missing > 0 { words.append("\(count(missing)) \(missing == 1 ? "has" : "have") no file to move. Relink \(missing == 1 ? "it" : "them") first.") }
        if !words.isEmpty { problem = words.joined(separator: " ") }
    }

    /// Puts the songs back in the folders they came from.
    func undoMoveSongs() async {
        guard let moved = movedSongs, !isMovingSongs else { return }
        movedSongs = nil
        let back = moved.moves.filter { track($0.song)?.path == $0.to }.map { MovedSongs.Move(song: $0.song, from: $0.to, to: $0.from) }
        let done = await relocate(back)
        if done.count < back.count { problem = "Unable to move \(count(back.count - done.count)) back. Look for \(back.count - done.count == 1 ? "it" : "them") in “\(moved.folder)”." }
    }

    private func count(_ number: Int) -> String { "\(number.formatted()) \(number == 1 ? "song" : "songs")" }

    /// Moves each file and then tells every place that keeps its path. Gives the moves that worked, with the names the files got.
    private func relocate(_ moves: [MovedSongs.Move]) async -> [MovedSongs.Move] {
        // The check of the folders waits: half-way it would see moved songs as new or missing ones.
        isMovingSongs = true
        let done = await Task.detached(priority: .userInitiated) {
            moves.compactMap { move -> MovedSongs.Move? in
                let target = URL(fileURLWithPath: move.to), folder = target.deletingLastPathComponent()
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                return Self.moveFile(URL(fileURLWithPath: move.from), into: folder, named: target.lastPathComponent).map { MovedSongs.Move(song: move.song, from: move.from, to: $0.path) }
            }
        }.value
        isMovingSongs = false
        guard !done.isEmpty else { return [] }
        let new = Dictionary(done.map { (Self.resolved($0.from), $0.to) }, uniquingKeysWith: { a, _ in a })
        for item in (try? context.fetch(FetchDescriptor<Download>())) ?? [] where !item.filePath.isEmpty {
            // The old place is gone, so only its folder can still be resolved.
            guard let path = new[Self.resolved(item.filePath)] ?? done.first(where: { $0.from == item.filePath })?.to else { continue }
            item.filePath = path
            item.folderPath = URL(fileURLWithPath: path).deletingLastPathComponent().path
        }
        for move in done {
            guard let track = track(move.song) else { continue }
            track.path = move.to
            analyseAgainWhenFree(track)
        }
        // Many rows can leave the list at once, so the Crate makes a new table and slides nothing.
        crateEdition += 1
        ownedEdition += 1
        saveChanges()
        checkFolders()
        return done
    }
}

/// "Move to Folder" in the menu of songs in the Crate.
struct MoveToFolderMenu: View {
    /// Handed in: Table rows can draw without an environment.
    let model: AppModel
    let tracks: [Track]

    var body: some View {
        if model.watched != nil {
            Menu("Move to Folder") {
                ForEach(model.crateFolders, id: \.self) { folder in
                    Button(folder.isEmpty ? "Not in a Subfolder" : folder) { let ids = tracks.map(\.uuid); Task { await model.moveSongs(ids, to: folder) } }
                        .disabled(tracks.allSatisfy { model.crateFolder(of: $0) == folder })
                }
                Divider()
                Button("New Folder…") { model.folderRequest = FolderRequest(job: .move(tracks.map(\.uuid))) }
            }
        }
    }
}

/// The line over the Crate's list after songs moved.
struct MovedBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let moved = model.movedSongs, moved.showsLine { MovedLine(moved: moved).id(moved.id) }
    }
}

private struct MovedLine: View {
    @Environment(AppModel.self) private var model
    let moved: MovedSongs
    @State private var isUnderPointer = false

    var body: some View {
        let count = moved.moves.count
        CrateNote(title: "Moved \(count == 1 ? "“\(model.track(moved.moves[0].song)?.title ?? "1 song")”" : "\(count.formatted()) songs") to \(moved.folder)", symbol: "folder.fill",
                  detail: "Already in rekordbox? Choose File > Display All Missing Files there, then Auto Relocate.") {
            Button("Undo") { Task { await model.undoMoveSongs() } }.help("Move \(count == 1 ? "the song" : "the songs") back (⌥⇧⌘Z)")
            Button("Close", systemImage: "xmark") { close() }.labelStyle(.iconOnly).help("Close. The songs stay in \(moved.folder)")
        }
        .onHover { isUnderPointer = $0 }
        // The wait starts again when the pointer leaves, so nobody loses the line while they read it.
        .task(id: isUnderPointer) {
            guard !isUnderPointer, (try? await Task.sleep(for: MovedSongs.lineStays)) != nil else { return }
            close()
        }
    }

    private func close() {
        if model.movedSongs?.id == moved.id { model.movedSongs?.showsLine = false }
    }
}
