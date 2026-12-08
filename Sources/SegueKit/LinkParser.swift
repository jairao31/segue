import Foundation

/// What a pasted link points at.
public enum LinkKind: Equatable, Sendable {
    case video(id: String)
    case playlist(id: String)
    /// A watch link that also carries a playlist.
    case videoInPlaylist(video: String, playlist: String)
    /// Any other web link. The downloader decides whether it can handle it.
    case other
}

public struct ParsedLink: Equatable, Sendable {
    /// The cleaned link: tracking parameters removed, one form per video.
    public let url: URL
    public let kind: LinkKind

    public var isPlaylist: Bool {
        if case .playlist = kind { return true }
        return false
    }

    /// The address of the playlist, when the link names one.
    public var playlistURL: URL? {
        switch kind {
        case .playlist(let id), .videoInPlaylist(_, let id): URL(string: "https://www.youtube.com/playlist?list=\(id)")
        default: nil
        }
    }

    /// The same link with the playlist part dropped, as one video.
    public var asVideo: ParsedLink? {
        guard case .videoInPlaylist(let video, _) = kind else { return self }
        return ParsedLink(url: url, kind: .video(id: video))
    }

    /// The same link as a whole playlist.
    public var asPlaylist: ParsedLink? {
        switch kind {
        case .playlist: return self
        case .videoInPlaylist(_, let id): return playlistURL.map { ParsedLink(url: $0, kind: .playlist(id: id)) }
        default: return nil
        }
    }

    /// The video id, when the link names one.
    public var videoID: String? {
        switch kind {
        case .video(let id), .videoInPlaylist(let id, _): id
        default: nil
        }
    }
}

/// Turns what a person pastes into one clean link.
public enum LinkParser {
    private static let trackingNames: Set<String> = [
        "si", "feature", "fbclid", "gclid", "pp", "ab_channel", "igshid", "mc_cid", "mc_eid",
    ]

    public static func parse(_ text: String) -> ParsedLink? {
        var raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, !raw.contains(where: \.isWhitespace) else { return nil }
        if !raw.contains("://") { raw = "https://" + raw }
        guard let comps = URLComponents(string: raw),
              let scheme = comps.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = comps.host?.lowercased(), host.contains("."),
              !host.hasPrefix("."), !host.hasSuffix(".")
        else { return nil }

        if isYouTube(host) { return parseYouTube(comps, host: host) }
        return parseOther(comps)
    }

    private static func isYouTube(_ host: String) -> Bool {
        host == "youtu.be" || host.hasSuffix(".youtu.be")
            || host == "youtube.com" || host.hasSuffix(".youtube.com")
            || host == "youtube-nocookie.com" || host.hasSuffix(".youtube-nocookie.com")
    }

    private static func validID(_ value: String?, minimum: Int) -> String? {
        guard let value, value.count >= minimum else { return nil }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")
        return value.unicodeScalars.allSatisfy(allowed.contains) ? value : nil
    }

    private static func parseYouTube(_ comps: URLComponents, host: String) -> ParsedLink? {
        let items = comps.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        let parts = comps.path.split(separator: "/").map(String.init)

        var video: String?
        if host == "youtu.be" || host.hasSuffix(".youtu.be") {
            video = validID(parts.first, minimum: 6)
        } else if let first = parts.first, ["shorts", "live", "embed", "v"].contains(first) {
            video = validID(parts.count > 1 ? parts[1] : nil, minimum: 6)
        } else if parts.first == "watch" {
            video = validID(value("v"), minimum: 6)
        }
        let list = validID(value("list"), minimum: 2)

        if let video, let list {
            return make("https://www.youtube.com/watch?v=\(video)", .videoInPlaylist(video: video, playlist: list))
        }
        if let video {
            return make("https://www.youtube.com/watch?v=\(video)", .video(id: video))
        }
        if let list, parts.first == "playlist" || parts.isEmpty || parts.first == "watch" {
            return make("https://www.youtube.com/playlist?list=\(list)", .playlist(id: list))
        }
        // A channel, a search page, or something else on YouTube.
        return parseOther(comps)
    }

    private static func parseOther(_ comps: URLComponents) -> ParsedLink? {
        var cleaned = comps
        cleaned.fragment = nil
        let kept = (comps.queryItems ?? []).filter { item in
            !item.name.hasPrefix("utm_") && !trackingNames.contains(item.name)
        }
        cleaned.queryItems = kept.isEmpty ? nil : kept
        guard let url = cleaned.url else { return nil }
        return ParsedLink(url: url, kind: .other)
    }

    private static func make(_ string: String, _ kind: LinkKind) -> ParsedLink? {
        URL(string: string).map { ParsedLink(url: $0, kind: kind) }
    }
}
