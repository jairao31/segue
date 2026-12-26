import Foundation

public enum HistorySearch {
    /// Ignores case and accents. An empty query matches everything.
    public static func matches(title: String, query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        return title.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}
