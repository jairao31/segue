import Foundation

/// What the downloader reports about a link before it downloads.
public struct MediaPreview: Equatable, Sendable {
    public var title: String
    public var thumbnail: URL?
    public var durationSeconds: Int?
    public var uploader: String?

    public init(title: String, thumbnail: URL? = nil, durationSeconds: Int? = nil, uploader: String? = nil) {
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
        return MediaPreview(title: title, thumbnail: thumbnail, durationSeconds: duration, uploader: object["uploader"] as? String)
    }
}

/// How far a download has got.
public enum DownloadState: String, Codable, CaseIterable, Sendable {
    case queued, downloading, converting, done, failed, cancelled, interrupted

    /// Running or waiting: Cancel applies.
    public var isActive: Bool { self == .queued || self == .downloading || self == .converting }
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

    public static func duration(_ seconds: Int) -> String {
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
