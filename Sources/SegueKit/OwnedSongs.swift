import Foundation

/// The songs that are on this Mac already, in any folder.
/// A song counts as owned when its link was downloaded before, or when its name and length match.
public struct OwnedSongs: Equatable, Sendable {
    /// The copy that is here.
    public struct Copy: Equatable, Sendable {
        /// The Crate's track, when the Crate has it.
        public var track: UUID?
        /// The name of the folder it is in.
        public var place: String
        public var seconds: Int
        /// False for another version of the song, like an extended mix.
        public var isSame: Bool

        public init(track: UUID? = nil, place: String, seconds: Int, isSame: Bool = true) {
            self.track = track
            self.place = place
            self.seconds = seconds
            self.isSame = isSame
        }
    }

    private var links: [String: Copy] = [:]
    /// Copies by title, and by artist and title together.
    private var byTitle: [String: [Copy]] = [:]
    private var byFullName: [String: [Copy]] = [:]
    /// Copies by the name without version, guests and the like.
    private var byCore: [String: [Named]] = [:]
    private struct Named: Equatable, Sendable { let name: SongName, copy: Copy }

    public init() {}

    public mutating func add(link: String, track: UUID? = nil, place: String = "") {
        if !link.isEmpty, track != nil || links[link] == nil { links[link] = Copy(track: track, place: place, seconds: 0) }
    }

    public mutating func add(artist: String, title: String, seconds: Int, track: UUID? = nil, place: String = "") {
        let name = SongName(artist: artist, title: title)
        let title = DuplicateFinder.normalize(title), artist = DuplicateFinder.normalize(artist)
        guard !title.isEmpty else { return }
        let copy = Copy(track: track, place: place, seconds: seconds)
        byTitle[title, default: []].append(copy)
        if !artist.isEmpty { byFullName[artist + title, default: []].append(copy) }
        byCore[name.core, default: []].append(Named(name: name, copy: copy))
    }

    /// A title alone is not enough: many songs share one. Its length must match too.
    /// A video named "Artist - Title" may have an unknown length.
    public func contains(link: String, title: String, seconds: Int?) -> Bool {
        copy(link: link, title: title, seconds: seconds)?.isSame == true
    }

    /// The Crate's track that makes `contains` true, when the Crate has one.
    public func track(link: String, title: String, seconds: Int?) -> UUID? {
        copy(link: link, title: title, seconds: seconds).flatMap { $0.isSame ? $0.track : nil }
    }

    /// The copy of a song, or else another version of it. `title` can also be "Artist - Title".
    public func copy(link: String, artist: String = "", title: String, seconds: Int?) -> Copy? {
        if let copy = links[link] { return copy }
        let short = DuplicateFinder.normalize(title), artistName = DuplicateFinder.normalize(artist)
        guard !short.isEmpty else { return nil }
        let wanted = seconds ?? 0
        func close(_ length: Int) -> Bool { length > 0 && wanted > 0 && abs(length - wanted) <= 2 }
        let full = (byFullName[artistName + short] ?? []) + (artistName.isEmpty ? [] : byFullName[short] ?? [])
        if let copy = full.first(where: { $0.seconds == 0 || wanted == 0 || close($0.seconds) }) ?? byTitle[short]?.first(where: { close($0.seconds) }) { return copy }

        // Spelled in another way, or another version. Then an artist must be the same.
        let name = SongName(artist: artist, title: title)
        let others = (byCore[name.core] ?? []).filter { !$0.name.artists.isDisjoint(with: name.artists) }
        if let same = others.first(where: { $0.name.version == name.version && close($0.copy.seconds) }) { return same.copy }
        // The closest in length.
        guard var other = others.min(by: { abs($0.copy.seconds - wanted) < abs($1.copy.seconds - wanted) })?.copy else { return nil }
        other.isSame = false
        return other
    }
}
