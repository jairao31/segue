import Foundation

/// Makes one list of suggestions from several radios.
public enum SuggestionMix {
    /// Takes the first song of each radio, then the second, and so on. No song comes twice, and none in `leaving` comes at all.
    public static func mix(_ radios: [[FoundSong]], leaving: Set<String> = [], limit: Int) -> [FoundSong] {
        var seen = leaving
        var mixed: [FoundSong] = []
        for place in 0..<(radios.map(\.count).max() ?? 0) {
            for radio in radios where place < radio.count && seen.insert(radio[place].id).inserted {
                mixed.append(radio[place])
                if mixed.count == limit { return mixed }
            }
        }
        return mixed
    }
}

/// A song in the Crate that suggestions are made from.
public struct SuggestionSeed: Equatable, Sendable {
    public var title: String
    public var artist: String
    /// The video id, when the song came from YouTube.
    public var videoID: String?

    public init(title: String, artist: String, videoID: String? = nil) {
        self.title = title
        self.artist = artist
        self.videoID = videoID
    }

    /// The words that find this song.
    public var query: String { artist.isEmpty ? title : "\(artist) \(title)" }

    /// Whether a search result is this song and not just something near it.
    public func matches(_ song: FoundSong) -> Bool {
        let mine = DuplicateFinder.normalize(title), found = DuplicateFinder.normalize(song.title)
        guard !mine.isEmpty, !found.isEmpty else { return false }
        return mine.contains(found) || found.contains(mine)
    }

    /// Takes turns between the pools (played lately, added lately, everything), with one song for each main artist.
    /// Songs whose `query` is in `leaving` were used before.
    public static func pick(from pools: [[SuggestionSeed]], leaving: Set<String> = [], count: Int) -> [SuggestionSeed] {
        var used = Set<String>(), picked: [SuggestionSeed] = []
        var left = pools.map { $0[...] }
        while picked.count < count, left.contains(where: { !$0.isEmpty }) {
            for index in left.indices where picked.count < count {
                while let seed = left[index].popFirst() {
                    let main = seed.artist.split(separator: ",").first.map(String.init) ?? seed.title
                    guard !seed.title.isEmpty, !leaving.contains(seed.query), used.insert(DuplicateFinder.normalize(main)).inserted else { continue }
                    picked.append(seed)
                    break
                }
            }
        }
        return picked
    }
}

/// The artists new releases are looked up for.
public enum MainArtists {
    /// The first artist of each song, the ones with the most songs first.
    public static func most(in artists: [String], count: Int) -> [String] {
        var songs: [String: (name: String, count: Int, first: Int)] = [:]
        for (index, artist) in artists.enumerated() {
            let name = (artist.split(separator: ",").first.map(String.init) ?? "").trimmingCharacters(in: .whitespaces)
            let key = DuplicateFinder.normalize(name)
            guard !key.isEmpty, key != "various artists", key != "unknown artist", key != "unknown" else { continue }
            songs[key, default: (name, 0, index)].count += 1
        }
        return songs.values.sorted { ($1.count, $0.first) < ($0.count, $1.first) }.prefix(count).map(\.name)
    }

    /// Whether a search result is this artist and not one with a similar name.
    public static func isSame(_ a: String, _ b: String) -> Bool { DuplicateFinder.normalize(a) == DuplicateFinder.normalize(b) }
}
