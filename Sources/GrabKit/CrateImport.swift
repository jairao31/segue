import Foundation

/// What Grab learns about one music file, from the tool that reads its tags or from rekordbox.
public struct TrackInfo: Equatable, Sendable {
    public var path: String
    public var title: String
    public var artist: String
    public var genre: String
    public var bpm: Double?
    public var key: CamelotKey?
    public var durationSeconds: Int

    public init(path: String, title: String = "", artist: String = "", genre: String = "",
                bpm: Double? = nil, key: CamelotKey? = nil, durationSeconds: Int = 0) {
        self.path = path
        self.title = title
        self.artist = artist
        self.genre = genre
        self.bpm = bpm
        self.key = key
        self.durationSeconds = durationSeconds
    }
}

public enum TrackTags {
    /// File types Grab adds to the Crate from a folder.
    public static let audioExtensions: Set<String> = ["mp3", "m4a", "aac", "flac", "wav", "aif", "aiff", "ogg", "opus"]

    public static func isAudio(_ path: String) -> Bool {
        audioExtensions.contains(URL(fileURLWithPath: path).pathExtension.lowercased())
    }

    /// Arguments that print a file's tags as JSON.
    public static func probeArguments(_ path: String) -> [String] {
        ["-v", "quiet", "-print_format", "json", "-show_format", path]
    }

    /// Reads the JSON from `probeArguments`. A missing or odd tag gives an empty value, never a wrong one.
    public static func parse(probeJSON: Data, path: String) -> TrackInfo {
        let fallbackTitle = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        var info = TrackInfo(path: path, title: fallbackTitle)
        guard let root = try? JSONSerialization.jsonObject(with: probeJSON) as? [String: Any],
              let format = root["format"] as? [String: Any] else { return info }
        if let text = format["duration"] as? String, let seconds = Double(text) { info.durationSeconds = Int(seconds.rounded()) }
        var tags: [String: String] = [:]
        for (name, value) in (format["tags"] as? [String: Any]) ?? [:] {
            if let text = value as? String { tags[name.lowercased()] = text.trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        func first(_ names: [String]) -> String? { names.compactMap { tags[$0] }.first { !$0.isEmpty } }
        if let title = first(["title"]) { info.title = title }
        info.artist = first(["artist", "album_artist"]) ?? ""
        info.genre = first(["genre"]) ?? ""
        info.bpm = first(["tbpm", "bpm", "tempo"]).flatMap { Double($0) }.flatMap { $0 > 0 ? $0 : nil }
        info.key = first(["tkey", "initialkey", "initial_key", "key"]).flatMap { CamelotKey($0) }
        return info
    }
}

/// Reads the XML that rekordbox writes with File > Export Collection in xml format.
public enum RekordboxLibrary {
    public static func parse(xml: Data) -> [TrackInfo] {
        let delegate = Reader()
        let parser = XMLParser(data: xml)
        parser.delegate = delegate
        parser.parse()
        return delegate.tracks
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var tracks: [TrackInfo] = []
        private var insideCollection = false

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String] = [:]) {
            if name == "COLLECTION" { insideCollection = true; return }
            // Playlists repeat TRACK with only a Key attribute, so only the collection counts.
            guard name == "TRACK", insideCollection, let location = attributes["Location"],
                  let path = Self.path(from: location) else { return }
            let bpm = attributes["AverageBpm"].flatMap { Double($0) }.flatMap { $0 > 0 ? $0 : nil }
            tracks.append(TrackInfo(
                path: path,
                title: attributes["Name"] ?? URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent,
                artist: attributes["Artist"] ?? "",
                genre: attributes["Genre"] ?? "",
                bpm: bpm,
                key: attributes["Tonality"].flatMap { CamelotKey($0) },
                durationSeconds: attributes["TotalTime"].flatMap { Int($0) } ?? 0
            ))
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == "COLLECTION" { insideCollection = false }
        }

        /// "file://localhost/Users/a/My%20Song.mp3" becomes "/Users/a/My Song.mp3".
        static func path(from location: String) -> String? {
            if location.hasPrefix("/") { return location }
            guard let url = URL(string: location), url.isFileURL else {
                return location.removingPercentEncoding.flatMap { $0.hasPrefix("/") ? $0 : nil }
            }
            return url.path
        }
    }
}

/// A row of the Crate as the filters see it.
public struct CrateEntry: Hashable, Sendable {
    public let id: String
    public let title: String
    public let artist: String
    public let genre: String
    public let key: CamelotKey?
    public let bpm: Double?

    public init(id: String, title: String, artist: String, genre: String, key: CamelotKey?, bpm: Double?) {
        self.id = id
        self.title = title
        self.artist = artist
        self.genre = genre
        self.key = key
        self.bpm = bpm
    }

    public var candidate: MixCandidate { MixCandidate(id: id, key: key, bpm: bpm) }
}

public struct CrateFilter: Equatable, Sendable {
    public var search = ""
    /// Empty means every key.
    public var keys: Set<CamelotKey> = []
    public var minBPM: Double?
    public var maxBPM: Double?
    /// Empty means every genre.
    public var genre = ""

    public init() {}

    public var isActive: Bool { self != CrateFilter() }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    public func apply(to entries: [CrateEntry]) -> [CrateEntry] {
        let words = Self.fold(search).split(separator: " ").map(String.init)
        return entries.filter { entry in
            if !keys.isEmpty { guard let key = entry.key, keys.contains(key) else { return false } }
            if let minBPM { guard let bpm = entry.bpm, bpm >= minBPM else { return false } }
            if let maxBPM { guard let bpm = entry.bpm, bpm <= maxBPM else { return false } }
            if !genre.isEmpty, Self.fold(entry.genre) != Self.fold(genre) { return false }
            if !words.isEmpty {
                let haystack = Self.fold(entry.title + " " + entry.artist)
                return words.allSatisfy { haystack.contains($0) }
            }
            return true
        }
    }
}
