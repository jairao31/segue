import Foundation

/// The songs that are on this Mac already, in any folder.
/// A song counts as owned when its link was downloaded before, or when its name and length match.
public struct OwnedSongs: Sendable {
    private var links: Set<String> = []
    /// Lengths in seconds by title, and by artist and title together.
    private var byTitle: [String: [Int]] = [:]
    private var byFullName: [String: [Int]] = [:]

    public init() {}

    public mutating func add(link: String) {
        if !link.isEmpty { links.insert(link) }
    }

    public mutating func add(artist: String, title: String, seconds: Int) {
        let title = DuplicateFinder.normalize(title), artist = DuplicateFinder.normalize(artist)
        guard !title.isEmpty else { return }
        byTitle[title, default: []].append(seconds)
        if !artist.isEmpty { byFullName[artist + title, default: []].append(seconds) }
    }

    /// A title alone is not enough: many songs share one. Its length must match too.
    /// A video named "Artist - Title" may have an unknown length.
    public func contains(link: String, title: String, seconds: Int?) -> Bool {
        if links.contains(link) { return true }
        let name = DuplicateFinder.normalize(title)
        guard !name.isEmpty else { return false }
        let wanted = seconds ?? 0
        func close(_ length: Int) -> Bool { length > 0 && wanted > 0 && abs(length - wanted) <= 2 }
        return byTitle[name]?.contains(where: close) == true
            || byFullName[name]?.contains { $0 == 0 || wanted == 0 || close($0) } == true
    }
}
