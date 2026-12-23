import Foundation

/// One song a DJ played, as the set's page lists it.
public struct SetSong: Identifiable, Equatable, Sendable {
    public let id: Int
    /// Seconds into the set, when the list says so.
    public let start: Int?
    public let artist: String
    public let title: String
    /// DJs write "ID" for a song they do not want to name yet.
    public var isUnknown: Bool { title.isEmpty || title.uppercased() == "ID" }
    public var search: String { [artist, title].filter { !$0.isEmpty }.joined(separator: " ") }

    public init(id: Int, start: Int?, artist: String, title: String) {
        self.id = id; self.start = start; self.artist = artist; self.title = title
    }
}

/// Reads the songs of a DJ set from the video's chapters or its description.
public enum SetListParser {
    public struct Chapter: Equatable, Sendable {
        public let title: String
        public let start: Int
        public init(title: String, start: Int) { self.title = title; self.start = start }
    }

    /// Fewer songs than this is a video with notes, not a set.
    static let minimum = 3

    public static func parse(chapters: [Chapter], description: String, isMusic: Bool = false) -> [SetSong] {
        let fromChapters = chapters.compactMap { song($0.title, start: $0.start) }
        let written = lines(description)
        // Some DJs list only names, without a dash between artist and title. Trust that for music videos only.
        if isMusic, fromChapters.count >= 6, written.count < minimum, fromChapters.filter({ !$0.artist.isEmpty }).count * 2 < fromChapters.count {
            return fromChapters.enumerated().map { SetSong(id: $0.offset, start: $0.element.start, artist: $0.element.artist, title: $0.element.title) }
        }
        // Chapters named "Intro" or "Part 2" say less than a written list with artists.
        let named = fromChapters.filter { !$0.artist.isEmpty }.count
        let best = named >= minimum && named >= written.count ? fromChapters.filter { !$0.artist.isEmpty } : written
        guard best.count >= minimum else { return [] }
        return best.enumerated().map { SetSong(id: $0.offset, start: $0.element.start, artist: $0.element.artist, title: $0.element.title) }
    }

    private static func lines(_ text: String) -> [SetSong] {
        var timed: [SetSong] = [], numbered: [SetSong] = []
        for line in text.components(separatedBy: .newlines) where line.count < 220 {
            if let match = line.firstMatch(of: /(?:^|[\s\[\(])((?:\d{1,2}:)?\d{1,3}:\d{2})(?=$|[\s\]\)\-–—.|])/) {
                let parts = match.1.split(separator: ":").compactMap { Int($0) }
                let start = parts.reduce(0) { $0 * 60 + $1 }
                var rest = line
                rest.removeSubrange(match.range)
                if let song = song(rest, start: start), !song.artist.isEmpty { timed.append(song) }
            } else if line.firstMatch(of: /^\s*#?\d{1,3}\s*[.\)\-:]\s+\S/) != nil, let song = song(line, start: nil), !song.artist.isEmpty {
                numbered.append(song)
            }
        }
        return timed.count >= minimum ? timed : numbered
    }

    static func song(_ raw: String, start: Int?) -> SetSong? {
        guard !raw.contains("http") else { return nil }
        var text = raw.replacing(/[\[\(]\s*[\]\)]/, with: "")
        text = text.replacing(/^[\s•·*|\-–—:.\]\)]+/, with: "")
        text = text.replacing(/^#?\d{1,3}\s*(?:[.\)\]:]\s+|\)\s*[.:]?\s*)/, with: "")
        // The label's handle at the end: "Low Tide@nightlabel".
        text = text.replacing(/\s*@[\w.\-]+\s*$/, with: "")
        text = text.replacing(/^(?:w\/|vs\.?)\s+/, with: "")
        // "[Record Label]" at the end is not part of the name; "[Extended Mix]" is.
        if let tail = text.firstMatch(of: /\s*\[([^\[\]]+)\]\s*$/),
           tail.1.lowercased().firstMatch(of: /mix|remix|edit|dub|version|bootleg|vip|feat|rework/) == nil {
            text.removeSubrange(tail.range)
        }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: " \t|-–—:·•"))
        guard !text.isEmpty else { return nil }
        if let split = text.firstRange(of: /\s+[-–—]\s+/) {
            let artist = text[..<split.lowerBound].trimmingCharacters(in: .whitespaces)
            let title = text[split.upperBound...].trimmingCharacters(in: .whitespaces)
            return SetSong(id: 0, start: start, artist: artist, title: title)
        }
        return SetSong(id: 0, start: start, artist: "", title: text)
    }
}

/// Picks the search result that is most likely the song itself.
public enum SongMatcher {
    static func words(_ text: String) -> Set<String> {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en"))
        return Set(folded.split { !$0.isLetter && !$0.isNumber }.map(String.init)).subtracting(["the", "a", "ft", "feat", "x", "and", "official", "audio", "video"])
    }

    public static func best(for song: SetSong, in results: [PlaylistEntry]) -> PlaylistEntry? {
        guard !song.isUnknown else { return nil }
        guard !words(song.title).isEmpty else { return nil }
        // Some lists are written "Title - Artist", so try the names both ways round.
        let ways = [(words(song.title), words(song.artist)), (words(song.artist), words(song.title))].filter { !$0.0.isEmpty }
        return ways.compactMap { match(title: $0.0, artist: $0.1, in: results) }.max { $0.1 < $1.1 }?.0
    }

    private static func match(title: Set<String>, artist: Set<String>, in results: [PlaylistEntry]) -> (PlaylistEntry, Double)? {
        let wanted = title.union(artist)
        let unwanted: Set<String> = ["cover", "karaoke", "reaction", "live", "slowed", "reverb", "tutorial", "remix", "bootleg", "mashup", "instrumental"]
        let scored = results.compactMap { entry -> (PlaylistEntry, Double)? in
            guard entry.isAvailable else { return nil }
            // A minute of preview or another whole set is not the song.
            if let length = entry.durationSeconds, !(75...900).contains(length) { return nil }
            let name = words(entry.title), all = name.union(words(entry.channel ?? ""))
            let titleHit = Double(title.intersection(name).count) / Double(title.count)
            let artistHit = artist.isEmpty ? 1 : Double(artist.intersection(all).count) / Double(artist.count)
            guard titleHit >= 0.6, artistHit > 0 else { return nil }
            var score = titleHit * 2 + artistHit
            score -= Double(name.intersection(unwanted).subtracting(wanted).count) * 0.6
            if name.contains("extended") { score += 0.15 }
            // Asked for a remix, so the original is second best.
            if !wanted.isDisjoint(with: ["remix", "bootleg", "mashup", "edit"]), !title.isSubset(of: name) { score -= 0.5 }
            return (entry, score)
        }
        guard let top = scored.max(by: { $0.1 < $1.1 }), top.1 >= 1.4 else { return nil }
        return top
    }
}
