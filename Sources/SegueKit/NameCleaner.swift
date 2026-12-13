import Foundation

/// Tidies the names downloads and file shares leave behind: "01_Artist_-_Title_[FREE DL]_320kbps".
/// It works on text only. It never renames a file and never touches a tag.
public enum NameCleaner {
    /// Bracketed or loose phrases that say where a file came from, not what it is.
    /// Remix and version words are left alone: "(Extended Mix)" is part of the title.
    private static let junk: [String] = [
        #"[\[\(]\s*free\s*(?:d/?l|download)\s*[\]\)]"#,
        #"[\[\(]\s*(?:official\s*)?(?:audio|video|music\s*video|lyrics?|visuali[sz]er)\s*[\]\)]"#,
        #"[\[\(]\s*(?:promo|premiere|exclusive|out\s*now|hd|hq|4k)\s*[\]\)]"#,
        #"[\[\(]\s*\d{2,3}\s*k(?:bps)?\s*[\]\)]"#,
        #"(?<![\w])\d{2,3}\s*kbps\b"#,
        #"\bfree\s*(?:d/?l|download)\b"#,
        #"\bwww\.\S+"#,
        #"\b(?:https?://)\S+"#,
        #"\(\s*(?:copy|\d)\s*\)\s*$"#,
    ]

    /// Cleans one piece of text: junk phrases, underscores, doubled spaces, empty brackets, odd dashes.
    public static func clean(_ text: String) -> String {
        var result = text
        // Underscores and dots between words are spaces. A dot inside "feat." or "Vol." stays.
        result = result.replacingOccurrences(of: "_", with: " ")
        for pattern in junk {
            result = result.replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive])
        }
        result = result.replacingOccurrences(of: "[\u{2013}\u{2014}]", with: "-", options: .regularExpression)
        result = result.replacingOccurrences(of: #"\s*-{2,}\s*"#, with: " - ", options: .regularExpression)
        result = result.replacingOccurrences(of: #"[\[\(]\s*[\]\)]"#, with: " ", options: .regularExpression)
        result = result.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return result.trimmingCharacters(in: CharacterSet(charactersIn: " -").union(.whitespacesAndNewlines))
    }

    /// Drops a leading track number: "01 - ", "07. ", "12) ", and "03 " when "Artist - Title" follows.
    /// A bare number stays when nothing marks it as a track number, so "99 Problems" and "21 Guns" keep theirs.
    static func dropTrackNumber(_ text: String) -> String {
        let marked = text.replacingOccurrences(of: #"^\s*\d{1,3}\s*[-.)]\s*(?=\S)"#, with: "", options: .regularExpression)
        if marked != text { return marked }
        let bare = text.replacingOccurrences(of: #"^\s*\d{1,3}\s+(?=\D)"#, with: "", options: .regularExpression)
        return bare.contains(" - ") ? bare : text
    }

    /// Splits "Artist - Title" at its first dash that has spaces around it.
    public static func split(_ text: String) -> (artist: String, title: String)? {
        guard let range = text.range(of: " - ") else { return nil }
        let artist = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
        let title = String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        guard !artist.isEmpty, !title.isEmpty else { return nil }
        return (artist, title)
    }

    /// One proposed change to a track's name.
    public struct Change: Equatable, Sendable, Identifiable {
        public let id: String
        public let oldArtist: String
        public let oldTitle: String
        public let newArtist: String
        public let newTitle: String

        public var oldText: String { oldArtist.isEmpty ? oldTitle : "\(oldArtist) - \(oldTitle)" }
        public var newText: String { newArtist.isEmpty ? newTitle : "\(newArtist) - \(newTitle)" }
    }

    /// The cleaned artist and title for a track, or nil when they are already clean.
    /// A track with no artist and a title like "Artist - Title" is split in two.
    public static func suggestion(id: String, artist: String, title: String) -> Change? {
        var newTitle = clean(dropTrackNumber(clean(title)))
        var newArtist = clean(artist)
        if newArtist.isEmpty, let parts = split(newTitle) {
            newArtist = parts.artist
            newTitle = parts.title
        } else if !newArtist.isEmpty, let parts = split(newTitle),
                  parts.artist.caseInsensitiveCompare(newArtist) == .orderedSame {
            // "Daft Punk" and "Daft Punk - One More Time": the artist is in the title twice.
            newTitle = parts.title
        }
        if newTitle.isEmpty { return nil }
        if newArtist == artist, newTitle == title { return nil }
        return Change(id: id, oldArtist: artist, oldTitle: title, newArtist: newArtist, newTitle: newTitle)
    }
}
