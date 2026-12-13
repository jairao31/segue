import Foundation

/// Finds a genre for a track from MusicBrainz, a free music database run by volunteers.
/// Only the artist and title are sent. The answer is the community's most-used tag for that recording.
public enum GenreLookup {
    /// Broad labels. They are used only when nothing more specific is tagged.
    private static let broad: Set<String> = ["electronic", "pop", "rock", "dance", "electronica", "alternative", "indie", "hip hop"]

    /// Tags that say something other than a style of music.
    private static let notGenres: Set<String> = ["seen live", "favorites", "favourite", "female vocalists", "male vocalists", "dj mix", "mix", "remix", "instrumental"]

    public static let minimumScore = 90

    /// The search address for one recording. Nil when there is no artist or title to look for.
    public static func searchURL(artist: String, title: String) -> URL? {
        func quoted(_ text: String) -> String {
            text.replacingOccurrences(of: "\\", with: " ").replacingOccurrences(of: "\"", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let artist = quoted(artist), title = quoted(title)
        guard !artist.isEmpty, !title.isEmpty else { return nil }
        var parts = URLComponents(string: "https://musicbrainz.org/ws/2/recording/")
        parts?.queryItems = [
            URLQueryItem(name: "query", value: "recording:\"\(title)\" AND artist:\"\(artist)\""),
            URLQueryItem(name: "fmt", value: "json"),
            URLQueryItem(name: "limit", value: "5"),
        ]
        return parts?.url
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
    }

    /// The genre in a search answer, or nil. Only strong matches count: the artist must be in the credit
    /// and the title must agree, so a cover or a namesake does not lend its tags.
    public static func genre(fromSearch data: Data, artist: String, title: String) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let recordings = root["recordings"] as? [[String: Any]] else { return nil }
        let wantedArtist = fold(artist), wantedTitle = fold(NameCleaner.clean(title))
        guard !wantedArtist.isEmpty, !wantedTitle.isEmpty else { return nil }
        var votes: [String: Int] = [:]
        for recording in recordings {
            guard (recording["score"] as? Int ?? 0) >= minimumScore,
                  let recordingTitle = recording["title"] as? String, fold(recordingTitle) == wantedTitle,
                  let credit = recording["artist-credit"] as? [[String: Any]] else { continue }
            let names = credit.compactMap { ($0["name"] as? String) ?? (($0["artist"] as? [String: Any])?["name"] as? String) }
            guard names.contains(where: { fold($0) == wantedArtist || wantedArtist.contains(fold($0)) || fold($0).contains(wantedArtist) }) else { continue }
            for tag in (recording["tags"] as? [[String: Any]]) ?? [] {
                guard let name = (tag["name"] as? String)?.lowercased(), !notGenres.contains(name) else { continue }
                votes[name, default: 0] += (tag["count"] as? Int) ?? 1
            }
        }
        let specific = votes.filter { !broad.contains($0.key) }
        let pool = specific.isEmpty ? votes : specific
        guard let best = pool.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) else { return nil }
        return best.key.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }
}
