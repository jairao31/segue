import SwiftData
import SwiftUI
import SegueKit

/// The songs that are here already, for the marks in Home. The question before a download reads the Crate again.
extension AppModel {
    /// Reads the Crate for the marks. Looking for two thousand files takes a moment, so that happens in the background.
    func refreshOwned() async {
        let songs = tracks.map { (track: $0.uuid, path: $0.path, link: $0.source, artist: $0.artist, title: $0.title, seconds: $0.durationSeconds) }
        let done = ((try? context.fetch(FetchDescriptor<Download>())) ?? []).filter { $0.state == .done && !$0.isOldVideo }
            .map { (link: $0.urlString, path: $0.filePath) }
        let before = ownedSongs
        let now = await Task.detached(priority: .userInitiated) { let now = Self.owned(songs, done); return now == before ? nil : now }.value
        // The same songs as before: nothing on the page has to be drawn again.
        guard let now else { return }
        ownedCopies = [:]
        ownedSongs = now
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

    /// The copy that is here of a song Home shows, or another version of it.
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

    /// Plays the file that is here, or pauses it. The page stays.
    func listen(to track: Track) {
        if player.id == track.uuid { player.toggle() } else { preview(track) }
    }

    /// From the card of a song that is here. The results stay, and a playlist's window closes first.
    func openInCrate(_ track: Track) {
        ownedCard = nil
        composer.showsItems = false
        showInCrate(track)
    }
}

extension OwnedSongs.Copy {
    var words: String { isSame ? "In \(place)" : "Other version in \(place)" }
    /// Songs that are here step back, so the new ones stand out. Another version may still be wanted.
    static let dimmed = 0.65
}

/// "In Melodic": the song is here already. A click opens a card with the file that is here.
struct OwnedMark: View {
    @Environment(AppModel.self) private var model
    let copy: OwnedSongs.Copy
    /// The song on the page, so one card is open at a time.
    let song: String
    /// On a cover there is room for the folder only.
    var isOnCover = false
    /// Only the look, for a card the pointer is not on.
    var isStill = false
    @State private var hovering = false

    var body: some View {
        if isStill {
            label
        } else if copy.track != nil {
            let isOpen = Binding(get: { model.ownedCard == song }, set: { if $0 { model.ownedCard = song } else if model.ownedCard == song { model.ownedCard = nil } })
            Button { isOpen.wrappedValue.toggle() } label: { label }.buttonStyle(.plain).onHover { hovering = $0 }
                .help("\(help)\nClick to listen to it").accessibilityLabel("\(help) Show details")
                .popover(isPresented: isOpen, arrowEdge: .bottom) { OwnedCard(copy: copy) }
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

/// The file that is here: what it is, a way to hear it, and the way to the Crate.
private struct OwnedCard: View {
    @Environment(AppModel.self) private var model
    let copy: OwnedSongs.Copy

    var body: some View {
        if let track = copy.track.flatMap({ model.track($0) }) {
            VStack(alignment: .leading, spacing: Space.lg) {
                Text(copy.isSame ? "You already have this song" : "You have another version").font(.callout).foregroundStyle(.secondary)
                HStack(spacing: Space.md) {
                    Cover(track: track, size: 72)
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(track.title).font(.headline).lineLimit(2).help(track.title)
                        Text(track.artist.isEmpty ? "Unknown artist" : track.artist).foregroundStyle(.secondary).lineLimit(1).help(track.artist)
                        HStack(spacing: Space.sm) {
                            KeyBadge(key: track.key, unsure: track.keyIsUnsure)
                            if let bpm = track.bpmValue { Text("\(bpm.formatted(.number.precision(.fractionLength(0...1)))) BPM").font(.callout).monospacedDigit().foregroundStyle(.secondary) }
                        }
                    }
                }
                VStack(spacing: Space.sm) {
                    LabeledContent("Folder") { Text(copy.place).lineLimit(1).help(track.path) }
                    LabeledContent("Length") { Text(StatusText.duration(track.durationSeconds)).monospacedDigit() }
                    if !format(track).isEmpty { LabeledContent("Format") { Text(format(track)).monospacedDigit() } }
                    LabeledContent("Added") { Text(track.addedAt.formatted(date: .abbreviated, time: .omitted)) }
                }
                HStack(spacing: Space.sm) {
                    let playing = model.player.id == track.uuid && model.player.playing
                    Button { model.listen(to: track) } label: { Label(playing ? "Pause" : "Listen", systemImage: playing ? "pause.fill" : "play.fill") }
                        .mainAction().controlSize(.large).help(playing ? "Pause this song" : "Play the file that is on this Mac")
                    Spacer(minLength: 0)
                    Button("Show in Crate", systemImage: "music.note.list") { model.openInCrate(track) }.controlSize(.large)
                        .help("Go to this song in the Crate and see what mixes with it")
                }
            }
            .padding(Space.lg).frame(width: 320)
            .sheetLook().noInitialFocus()
            // Lighter than the page it lies on. Without a shadow of its own, the dark one had no edge.
            .presentationBackground { ZStack { StudioStyle.panel; Light.zone } }
        }
    }

    private func format(_ track: Track) -> String {
        [track.codec.uppercased(), track.bitrate > 0 ? "\(track.bitrate) kbps" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
