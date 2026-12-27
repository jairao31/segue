import SwiftData
import SwiftUI
import SegueKit

/// The songs that are here already, for the marks in Get Music. The question before a download reads the Crate again.
extension AppModel {
    /// Reads the Crate for the marks. Looking for two thousand files takes a moment, so that happens in the background.
    func refreshOwned() async {
        let songs = tracks.map { (track: $0.uuid, path: $0.path, link: $0.source, artist: $0.artist, title: $0.title, seconds: $0.durationSeconds) }
        let done = ((try? context.fetch(FetchDescriptor<Download>())) ?? []).filter { $0.state == .done && !$0.isOldVideo }
            .map { (link: $0.urlString, path: $0.filePath) }
        ownedSongs = await Task.detached(priority: .userInitiated) { Self.owned(songs, done) }.value
        ownedCopies = [:]
    }

    nonisolated static func owned(_ songs: [(track: UUID, path: String, link: String, artist: String, title: String, seconds: Int)],
                                  _ done: [(link: String, path: String)]) -> OwnedSongs {
        var owned = OwnedSongs()
        func place(_ path: String) -> String { URL(fileURLWithPath: path).deletingLastPathComponent().lastPathComponent }
        for item in done where !item.path.isEmpty && FileManager.default.fileExists(atPath: item.path) { owned.add(link: item.link, place: place(item.path)) }
        for song in songs where FileManager.default.fileExists(atPath: song.path) {
            owned.add(link: song.link, track: song.track, place: place(song.path))
            owned.add(artist: song.artist, title: song.title, seconds: song.seconds, track: song.track, place: place(song.path))
        }
        return owned
    }

    /// The copy that is here of a song Get Music shows, or another version of it.
    func copy(of song: FoundSong) -> OwnedSongs.Copy? { copy(link: song.link.absoluteString, artist: song.artist, title: song.title, seconds: song.seconds) }
    func copy(of entry: PlaylistEntry) -> OwnedSongs.Copy? {
        copy(link: LinkParser.parse(entry.url.absoluteString)?.url.absoluteString ?? entry.url.absoluteString, artist: entry.channel ?? "", title: entry.title, seconds: entry.durationSeconds)
    }

    private func copy(link: String, artist: String, title: String, seconds: Int?) -> OwnedSongs.Copy? {
        let owned = ownedSongs
        if let known = ownedCopies[link] { return known }
        let copy = owned.copy(link: link, artist: artist, title: title, seconds: seconds)
        ownedCopies[link] = .some(copy)
        return copy
    }

    func ownedCount(_ songs: [FoundSong]) -> Int { songs.count { copy(of: $0)?.isSame == true } }
    func ownedCount(_ entries: [PlaylistEntry]) -> Int { entries.count { copy(of: $0)?.isSame == true } }

    func showInCrate(_ copy: OwnedSongs.Copy) {
        if let song = copy.track.flatMap({ track($0) }) { showInCrate(song) }
    }
}

extension OwnedSongs.Copy {
    var words: String { isSame ? "In \(place)" : "Other version in \(place)" }
    /// Songs that are here step back, so the new ones stand out. Another version may still be wanted.
    static let dimmed = 0.65
}

/// "In Melodic": the song is here already. A click shows it in the Crate.
struct OwnedMark: View {
    @Environment(AppModel.self) private var model
    let copy: OwnedSongs.Copy
    /// On a cover there is room for the folder only.
    var isOnCover = false
    /// Off inside a list where the whole row is one button.
    var opens = true
    @State private var hovering = false

    var body: some View {
        if opens, copy.track != nil {
            Button { model.showInCrate(copy) } label: { label }.buttonStyle(.plain).onHover { hovering = $0 }
                .help("\(help)\nClick to show it in the Crate").accessibilityLabel("\(help) Show in Crate")
        } else {
            label.help(help).accessibilityLabel(help)
        }
    }

    private var help: String {
        copy.isSame ? "You already have this song, in “\(copy.place)”."
            : "You have another version of this song, in “\(copy.place)”" + (copy.seconds > 0 ? " (\(StatusText.duration(copy.seconds)))." : ".")
    }

    private var label: some View {
        HStack(spacing: Space.xs) {
            if copy.isSame { Image(systemName: "checkmark").imageScale(.small).fontWeight(.semibold) }
            Text(isOnCover ? (copy.isSame ? copy.place : "Other version") : copy.words).lineLimit(1).truncationMode(.tail)
        }
        .font(isOnCover ? .caption : .callout)
        .padding(.horizontal, isOnCover ? Space.sm : Space.md).padding(.vertical, Space.xs)
        .foregroundStyle(isOnCover ? AnyShapeStyle(.white) : copy.isSame ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
        .background {
            if isOnCover { Capsule().fill(hovering ? Light.scrimHover : Light.scrim) }
            else if copy.isSame { Capsule().fill(hovering ? Light.raisedHover : Light.raised) }
            else { Capsule().fill(hovering ? Light.raised : .clear).stroke(Light.line, lineWidth: 1) }
        }
        .contentShape(.capsule)
    }
}
