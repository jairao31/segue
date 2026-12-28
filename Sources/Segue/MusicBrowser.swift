import Foundation
import SegueKit

/// Asks YouTube Music, without an account.
nonisolated enum YouTubeMusic {
    /// Test and snapshot runs never touch the network.
    static func fetch(_ request: URLRequest) async -> Data? {
        guard await !StubTools.requested else { return nil }
        // Without cookies, so questions are not tied together.
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}

/// An album, artist, or playlist that was opened from the results, or songs like one song.
struct OpenPage: Equatable, Identifiable {
    let id = UUID()
    let collection: FoundCollection
    var songs: [FoundSong] = []
    /// An artist's albums and singles.
    var albums: [FoundCollection] = []
    var more: MoreResults?
    var isLoading = true
    var problem: String?
    /// Set on a More Like This page: the song it is about, its track in the Crate, and the page Back goes to.
    var seed: SuggestionSeed?
    var track: UUID?
    var cameFrom: SidebarItem?
}

/// The search's kinds, further pages, and opened albums, artists, and playlists.
extension Composer {
    /// Songs, or albums and the like, are listed.
    var hasResults: Bool {
        switch lookup {
        case .songs, .collections: true
        default: !pages.isEmpty
        }
    }

    /// The page shows a list of songs like one song, or the search: its results, or that it is running or found nothing.
    var showsSearch: Bool { !pages.isEmpty || isSearch }

    var isSearch: Bool {
        switch lookup {
        case .songs, .collections: true
        case .searching, .failed: MusicSearch.query(from: text) != nil
        default: false
        }
    }

    /// The songs on screen, which ticks and Download refer to.
    var shownSongs: [FoundSong] {
        if let page = pages.last { return page.songs }
        if case .songs(_, let songs) = lookup { return songs }
        return []
    }

    func ask(_ request: URLRequest) async -> Data? { await (answer ?? YouTubeMusic.fetch)(request) }

    /// Looks for another kind of thing with the same words.
    func show(_ kind: SearchKind) {
        guard kind != searchKind || !pages.isEmpty else { return }
        let changed = kind != searchKind
        searchKind = kind
        pages = []
        untickSongs()
        if changed, showsSearch { lookUpNow() }
    }

    func searchCollections(_ query: String, generation mine: Int) async {
        let kind = searchKind
        async let editors = kind == .playlists ? ask(MusicSearch.featuredRequest(for: query)) : nil
        let data = await ask(MusicSearch.request(for: query, kind: kind)), featured = await editors
        guard mine == generation else { return }
        var seen = Set<String>()
        let found = ((featured.map(MusicSearch.parseCollections) ?? []) + (data.map(MusicSearch.parseCollections) ?? [])).filter { seen.insert($0.id).inserted }
        if !found.isEmpty {
            lookup = .collections(query, found)
            more = data.flatMap { MusicSearch.more(in: $0, from: .search) }
        } else {
            lookup = .failed(data == nil ? "Unable to search YouTube Music. Check your internet connection and try again."
                                 : "No \(kind.noun) found for “\(query)”. Check the spelling, or look for something else.")
        }
    }

    /// Adds the next part of the list on screen. The last row asks for it as it comes into view.
    func loadMore() async {
        if let page = pages.last { await loadMore(of: page.id); return }
        guard let rest = more, !isLoadingMore else { return }
        let mine = generation
        isLoadingMore = true
        let data = await ask(MusicSearch.request(for: rest))
        isLoadingMore = false
        guard mine == generation, more == rest else { return }
        // Without an answer the place is kept, so scrolling there again tries again.
        guard let data else { return }
        isAddingMore = true
        var added = 0
        if case .songs(let query, let songs) = lookup {
            let new = MusicSearch.parse(data).filter { song in !songs.contains { $0.id == song.id } }
            added = new.count
            lookup = .songs(query, songs + new)
        } else if case .collections(let query, let old) = lookup {
            let new = MusicSearch.parseCollections(data).filter { item in !old.contains { $0.id == item.id } }
            added = new.count
            lookup = .collections(query, old + new)
        }
        isAddingMore = false
        more = added == 0 ? nil : MusicSearch.more(in: data, from: .search)
    }

    func open(_ collection: FoundCollection) { open(OpenPage(collection: collection)) }

    func open(_ page: OpenPage) {
        untickSongs()
        if pages.isEmpty { foundAt = .now }
        pages.append(page)
        Task { await load(page.id) }
    }

    func closePage() {
        guard !pages.isEmpty else { return }
        pages.removeLast()
        untickSongs()
    }

    private func change(_ id: UUID, _ edit: (inout OpenPage) -> Void) {
        if let index = pages.firstIndex(where: { $0.id == id }) { edit(&pages[index]) }
    }

    /// Fills an opened page. Also the Try Again button.
    func load(_ id: UUID) async {
        guard let page = pages.first(where: { $0.id == id }) else { return }
        let collection = page.collection
        change(id) { $0.isLoading = true; $0.problem = nil }
        if let seed = page.seed {
            let found = await loadSongs(like: seed)
            change(id) { $0.songs = found.songs; $0.problem = found.problem; $0.isLoading = false }
            return
        }
        guard let data = await ask(MusicSearch.pageRequest(for: collection.id)) else {
            change(id) { $0.isLoading = false; $0.problem = "Unable to open this. Check your internet connection and try again." }
            return
        }
        if collection.kind == .artist {
            let artist = MusicSearch.parseArtist(data)
            // The page has five songs. All of them are on a page of their own.
            var songs = artist.songs, rest: MoreResults?
            if let all = artist.allSongs, let list = await ask(MusicSearch.pageRequest(for: all)) {
                let every = MusicSearch.parse(list)
                if every.count > songs.count { songs = every; rest = MusicSearch.more(in: list, from: .browse) }
            }
            change(id) { $0.songs = songs; $0.albums = artist.albums; $0.more = rest }
        } else {
            change(id) { $0.songs = MusicSearch.parseSongs(data, of: collection); $0.more = MusicSearch.more(in: data, from: .browse) }
        }
        change(id) {
            $0.isLoading = false
            if $0.songs.isEmpty && $0.albums.isEmpty { $0.problem = "There are no songs here that Segue can download." }
        }
    }

    private func loadMore(of id: UUID) async {
        guard let page = pages.first(where: { $0.id == id }), let rest = page.more, !page.isLoading else { return }
        change(id) { $0.isLoading = true }
        let data = await ask(MusicSearch.request(for: rest))
        change(id) { page in
            page.isLoading = false
            guard let data else { return }
            let new = MusicSearch.parseSongs(data, of: page.collection).filter { song in !page.songs.contains { $0.id == song.id } }
            page.songs += new
            page.more = new.isEmpty ? nil : MusicSearch.more(in: data, from: .browse)
        }
    }

    /// Every song of the open page, for Download All. Nil when the rest cannot be reached.
    func allSongsOfPage() async -> [FoundSong]? {
        guard let id = pages.last?.id else { return nil }
        while let page = pages.first(where: { $0.id == id }), page.more != nil {
            if page.isLoading { try? await Task.sleep(for: .milliseconds(100)); continue }
            let before = page.songs.count
            await loadMore(of: id)
            if let now = pages.first(where: { $0.id == id }), now.more != nil, now.songs.count == before { return nil }
        }
        return pages.first { $0.id == id }?.songs
    }
}
