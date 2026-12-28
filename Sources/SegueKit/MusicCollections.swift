import Foundation

/// The lists YouTube Music can search.
public enum SearchKind: String, CaseIterable, Identifiable, Sendable {
    case songs, videos, albums, artists, playlists

    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
    public var noun: String { rawValue }
    /// Songs and videos download as they are. The others open into a list of songs.
    public var givesSongs: Bool { self == .songs || self == .videos }

    /// The code YouTube Music's page sends for its "Songs", "Videos", "Albums", "Artists" and "Community playlists" buttons.
    var code: String {
        switch self {
        case .songs: "EgWKAQIIAWoMEA4QChADEAQQCRAF"
        case .videos: "EgWKAQIQAWoMEA4QChADEAQQCRAF"
        case .albums: "EgWKAQIYAWoMEA4QChADEAQQCRAF"
        case .artists: "EgWKAQIgAWoMEA4QChADEAQQCRAF"
        case .playlists: "EgeKAQQoAEABagwQDhAKEAMQBBAJEAU="
        }
    }
}

/// An album, artist, or playlist that YouTube Music found.
public struct FoundCollection: Equatable, Identifiable, Sendable {
    public enum Kind: Sendable { case album, artist, playlist }

    /// The address of its page inside YouTube Music.
    public var id: String
    public var title: String
    /// "Single • Skepta • 2025", or "Popular Songs • 22K views".
    public var detail: String
    public var cover: URL?

    public init(id: String, title: String, detail: String = "", cover: URL? = nil) {
        self.id = id
        self.title = title
        self.detail = detail
        self.cover = cover
    }

    public var kind: Kind { id.hasPrefix("MPREb") ? .album : id.hasPrefix("VL") ? .playlist : .artist }

    public var link: URL {
        switch kind {
        case .album: URL(string: "https://music.youtube.com/browse/\(id)")!
        case .playlist: URL(string: "https://music.youtube.com/playlist?list=\(id.dropFirst(2))")!
        case .artist: URL(string: "https://music.youtube.com/channel/\(id)")!
        }
    }

    static func isUsable(_ id: String) -> Bool {
        ["MPREb", "VL", "UC"].contains { id.hasPrefix($0) } && id.utf8.allSatisfy { $0 == 45 || $0 == 95 || (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) }
    }
}

/// Where the rest of a list is.
public struct MoreResults: Equatable, Sendable {
    public enum Place: String, Sendable { case search, browse }
    public var token: String
    public var place: Place
    public init(token: String, place: Place) { self.token = token; self.place = place }
}

extension MusicSearch {
    private static func ask(_ path: String, _ query: [URLQueryItem] = [], _ fields: [String: Any]) -> URLRequest {
        var request = request(for: "")
        var parts = URLComponents(string: "https://music.youtube.com/youtubei/v1/\(path)")!
        parts.queryItems = [URLQueryItem(name: "prettyPrint", value: "false")] + query
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        request.url = parts.url
        var body: [String: Any] = ["context": ["client": ["clientName": "WEB_REMIX", "clientVersion": "1.20250101.01.00", "hl": "en"]]]
        body.merge(fields) { $1 }
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// The playlists YouTube Music's own editors made.
    public static func featuredRequest(for query: String) -> URLRequest {
        ask("search", [], ["query": query, "params": "EgeKAQQoADgBagwQDhAKEAMQBBAJEAU="])
    }

    public static func request(for more: MoreResults) -> URLRequest {
        ask(more.place.rawValue, [URLQueryItem(name: "ctoken", value: more.token), URLQueryItem(name: "continuation", value: more.token), URLQueryItem(name: "type", value: "next")], [:])
    }

    /// The page of an album, artist, or playlist.
    public static func pageRequest(for id: String) -> URLRequest { ask("browse", [], ["browseId": id]) }

    /// Where the rest of the list in this answer is. Only the list itself counts: pages also offer more of other things.
    public static func more(in data: Data, from place: MoreResults.Place) -> MoreResults? {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return nil }
        for list in ["musicShelfRenderer", "musicPlaylistShelfRenderer", "musicShelfContinuation", "musicPlaylistShelfContinuation", "appendContinuationItemsAction"] {
            var found: [[String: Any]] = []
            collect(root, key: list, into: &found)
            for object in found {
                for (key, name) in [("nextContinuationData", "continuation"), ("continuationCommand", "token")] {
                    var tokens: [[String: Any]] = []
                    collect(object, key: key, into: &tokens)
                    if let token = tokens.first?[name] as? String, !token.isEmpty { return MoreResults(token: token, place: place) }
                }
            }
        }
        return nil
    }

    /// The albums, artists, or playlists in a search's answer.
    public static func parseCollections(_ data: Data) -> [FoundCollection] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var rows: [[String: Any]] = []
        collect(root, into: &rows)
        var seen = Set<String>()
        return rows.compactMap { row -> FoundCollection? in
            let columns = (row["flexColumns"] as? [[String: Any]] ?? []).map { words(($0["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"]) }
            return collection(row, title: columns.first ?? "", detail: columns.dropFirst().first ?? "")
        }.filter { seen.insert($0.id).inserted }
    }

    /// The songs on an album's or playlist's page. Rows leave out what the page's title says, so it comes from `collection`.
    public static func parseSongs(_ data: Data, of collection: FoundCollection) -> [FoundSong] {
        parse(data).map { song in
            var song = song
            if collection.kind == .album {
                song.album = collection.title
                // "Album • Artist • 2026"
                let parts = collection.detail.components(separatedBy: " • ")
                if song.artist.isEmpty, parts.count > 1 { song.artist = parts[1].replacingOccurrences(of: " & ", with: ", ") }
                if song.cover == nil { song.cover = collection.cover }
            }
            return song
        }
    }

    /// An artist's page: some top songs, where all of them are, and the albums and singles.
    public static func parseArtist(_ data: Data) -> (songs: [FoundSong], allSongs: String?, albums: [FoundCollection]) {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return ([], nil, []) }
        var shelves: [[String: Any]] = [], links: [[String: Any]] = [], cards: [[String: Any]] = []
        collect(root, key: "musicShelfRenderer", into: &shelves)
        if let title = shelves.first?["title"] { collect(title, key: "browseEndpoint", into: &links) }
        collect(root, key: "musicTwoRowItemRenderer", into: &cards)
        var seen = Set<String>()
        let albums = cards.compactMap { collection($0, title: words($0["title"]), detail: words($0["subtitle"])) }
            .filter { $0.kind == .album && seen.insert($0.id).inserted }
        let all = links.lazy.compactMap { $0["browseId"] as? String }.first { $0.hasPrefix("VL") && FoundCollection.isUsable($0) }
        return (parse(data), all, albums)
    }

    /// An artist's newest singles and EPs, as their page lists them. Albums are left out: they can be collections of old songs.
    public static func parseReleases(_ data: Data, since year: Int) -> [FoundCollection] {
        parseArtist(data).albums.filter { release in
            // "Single • 2026"
            let parts = release.detail.components(separatedBy: " • ")
            guard let kind = parts.first, kind == "Single" || kind == "EP", let made = parts.last.flatMap(Int.init) else { return false }
            return made >= year
        }
    }

    private static func words(_ text: Any?) -> String {
        ((text as? [String: Any])?["runs"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined()
    }

    private static func collection(_ row: [String: Any], title: String, detail: String) -> FoundCollection? {
        guard let id = ((row["navigationEndpoint"] as? [String: Any])?["browseEndpoint"] as? [String: Any])?["browseId"] as? String,
              FoundCollection.isUsable(id), !title.isEmpty else { return nil }
        var pictures: [[String: Any]] = []
        collect(row["thumbnail"] ?? row["thumbnailRenderer"] ?? [:], key: "thumbnail", into: &pictures)
        // The picture sits two levels down in one kind of row, and one in the other.
        let sizes = pictures.lazy.compactMap { picture -> [[String: Any]]? in
            picture["thumbnails"] as? [[String: Any]] ?? ((picture["musicThumbnailRenderer"] as? [String: Any])?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
        }.first
        return FoundCollection(id: id, title: title, detail: detail, cover: (sizes?.last?["url"] as? String).flatMap(URL.init(string:)))
    }
}
