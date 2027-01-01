import Foundation

/// What the downloader reports about a link before it downloads.
public struct MediaPreview: Equatable, Sendable {
    public var title: String
    public var thumbnail: URL?
    public var durationSeconds: Int?
    public var uploader: String?
    /// The songs, when the video is a DJ set that lists them.
    public var songs: [SetSong]

    public init(title: String, thumbnail: URL? = nil, durationSeconds: Int? = nil, uploader: String? = nil, songs: [SetSong] = []) {
        self.songs = songs
        self.title = title
        self.thumbnail = thumbnail
        self.durationSeconds = durationSeconds
        self.uploader = uploader
    }
}

public enum PreviewParser {
    public enum ParseError: Error { case notJSON, noTitle }

    public static func parse(_ data: Data) throws -> MediaPreview {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ParseError.notJSON }
        guard let title = (object["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
            throw ParseError.noTitle
        }
        let thumbnail = (object["thumbnail"] as? String).flatMap(URL.init(string:))
        let duration = (object["duration"] as? NSNumber).map { Int(truncating: $0) }
        let chapters = ((object["chapters"] as? [[String: Any]]) ?? []).compactMap { item -> SetListParser.Chapter? in
            guard let name = item["title"] as? String, let start = item["start_time"] as? NSNumber else { return nil }
            return SetListParser.Chapter(title: name, start: Int(truncating: start))
        }
        // A single song can have chapters too; only a long video is a set.
        let songs = (duration ?? 0) >= 900 ? SetListParser.parse(chapters: chapters, description: object["description"] as? String ?? "",
                                                                      isMusic: (object["categories"] as? [String])?.contains("Music") == true) : []
        return MediaPreview(title: title, thumbnail: thumbnail, durationSeconds: duration, uploader: object["uploader"] as? String, songs: songs)
    }
}

/// How far a download has got.
public enum DownloadState: String, Codable, CaseIterable, Sendable {
    case queued, downloading, converting, paused, done, failed, cancelled, interrupted

    /// Running, waiting, or paused: Cancel applies.
    public var isActive: Bool { self == .queued || self == .downloading || self == .converting || self == .paused }
    /// Using a download slot right now.
    public var isRunning: Bool { self == .downloading || self == .converting }
    /// Ended without a file: Retry applies.
    public var canRetry: Bool { self == .failed || self == .cancelled || self == .interrupted }
}

/// Words for the status line under a download.
public enum StatusText {
    public static func speed(_ bytesPerSecond: Double?) -> String? {
        guard let bytesPerSecond, bytesPerSecond > 0 else { return nil }
        let size = ByteCountFormatter.string(fromByteCount: Int64(bytesPerSecond), countStyle: .file)
        return "\(size)/s"
    }

    public static func timeLeft(_ seconds: Int?) -> String? {
        guard let seconds, seconds >= 0 else { return nil }
        if seconds < 60 { return "\(seconds) s left" }
        let minutes = Int((Double(seconds) / 60).rounded())
        if minutes < 60 { return "\(minutes) min left" }
        return "\(minutes / 60) h \(minutes % 60) min left"
    }

    public static func line(speed: Double?, eta: Int?) -> String {
        [self.speed(speed), timeLeft(eta)].compactMap { $0 }.joined(separator: " · ")
    }

    public static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    /// A time with tenths, for a wave up close: 2:19.4.
    public static func exact(_ seconds: Double) -> String {
        let tenths = Int((max(0, seconds) * 10 + 1e-6).rounded(.down))
        return duration(tenths / 10) + ".\(tenths % 10)"
    }

    public static func duration(_ seconds: Int) -> String {
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

/// One song in a playlist.
public struct PlaylistEntry: Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var url: URL
    public var thumbnail: URL?
    public var durationSeconds: Int?
    /// The artist or channel that posted it.
    public var channel: String?
    /// False for a private or deleted song: the playlist lists it, but it cannot be downloaded.
    public var isAvailable: Bool

    public init(id: String, title: String, url: URL, thumbnail: URL? = nil, durationSeconds: Int? = nil, channel: String? = nil, isAvailable: Bool = true) {
        self.id = id
        self.title = title
        self.url = url
        self.thumbnail = thumbnail
        self.durationSeconds = durationSeconds
        self.channel = channel
        self.isAvailable = isAvailable
    }
}

public struct PlaylistInfo: Equatable, Sendable {
    public var title: String
    public var uploader: String?
    public var entries: [PlaylistEntry]

    public init(title: String, uploader: String? = nil, entries: [PlaylistEntry]) {
        self.title = title
        self.uploader = uploader
        self.entries = entries
    }

    public var availableEntries: [PlaylistEntry] { entries.filter(\.isAvailable) }
}

public enum PlaylistParser {
    public enum ParseError: Error { case notJSON, noEntries }

    /// Reads the downloader's flat playlist listing.
    public static func parse(_ data: Data) throws -> PlaylistInfo {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ParseError.notJSON }
        guard let raw = object["entries"] as? [[String: Any]], !raw.isEmpty else { throw ParseError.noEntries }
        let entries: [PlaylistEntry] = raw.compactMap { item in
            guard let id = item["id"] as? String else { return nil }
            let title = (item["title"] as? String) ?? id
            var url = (item["url"] as? String).flatMap(URL.init(string:))
            if url?.scheme == nil { url = URL(string: "https://www.youtube.com/watch?v=\(id)") }
            guard let url else { return nil }
            let thumbnails = item["thumbnails"] as? [[String: Any]]
            let thumbnail = (thumbnails?.last?["url"] as? String).flatMap(URL.init(string:))
            let duration = (item["duration"] as? NSNumber).map { Int(truncating: $0) }
            let gone = ["[Private video]", "[Deleted video]"].contains(title)
            let channel = (item["channel"] as? String) ?? (item["uploader"] as? String)
            return PlaylistEntry(id: id, title: title, url: url, thumbnail: thumbnail, durationSeconds: duration, channel: channel, isAvailable: !gone)
        }
        guard !entries.isEmpty else { throw ParseError.noEntries }
        let title = (object["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return PlaylistInfo(title: (title?.isEmpty == false ? title : nil) ?? "Playlist", uploader: object["uploader"] as? String, entries: entries)
    }
}
