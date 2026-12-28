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

    /// What Home shows for one folder, or for the whole Crate.
    struct Page {
        var shelves: [Shelf] = []
        var isLoading = false
        /// Said when nothing could be suggested.
        var problem: String?
        /// Cards show downloads made since then.
        var loadedAt = Date.distantPast
        /// More shelves come when the person scrolls down.
        var canAdd = false
        var isAdding = false
        /// The songs its shelves were made from.
        var used: Set<String> = []
        /// A newer load makes the answers of an older one worthless.
        var generation = 0
    }

    /// Each folder keeps its page until Refresh. The whole Crate is under "".
    private var pages: [String: Page] = [:]
    /// The watched folder the suggestions go with. Nil is the whole Crate, For You.
    var folder: String?

    private var page: Page { pages[folder ?? ""] ?? Page() }
    var shelves: [Shelf] { page.shelves }
    var isLoading: Bool { page.isLoading }
    var problem: String? { page.problem }
    var loadedAt: Date { page.loadedAt }
    var canAdd: Bool { page.canAdd }
    var isAdding: Bool { page.isAdding }
    var used: Set<String> { page.used }

    /// Answers a question to YouTube Music. Nil goes to the internet; the self-test swaps in a fake.
    @ObservationIgnored var answer: (@Sendable (URLRequest) async -> Data?)?

    static let seedCount = 5
    static let artistCount = 6
    private nonisolated static let shelfSize = 24
    private static let mostShelves = 14

    /// Asks for songs like each seed, and for the newest singles of the artists. `isOwned` leaves out what the Crate holds.
    /// Old shelves stay until the new ones are here.
    func load(for name: String?, from seeds: [SuggestionSeed], artists: [String] = [], isOwned: (FoundSong) -> Bool) async {
        let place = name ?? ""
        pages[place, default: Page()].generation += 1
        pages[place]?.isLoading = true
        pages[place]?.problem = nil
        let mine = pages[place]?.generation, ask = answer ?? YouTubeMusic.fetch
        async let new = Self.releases(of: artists, ask: ask)
        let radios = await Self.radios(for: seeds, ask: ask)
        let releases = await new.filter { !isOwned($0) }
        guard mine == pages[place]?.generation else { return }
        pages[place]?.isLoading = false
        var found: [(seed: SuggestionSeed, songs: [FoundSong])] = []
        for (seed, radio) in zip(seeds, radios) {
            if case .songs(let songs) = radio { found.append((seed, songs.filter { !isOwned($0) })) }
        }
        let picked = SuggestionMix.mix(found.map(\.songs), limit: Self.shelfSize)
        guard !picked.isEmpty else {
            // A failed refresh keeps what is on screen.
            pages[place]?.problem = radios.contains(.unreachable) ? "Unable to reach YouTube Music. Check your internet connection and try again."
                : "YouTube Music has no new songs for these tracks. Try again to use others."
            return
        }
        var shown = Set(picked.map(\.id))
        var shelves = [name.map { Shelf(id: "picked", title: "Goes with Your \($0) Folder", detail: "New songs like the ones in it", songs: picked) }
            ?? Shelf(id: "picked", title: "Picked for You", detail: "New songs that go with your Crate", songs: picked)]
        let fresh = SuggestionMix.mix([releases], leaving: shown, limit: Self.shelfSize)
        if fresh.count >= 3 {
            shown.formUnion(fresh.map(\.id))
            shelves.append(Shelf(id: "releases", title: "New from Your Artists", detail: "The latest singles of artists in your \(name.map { "\($0) folder" } ?? "Crate")", songs: fresh))
        }
        shelves += Self.shelves(of: found, leaving: shown)
        pages[place]?.shelves = shelves
        pages[place]?.loadedAt = .now
        pages[place]?.used = Set(seeds.map(\.query))
        pages[place]?.canAdd = true
        pages[place]?.isAdding = false
    }

    /// Puts more shelves under the ones on screen.
    func add(from seeds: [SuggestionSeed], isOwned: (FoundSong) -> Bool) async {
        let place = folder ?? "", mine = page.generation
        guard page.canAdd, !page.isAdding, !page.isLoading else { return }
        pages[place]?.isAdding = true
        pages[place]?.used.formUnion(seeds.map(\.query))
        let radios = await Self.radios(for: seeds, ask: answer ?? YouTubeMusic.fetch)
        guard mine == pages[place]?.generation, let here = pages[place]?.shelves else { return }
        var found: [(seed: SuggestionSeed, songs: [FoundSong])] = []
        for (seed, radio) in zip(seeds, radios) {
            if case .songs(let songs) = radio { found.append((seed, songs.filter { !isOwned($0) })) }
        }
        let more = Self.shelves(of: found, leaving: Set(here.flatMap(\.songs).map(\.id)))
        pages[place]?.shelves += more
        pages[place]?.isAdding = false
        pages[place]?.canAdd = !more.isEmpty && here.count + more.count < Self.mostShelves
    }

    /// A shelf for each seed. No song comes twice, and a shelf with one or two songs is not worth its place.
    private static func shelves(of found: [(seed: SuggestionSeed, songs: [FoundSong])], leaving: Set<String>) -> [Shelf] {
        var shown = leaving
        return found.compactMap { seed, songs in
            let rest = SuggestionMix.mix([songs], leaving: shown, limit: shelfSize)
            guard rest.count >= 3 else { return nil }
            shown.formUnion(rest.map(\.id))
            return Shelf(id: seed.query, title: "More Like “\(seed.title)”", detail: seed.artist, songs: rest)
        }
    }

    func begin(for name: String?) { pages[name ?? "", default: Page()].isLoading = true }

    func end(for name: String?) { pages[name ?? ""]?.isLoading = false }

    /// Says why a page has nothing to show.
    func fail(_ problem: String, for name: String?) { pages[name ?? "", default: Page()].problem = problem }

    func setForTesting(_ shelves: [Shelf], problem: String? = nil, folder: String? = nil) {
        let generation = (pages[folder ?? ""]?.generation ?? 0) + 1
        pages[folder ?? ""] = Page(shelves: shelves, problem: problem, generation: generation)
    }

    /// The folder got another name in Finder. Its page says the old one, so it loads again.
    func rename(_ old: String, to new: String) {
        pages[old] = nil
        if folder == old { folder = new }
    }

    enum Radio: Equatable { case songs([FoundSong]), unknown, unreachable }

    nonisolated private static func radios(for seeds: [SuggestionSeed], ask: @escaping @Sendable (URLRequest) async -> Data?) async -> [Radio] {
        await withTaskGroup(of: (Int, Radio).self) { group in
            for (index, seed) in seeds.enumerated() { group.addTask { (index, await radio(for: seed, ask: ask)) } }
            var all: [Int: Radio] = [:]
            for await (index, radio) in group { all[index] = radio }
            return seeds.indices.map { all[$0] ?? .unreachable }
        }
    }

    /// The first song of each artist's two newest singles, of this year or the last. The artists take turns.
    nonisolated static func releases(of artists: [String], ask: @escaping @Sendable (URLRequest) async -> Data?) async -> [FoundSong] {
        let year = Calendar(identifier: .gregorian).component(.year, from: .now) - 1
        let found = await withTaskGroup(of: (Int, [FoundSong]).self) { group in
            for (index, artist) in artists.enumerated() { group.addTask { (index, await releases(of: artist, since: year, ask: ask)) } }
            var all: [Int: [FoundSong]] = [:]
            for await (index, songs) in group { all[index] = songs }
            return artists.indices.map { all[$0] ?? [] }
        }
        return SuggestionMix.mix(found, limit: shelfSize)
    }

    nonisolated private static func releases(of artist: String, since year: Int, ask: @escaping @Sendable (URLRequest) async -> Data?) async -> [FoundSong] {
        guard let search = await ask(MusicSearch.request(for: artist, kind: .artists)),
              let page = MusicSearch.parseCollections(search).prefix(3).first(where: { $0.kind == .artist && MainArtists.isSame($0.title, artist) }),
              let data = await ask(MusicSearch.pageRequest(for: page.id)) else { return [] }
        @Sendable func song(on release: FoundCollection?) async -> FoundSong? {
            guard let release, let list = await ask(MusicSearch.pageRequest(for: release.id)) else { return nil }
            // The page of a single leaves out what its title says.
            let named = FoundCollection(id: release.id, title: release.title, detail: "Single • \(page.title)", cover: release.cover)
            return MusicSearch.parseSongs(list, of: named).first
        }
        let new = MusicSearch.parseReleases(data, since: year)
        async let first = song(on: new.first), second = song(on: new.dropFirst().first)
        return await [first, second].compactMap(\.self)
    }

    /// The songs YouTube Music plays after this one.
    nonisolated static func radio(for seed: SuggestionSeed, ask: @Sendable (URLRequest) async -> Data?) async -> Radio {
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
}

extension AppModel {
    func showMusic(_ tab: MusicTab) {
        // Downloads opens over search results, and Back brings those back.
        if tab == .forYou { composer.clear() }
        musicTab = tab
        sidebar = .home
    }

    /// Home suggests songs for one watched folder and saves there, or for the whole Crate.
    /// Going back to For You brings back the folder downloads went to before, unless the person picked another one since.
    func suggest(for folder: String?) {
        composer.clear()
        musicTab = .forYou
        guard folder != suggestions.folder else { return }
        func place(_ name: String) -> URL? { watched.map { URL(fileURLWithPath: $0.root, isDirectory: true).appending(path: name, directoryHint: .isDirectory) } }
        if let folder, let new = place(folder) {
            if suggestions.folder == nil { folderBefore = saveFolder }
            useFolder(new)
        } else if let before = folderBefore {
            if let old = suggestions.folder.flatMap(place), FolderList.clean(old.path) == FolderList.clean(saveFolder.path) { useFolder(before) }
            folderBefore = nil
        }
        suggestions.folder = folder
    }

    /// The folders Home has suggestions for.
    var suggestionFolders: [String] { crateFolders.filter { !$0.isEmpty } }

    /// For You and the folders, one after the other.
    func stepSuggestionFolder(_ step: Int) {
        sidebar = .home
        let all: [String?] = [nil] + suggestionFolders.map { $0 }
        let now = all.firstIndex(of: suggestions.folder) ?? 0
        suggest(for: all[(now + step + all.count) % all.count])
    }

    /// Fills the shelves the first time they are on screen, with something in the Crate.
    func loadSuggestionsIfNeeded() async {
        guard suggestions.shelves.isEmpty, suggestions.problem == nil, !suggestions.isLoading, hasTracks else { return }
        await loadSuggestions()
    }

    func refreshSuggestions() {
        guard !suggestions.isLoading else { return }
        Task { await loadSuggestions() }
    }

    func loadSuggestions() async {
        let folder = suggestions.folder
        // First of all, so the page answers the click at once. The rest waits until that is on screen.
        suggestions.begin(for: folder)
        try? await Task.sleep(for: .milliseconds(30))
        let songs = tracks(in: folder), seeds = suggestionSeeds(from: songs, count: Suggestions.seedCount)
        guard !seeds.isEmpty else {
            suggestions.end(for: folder)
            if let folder { suggestions.fail("There are no songs in “\(folder)” yet. What you download now goes there, and suggestions follow.", for: folder) }
            return
        }
        // Some of the artists with the most songs, others each time.
        let artists = MainArtists.most(in: songs.map(\.artist), count: Suggestions.artistCount * 4).shuffled().prefix(Suggestions.artistCount)
        await refreshOwned()
        await suggestions.load(for: folder, from: seeds, artists: Array(artists), isOwned: isHere)
    }

    /// More shelves for the end of the page.
    func addSuggestions() async {
        let seeds = suggestionSeeds(from: tracks(in: suggestions.folder), leaving: suggestions.used, count: 3)
        await suggestions.add(from: seeds, isOwned: isHere)
    }

    private func isHere(_ song: FoundSong) -> Bool {
        ownedSongs.copy(link: song.link.absoluteString, artist: song.artist, title: song.title, seconds: song.seconds)?.isSame == true
    }

    private func tracks(in folder: String?) -> [Track] {
        guard let folder else { return tracks }
        return tracks.filter { crateFolder(of: $0) == folder }
    }

    /// Tracks played lately, tracks added lately, favourites, and anything else, in a new order each time.
    private func suggestionSeeds(from all: [Track], leaving: Set<String> = [], count: Int) -> [SuggestionSeed] {
        func pool(_ tracks: some Sequence<Track>) -> [SuggestionSeed] {
            tracks.shuffled().map { SuggestionSeed(title: $0.title, artist: $0.artist, videoID: LinkParser.parse($0.source)?.videoID) }
        }
        // Each date is read once: with 500 songs, reading them while sorting takes long enough to notice.
        func newest(_ count: Int, _ date: (Track) -> Date?) -> [Track] {
            all.compactMap { track in date(track).map { (track, $0) } }.sorted { $0.1 > $1.1 }.prefix(count).map(\.0)
        }
        let played = newest(30, \.lastPlayed), added = newest(60, \.addedAt)
        return SuggestionSeed.pick(from: [pool(played), pool(added), pool(all.filter(\.favourite)), pool(all.shuffled().prefix(60))], leaving: leaving, count: count)
    }
}
