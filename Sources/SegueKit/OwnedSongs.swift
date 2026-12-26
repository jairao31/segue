import Foundation

/// The songs that are on this Mac already, in any folder.
/// A song counts as owned when its link was downloaded before, or when its name and length match.
public struct OwnedSongs: Sendable {
    private struct Copy {
        var seconds: Int
        var track: UUID?
    }

    private var links: [String: Copy] = [:]
    /// Copies by title, and by artist and title together.
    private var byTitle: [String: [Copy]] = [:]
    private var byFullName: [String: [Copy]] = [:]

    public init() {}

    public mutating func add(link: String, track: UUID? = nil) {
        if !link.isEmpty, track != nil || links[link] == nil { links[link] = Copy(seconds: 0, track: track) }
    }

    public mutating func add(artist: String, title: String, seconds: Int, track: UUID? = nil) {
        let title = DuplicateFinder.normalize(title), artist = DuplicateFinder.normalize(artist)
        guard !title.isEmpty else { return }
        let copy = Copy(seconds: seconds, track: track)
        byTitle[title, default: []].append(copy)
        if !artist.isEmpty { byFullName[artist + title, default: []].append(copy) }
    }

    /// A title alone is not enough: many songs share one. Its length must match too.
    /// A video named "Artist - Title" may have an unknown length.
    public func contains(link: String, title: String, seconds: Int?) -> Bool {
        find(link: link, title: title, seconds: seconds) != nil
    }

    /// The Crate's track for a song from a search.
    public func track(for song: FoundSong) -> UUID? {
        (find(link: song.link.absoluteString, title: song.fullName, seconds: song.seconds)
            ?? find(link: "", title: song.title, seconds: song.seconds))?.track
    }

    private func find(link: String, title: String, seconds: Int?) -> Copy? {
        if let copy = links[link] { return copy }
        let name = DuplicateFinder.normalize(title)
        guard !name.isEmpty else { return nil }
        let wanted = seconds ?? 0
        func close(_ length: Int) -> Bool { length > 0 && wanted > 0 && abs(length - wanted) <= 2 }
        return byFullName[name]?.first { $0.seconds == 0 || wanted == 0 || close($0.seconds) }
            ?? byTitle[name]?.first { close($0.seconds) }
    }
}
