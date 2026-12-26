import Foundation
import SwiftData
import SegueKit

/// Songs from YouTube Music that go with the Crate, in shelves. Nothing here needs an account.
@Observable
final class Suggestions {
    struct Shelf: Identifiable, Equatable {
        let id: String
        var title: String
        var detail: String
        var songs: [FoundSong]
    }

    private(set) var shelves: [Shelf] = []
    private(set) var isLoading = false
    /// Said when nothing could be suggested.
    private(set) var problem: String?
    /// Cards show downloads made since then.
    private(set) var loadedAt = Date.distantPast
    /// Answers a question to YouTube Music. Nil goes to the internet; the self-test swaps in a fake.
    @ObservationIgnored var answer: (@Sendable (URLRequest) async -> Data?)?
    @ObservationIgnored private var generation = 0

    static let seedCount = 5
    private static let shelfSize = 20

    /// Asks for songs like each seed. `isOwned` leaves out what the Crate holds. Old shelves stay until the new ones are here.
    func load(from seeds: [SuggestionSeed], isOwned: (FoundSong) -> Bool) async {
        generation += 1
        let mine = generation, ask = answer ?? Self.fetch
        isLoading = true
        problem = nil
        let radios = await withTaskGroup(of: (Int, Radio).self) { group in
            for (index, seed) in seeds.enumerated() { group.addTask { (index, await Self.radio(for: seed, ask: ask)) } }
            var all: [Int: Radio] = [:]
            for await (index, radio) in group { all[index] = radio }
            return seeds.indices.map { all[$0] ?? .unreachable }
        }
        guard mine == generation else { return }
        isLoading = false
        var found: [(seed: SuggestionSeed, songs: [FoundSong])] = []
        for (seed, radio) in zip(seeds, radios) {
            if case .songs(let songs) = radio { found.append((seed, songs.filter { !isOwned($0) })) }
        }
        let picked = SuggestionMix.mix(found.map(\.songs), limit: Self.shelfSize)
        guard !picked.isEmpty else {
            // A failed refresh keeps what is on screen.
            problem = radios.contains(.unreachable) ? "Unable to reach YouTube Music. Check your internet connection and try again."
                : "YouTube Music has no new songs for these tracks. Try again to use others."
            return
        }
        var shown = Set(picked.map(\.id))
        var new = [Shelf(id: "picked", title: "Picked for You", detail: "New songs that go with your Crate", songs: picked)]
        for (seed, songs) in found {
            let rest = SuggestionMix.mix([songs], leaving: shown, limit: Self.shelfSize)
            guard rest.count >= 3 else { continue }
            shown.formUnion(rest.map(\.id))
            new.append(Shelf(id: seed.query, title: "More Like “\(seed.title)”", detail: seed.artist, songs: rest))
        }
        shelves = new
        loadedAt = .now
    }

    func setForTesting(_ shelves: [Shelf], problem: String? = nil) {
        generation += 1
        isLoading = false
        self.shelves = shelves
        self.problem = problem
    }

    private enum Radio: Equatable { case songs([FoundSong]), unknown, unreachable }

    private nonisolated static func radio(for seed: SuggestionSeed, ask: @Sendable (URLRequest) async -> Data?) async -> Radio {
        var id = seed.videoID
        if id == nil {
            guard let page = await ask(MusicSearch.request(for: seed.query)) else { return .unreachable }
            id = MusicSearch.parse(page).prefix(5).first { seed.matches($0) }?.id
        }
        guard let id else { return .unknown }
        guard let data = await ask(MusicSearch.radioRequest(for: id)) else { return .unreachable }
        let songs = MusicSearch.parseRadio(data, from: id)
        return songs.isEmpty ? .unknown : .songs(songs)
    }

    /// Test and snapshot runs never touch the network.
    private nonisolated static func fetch(_ request: URLRequest) async -> Data? {
        guard await !StubTools.requested else { return nil }
        // Without cookies, so questions are not tied together.
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}

extension AppModel {
    func showMusic(_ tab: MusicTab) {
        composer.clear()
        musicTab = tab
        sidebar = .home
    }

    /// Fills the shelves the first time For You is open with something in the Crate.
    func loadSuggestionsIfNeeded() async {
        guard suggestions.shelves.isEmpty, suggestions.problem == nil, !suggestions.isLoading, hasTracks else { return }
        await loadSuggestions()
    }

    func refreshSuggestions() {
        guard !suggestions.isLoading else { return }
        Task { await loadSuggestions() }
    }

    func loadSuggestions() async {
        let seeds = suggestionSeeds()
        guard !seeds.isEmpty else { return }
        let owned = owned(in: [])
        await suggestions.load(from: seeds) { song in
            let link = song.link.absoluteString
            return owned.contains(link: link, title: song.fullName, seconds: song.seconds) || owned.contains(link: link, title: song.title, seconds: song.seconds)
        }
    }

    /// Tracks played lately, tracks added lately, favourites, and anything else, in a new order each time.
    private func suggestionSeeds() -> [SuggestionSeed] {
        let all = tracks
        func pool(_ tracks: some Sequence<Track>) -> [SuggestionSeed] {
            tracks.shuffled().map { SuggestionSeed(title: $0.title, artist: $0.artist, videoID: LinkParser.parse($0.source)?.videoID) }
        }
        let played = all.filter { $0.lastPlayed != nil }.sorted { $0.lastPlayed! > $1.lastPlayed! }.prefix(30)
        let added = all.sorted { $0.addedAt > $1.addedAt }.prefix(60)
        return SuggestionSeed.pick(from: [pool(played), pool(added), pool(all.filter(\.favourite)), pool(all.shuffled().prefix(60))], count: Suggestions.seedCount)
    }
}
