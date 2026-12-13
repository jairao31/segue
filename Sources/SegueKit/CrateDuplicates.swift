import Foundation

/// Finds tracks in the Crate that are the same song added twice.
/// Two tracks match when artist and title agree after tidying, and their lengths are close.
/// Different versions do not match: "(Radio Edit)" and "(Extended Mix)" stay apart.
public enum CrateDuplicates {
    public struct Candidate: Equatable, Sendable {
        public let id: String
        public let artist: String
        public let title: String
        public let durationSeconds: Int

        public init(id: String, artist: String, title: String, durationSeconds: Int) {
            self.id = id
            self.artist = artist
            self.title = title
            self.durationSeconds = durationSeconds
        }
    }

    /// Lengths this close, in seconds, count as the same recording.
    public static let lengthTolerance = 3

    /// Lowercase letters and digits only, with accents folded: "Beyoncé - Halo!" and "beyonce halo" agree.
    static func fingerprint(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init).joined()
    }

    /// The artist and title a track would have after name cleanup, so a messy copy still lines up with a clean one.
    static func effectiveName(of candidate: Candidate) -> (artist: String, title: String) {
        if let change = NameCleaner.suggestion(id: candidate.id, artist: candidate.artist, title: candidate.title) {
            return (change.newArtist, change.newTitle)
        }
        return (NameCleaner.clean(candidate.artist), NameCleaner.clean(candidate.title))
    }

    /// Groups of two or more tracks that look like the same song. Each group keeps the order it was given in.
    public static func groups(in candidates: [Candidate]) -> [[String]] {
        var byName: [String: [Candidate]] = [:]
        var order: [String] = []
        for candidate in candidates {
            let name = effectiveName(of: candidate)
            let title = fingerprint(name.title)
            guard !title.isEmpty else { continue }
            let key = fingerprint(name.artist) + "|" + title
            if byName[key] == nil { order.append(key) }
            byName[key, default: []].append(candidate)
        }
        var result: [[String]] = []
        for key in order {
            // Within one name, split into runs of similar length. Unknown lengths join any run.
            var runs: [[Candidate]] = []
            for candidate in byName[key] ?? [] {
                if let index = runs.firstIndex(where: { run in
                    guard let first = run.first(where: { $0.durationSeconds > 0 }), candidate.durationSeconds > 0 else { return true }
                    return abs(first.durationSeconds - candidate.durationSeconds) <= lengthTolerance
                }) {
                    runs[index].append(candidate)
                } else {
                    runs.append([candidate])
                }
            }
            result += runs.filter { $0.count > 1 }.map { $0.map(\.id) }
        }
        return result
    }
}
