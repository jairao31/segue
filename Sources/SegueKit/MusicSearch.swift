import Foundation

/// A song that YouTube Music found.
public struct FoundSong: Equatable, Identifiable, Sendable {
    /// The video id. The same song has the same id everywhere on YouTube.
    public var id: String
    public var title: String
    /// Every artist, with commas between them. Empty when the search did not say.
    public var artist: String
    public var album: String
    public var seconds: Int?
    public var cover: URL?
    public var isExplicit: Bool

    public init(id: String, title: String, artist: String = "", album: String = "", seconds: Int? = nil, cover: URL? = nil, isExplicit: Bool = false) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.seconds = seconds
        self.cover = cover
        self.isExplicit = isExplicit
    }

    /// The same form a pasted link gets, so a song counts as one however it was found.
    public var link: URL { URL(string: "https://www.youtube.com/watch?v=\(id)")! }
    public var musicLink: URL { URL(string: "https://music.youtube.com/watch?v=\(id)")! }
    /// "Artist - Title", the way downloaded audio is named.
    public var fullName: String { artist.isEmpty ? title : "\(artist) - \(title)" }
}

/// Searches YouTube Music for songs, the way its own page does.
public enum MusicSearch {
    /// A song's page on YouTube Music, or a search for it when its video is not known.
    public static func page(video: String?, search: String) -> URL {
        var page = URLComponents(string: "https://music.youtube.com")!
        page.path = video == nil ? "/search" : "/watch"
        page.queryItems = [video.map { URLQueryItem(name: "v", value: $0) } ?? URLQueryItem(name: "q", value: search)]
        // A plus would arrive as a space.
        page.percentEncodedQuery = page.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return page.url!
    }

    /// Words to search for, or nil when the text is a link. "will.i.am" is a name, not an address.
    public static func query(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("://"), !trimmed.lowercased().hasPrefix("www.") else { return nil }
        if trimmed.contains("/"), LinkParser.parse(trimmed) != nil { return nil }
        return trimmed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The question YouTube Music's page sends when a person searches and picks a kind, like "Songs".
    public static func request(for query: String, kind: SearchKind = .songs) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://music.youtube.com/youtubei/v1/search?prettyPrint=false")!, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("https://music.youtube.com", forHTTPHeaderField: "Origin")
        let body: [String: Any] = [
            "context": ["client": ["clientName": "WEB_REMIX", "clientVersion": "1.20250101.01.00", "hl": "en"]],
            "query": query,
            "params": kind.code,
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// The Downloader's own search address, for when the page's answer changes shape. It gives titles only.
    public static func fallbackLink(for query: String) -> String {
        var parts = URLComponents(string: "https://music.youtube.com/search")!
        parts.queryItems = [URLQueryItem(name: "q", value: query)]
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.string! + "#songs"
    }

    /// The songs in the page's answer, best match first. Empty when there are none or the answer is not understood.
    public static func parse(_ data: Data) -> [FoundSong] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var rows: [[String: Any]] = []
        collect(root, into: &rows)
        var seen = Set<String>()
        return rows.compactMap(song).filter { seen.insert($0.id).inserted }
    }

    public static func songs(from playlist: PlaylistInfo) -> [FoundSong] {
        playlist.availableEntries.map {
            FoundSong(id: $0.id, title: $0.title, artist: $0.channel ?? "", seconds: $0.durationSeconds, cover: $0.thumbnail)
        }
    }

    /// The song behind a pasted link, or in a linked playlist, so it can be played before it is downloaded.
    /// Nil when the link is not one video on YouTube.
    public static func song(link: URL, title: String, channel: String?, seconds: Int?, cover: URL?) -> FoundSong? {
        guard let id = LinkParser.parse(link.absoluteString)?.videoID else { return nil }
        return FoundSong(id: id, title: title, artist: title.contains(" - ") ? "" : artist(from: channel), seconds: seconds, cover: cover)
    }

    /// YouTube names an artist's own channel "Reznik - Topic".
    public static func artist(from channel: String?) -> String {
        guard let channel else { return "" }
        return channel.hasSuffix(" - Topic") ? String(channel.dropLast(8)) : channel
    }

    /// Finds the rows wherever the page puts them, so a new frame around the list does no harm.
    static func collect(_ value: Any, key wanted: String = "musicResponsiveListItemRenderer", into rows: inout [[String: Any]]) {
        if let object = value as? [String: Any] {
            if let row = object[wanted] as? [String: Any] { rows.append(row); return }
            for key in object.keys.sorted() { collect(object[key]!, key: wanted, into: &rows) }
        } else if let list = value as? [Any] {
            for item in list { collect(item, key: wanted, into: &rows) }
        }
    }

    /// The question YouTube Music's page sends to fill its radio: songs that go with one song.
    public static func radioRequest(for id: String) -> URLRequest {
        var request = request(for: "")
        request.url = URL(string: "https://music.youtube.com/youtubei/v1/next?prettyPrint=false")!
        let body: [String: Any] = [
            "context": ["client": ["clientName": "WEB_REMIX", "clientVersion": "1.20250101.01.00", "hl": "en"]],
            "videoId": id, "playlistId": "RDAMVM\(id)", "isAudioOnly": true,
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// The songs of a radio, without the song it was made from.
    public static func parseRadio(_ data: Data, from id: String) -> [FoundSong] {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return [] }
        var rows: [[String: Any]] = []
        collect(root, key: "playlistPanelVideoRenderer", into: &rows)
        var seen: Set<String> = [id]
        return rows.compactMap { row -> FoundSong? in
            func words(_ key: String) -> [String] {
                ((row[key] as? [String: Any])?["runs"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }
            }
            let title = words("title").joined()
            guard let id = row["videoId"] as? String, !title.isEmpty,
                  LinkParser.parse("https://www.youtube.com/watch?v=\(id)")?.videoID == id else { return nil }
            var song = FoundSong(id: id, title: title, seconds: length(words("lengthText").joined()))
            // "Artist & Artist • Album • 2021", or "Artist • 210M views • 1.2M likes" for a video.
            let parts = words("longBylineText").split { $0.trimmingCharacters(in: .whitespaces) == "•" }.map(Array.init)
            if let names = parts.first { song.artist = artists(names) }
            if parts.count > 1, !parts[1].joined().hasSuffix(" views") { song.album = parts[1].joined() }
            let pictures = (row["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
            song.cover = (pictures?.last?["url"] as? String).flatMap(URL.init(string:))
            return song
        }.filter { seen.insert($0.id).inserted }
    }

    private static func artists(_ names: [String]) -> String {
        names.filter { ![",", "&"].contains($0.trimmingCharacters(in: .whitespaces)) }.joined(separator: ", ")
    }

    static func song(_ row: [String: Any]) -> FoundSong? {
        guard let id = (row["playlistItemData"] as? [String: Any])?["videoId"] as? String,
              LinkParser.parse("https://www.youtube.com/watch?v=\(id)")?.videoID == id else { return nil }
        let columns = (row["flexColumns"] as? [[String: Any]] ?? []).map { column -> [String] in
            let text = (column["musicResponsiveListItemFlexColumnRenderer"] as? [String: Any])?["text"] as? [String: Any]
            return (text?["runs"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }
        }
        guard let title = columns.first?.joined(), !title.isEmpty else { return nil }
        var song = FoundSong(id: id, title: title)
        if columns.count > 1 {
            // "Artist & Artist • Album • 4:11"
            var parts = columns[1].split { $0.trimmingCharacters(in: .whitespaces) == "•" }.map(Array.init)
            if let last = parts.last, let seconds = length(last.joined()) { song.seconds = seconds; parts.removeLast() }
            if let names = parts.first {
                song.artist = artists(names)
            }
            // A video has its number of views where a song has its album.
            if parts.count > 1, !parts[1].joined().hasSuffix(" views") { song.album = parts[1].joined() }
        }
        if song.seconds == nil {
            // Albums and playlists have the length in a column of its own.
            var fixed: [[String: Any]] = []
            collect(row["fixedColumns"] ?? [], key: "musicResponsiveListItemFixedColumnRenderer", into: &fixed)
            song.seconds = fixed.lazy.compactMap { column in
                length((((column["text"] as? [String: Any])?["runs"] as? [[String: Any]])?.first?["text"] as? String) ?? "")
            }.first
        }
        let thumbnail = ((row["thumbnail"] as? [String: Any])?["musicThumbnailRenderer"] as? [String: Any])?["thumbnail"] as? [String: Any]
        song.cover = ((thumbnail?["thumbnails"] as? [[String: Any]])?.last?["url"] as? String).flatMap(URL.init(string:))
        song.isExplicit = (row["badges"] as? [[String: Any]] ?? []).contains {
            (($0["musicInlineBadgeRenderer"] as? [String: Any])?["icon"] as? [String: Any])?["iconType"] as? String == "MUSIC_EXPLICIT_BADGE"
        }
        return song
    }

    /// "4:11" is 251 seconds. Anything else is not a length.
    static func length(_ text: String) -> Int? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count), parts.allSatisfy({ !$0.isEmpty && $0.count <= 2 && $0.allSatisfy(\.isASCII) }) else { return nil }
        let numbers = parts.compactMap { Int($0) }
        return numbers.count == parts.count ? numbers.reduce(0) { $0 * 60 + $1 } : nil
    }
}
