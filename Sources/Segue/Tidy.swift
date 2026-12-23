import Foundation
import SwiftData
import SegueKit

enum TidyTab: String, CaseIterable, Identifiable {
    case names, duplicates, genres
    var id: String { rawValue }
    var title: String {
        switch self {
        case .names: "Names"
        case .duplicates: "Duplicates"
        case .genres: "Genres"
        }
    }
}

/// Tidy Crate: cleaner names, copies that appear twice, and genres that are missing.
/// Nothing here renames a file or changes a tag. It only changes what the Crate shows.
extension AppModel {
    // MARK: Names

    /// Tracks whose title or artist would change.
    var nameChanges: [NameCleaner.Change] {
        tracks.compactMap { NameCleaner.suggestion(id: $0.uuid.uuidString, artist: $0.artist, title: $0.title) }
    }

    /// Cleans the names of every track that needs it. The old names are kept, so Restore Names can bring them back.
    @discardableResult
    func cleanNames() -> Int {
        let changes = Dictionary(uniqueKeysWithValues: nameChanges.map { ($0.id, $0) })
        var count = 0
        for track in tracks {
            guard let change = changes[track.uuid.uuidString] else { continue }
            if !track.namesCleaned {
                track.originalTitle = track.title
                track.originalArtist = track.artist
                track.namesCleaned = true
            }
            track.title = change.newTitle
            track.artist = change.newArtist
            count += 1
        }
        try? context.save()
        return count
    }

    var hasCleanedNames: Bool {
        // The menu asks this often, so count in the database instead of loading every track.
        ((try? context.fetchCount(FetchDescriptor<Track>(predicate: #Predicate { $0.originalTitle != "" }))) ?? 0) > 0
    }

    /// Puts back the names the files had when they were added. Returns how many tracks changed.
    @discardableResult
    func restoreNames() -> Int {
        var count = 0
        for track in tracks where track.namesCleaned {
            track.title = track.originalTitle
            track.artist = track.originalArtist
            track.originalTitle = ""
            track.originalArtist = ""
            track.namesCleaned = false
            count += 1
        }
        try? context.save()
        return count
    }

    // MARK: Duplicates

    /// Groups of tracks that look like one song added more than once.
    var duplicateGroups: [[Track]] {
        let all = tracks
        let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.uuid.uuidString, $0) })
        let candidates = all.map { CrateDuplicates.Candidate(id: $0.uuid.uuidString, artist: $0.artist, title: $0.title, durationSeconds: $0.durationSeconds) }
        return CrateDuplicates.groups(in: candidates).map { $0.compactMap { byID[$0] } }
    }

    // MARK: Genres

    /// Tracks with an artist and a title but no genre. A track by "Unknown" has nothing to look up.
    var tracksMissingGenre: [Track] {
        tracks.filter { track in
            let artist = track.artist.trimmingCharacters(in: .whitespaces).lowercased()
            return track.shownGenre.isEmpty && !artist.isEmpty && artist != "unknown" && !track.title.isEmpty
        }
    }

    /// Looks up each missing genre on MusicBrainz, one a second as the service asks.
    /// Only the artist and title leave the Mac. A genre already on a track is never replaced.
    func findGenres() {
        guard tidyTask == nil else { return }
        let work = tracksMissingGenre.map { (id: $0.uuid, artist: $0.artist, title: $0.title) }
        guard !work.isEmpty else { return }
        let custom = genreSearch
        tidyTask = Task { @MainActor [weak self] in
            var found = 0
            var failed = 0
            for (index, item) in work.enumerated() {
                guard let self, !Task.isCancelled else { break }
                self.tidyStatus = "Looking up \(index + 1) of \(work.count)…"
                if let url = GenreLookup.searchURL(artist: item.artist, title: NameCleaner.clean(item.title)) {
                    let data: Data?
                    if let custom { data = await custom(url) } else { data = await Self.fetchGenreSearch(url) }
                    if data == nil { failed += 1 }
                    if let data, let genre = GenreLookup.genre(fromSearch: data, artist: item.artist, title: item.title),
                       let track = self.track(item.id), track.shownGenre.isEmpty {
                        track.genre = genre
                        found += 1
                    }
                }
                if custom == nil, index < work.count - 1 { try? await Task.sleep(for: .seconds(1.1)) }
            }
            guard let self else { return }
            try? self.context.save()
            let summary = found == 0 ? "No genres found." : "Found \(found) of \(work.count) genres."
            let unreached = "Couldn’t reach MusicBrainz for \(failed) of \(work.count) tracks. Try again later."
            self.tidyStatus = failed == 0 ? summary : found == 0 ? unreached : "\(summary) \(unreached)"
            self.tidyTask = nil
        }
    }

    func stopFindingGenres() {
        tidyTask?.cancel()
        tidyTask = nil
        tidyStatus = nil
    }

    nonisolated static func fetchGenreSearch(_ url: URL) async -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("Segue/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}
