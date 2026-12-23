import Foundation

public enum YouTubeSession: String, CaseIterable, Sendable {
    case off, chrome, brave

    public func arguments(for link: String) -> [String] {
        guard self != .off, let url = URL(string: link), url.scheme == "https",
              let host = url.host()?.lowercased(),
              ["youtube.com", "www.youtube.com", "music.youtube.com", "youtu.be"].contains(host),
              url.user == nil, url.password == nil, url.port == nil else { return [] }
        return ["--cookies-from-browser", rawValue]
    }
}

public enum MediaKind: String, Codable, CaseIterable, Sendable {
    case video, audio

    public var title: String {
        switch self {
        case .video: "Video"
        case .audio: "Audio"
        }
    }
}

public enum VideoQuality: String, Codable, CaseIterable, Sendable {
    case best, p1080, p720, p480

    public var title: String {
        switch self {
        case .best: "Best"
        case .p1080: "1080p"
        case .p720: "720p"
        case .p480: "480p"
        }
    }

    /// The tallest picture to accept, or nil for no limit.
    var maxHeight: Int? {
        switch self {
        case .best: nil
        case .p1080: 1080
        case .p720: 720
        case .p480: 480
        }
    }
}

public enum AudioFormat: String, Codable, CaseIterable, Sendable {
    case mp3High, mp3Low, m4a

    public var title: String {
        switch self {
        case .mp3High: "MP3 320 kbps"
        case .mp3Low: "MP3 128 kbps"
        case .m4a: "M4A"
        }
    }

    public var fileExtension: String {
        self == .m4a ? "m4a" : "mp3"
    }
}

/// What the person chose for one download, and the downloader arguments it means.
public struct DownloadOptions: Equatable, Codable, Sendable {
    public var kind: MediaKind
    public var videoQuality: VideoQuality
    public var audioFormat: AudioFormat

    public init(kind: MediaKind = .video, videoQuality: VideoQuality = .p1080, audioFormat: AudioFormat = .mp3High) {
        self.kind = kind
        self.videoQuality = videoQuality
        self.audioFormat = audioFormat
    }

    /// The extension of the file this download makes.
    public var outputExtension: String { kind == .video ? "mp4" : audioFormat.fileExtension }

    /// Marks that the output parser looks for.
    public static let progressPrefix = "GRAB\t"
    public static let filePrefix = "GRABFILE\t"

    /// Arguments for one download of one video. The link goes last.
    /// Partial files live in `tempFolder`, which Segue removes when a download ends.
    public func arguments(saveFolder: String, tempFolder: String, ffmpegDirectory: String?, squareCover: Bool = false, rateLimit: String? = nil) -> [String] {
        var args = [
            "--no-playlist", "--newline", "--no-colors", "--progress",
            "--progress-template",
            "download:\(Self.progressPrefix)%(progress.downloaded_bytes)s\t%(progress.total_bytes)s\t"
                + "%(progress.total_bytes_estimate)s\t%(progress.speed)s\t%(progress.eta)s",
            "--print", "after_move:\(Self.filePrefix)%(filepath)s",
            "-P", "home:\(saveFolder)",
            "-P", "temp:\(tempFolder)",
            "-o", kind == .audio ? "%(artist,creator,uploader|)s - %(title).120B.%(ext)s" : "%(title).150B.%(ext)s",
        ]
        if let ffmpegDirectory { args += ["--ffmpeg-location", ffmpegDirectory] }
        if let rateLimit { args += ["--limit-rate", rateLimit] }

        switch kind {
        case .video:
            if let height = videoQuality.maxHeight {
                args += ["-f", "bv*[height<=?\(height)]+ba/b[height<=?\(height)]"]
            } else {
                args += ["-f", "bv*+ba/b"]
            }
            // H.264 plays everywhere on a Mac; AV1 in an MP4 often does not.
            args += ["-S", "vcodec:h264,res,acodec:m4a", "--merge-output-format", "mp4"]
        case .audio:
            // M4A takes YouTube's own AAC stream when there is one, so nothing is converted twice.
            let source = audioFormat == .m4a ? "ba[ext=m4a]/ba/b" : "ba/b"
            args += ["-f", source, "-x", "--audio-format", audioFormat.fileExtension]
            // Cover picture and tags (title, artist, album) inside the file.
            args += ["--embed-thumbnail", "--convert-thumbnails", "jpg", "--embed-metadata"]
            if squareCover {
                // YouTube Music sends album art inside a wide picture. Keep the square in the middle.
                args += ["--ppa", "ThumbnailsConvertor+FFmpeg_o:-c:v mjpeg -q:v 2 -vf crop=\"'if(gt(ih,iw),iw,ih)':'if(gt(iw,ih),ih,iw)'\""]
            }
            switch audioFormat {
            case .mp3High: args += ["--audio-quality", "320K"]
            case .mp3Low: args += ["--audio-quality", "128K"]
            case .m4a: break
            }
        }
        return args
    }

    /// Arguments that list a playlist's videos, without downloading anything.
    public static func playlistLookupArguments() -> [String] {
        ["--flat-playlist", "--dump-single-json", "--no-warnings", "--no-colors"]
    }

    /// Arguments that only look a link up, without downloading.
    public static func lookupArguments() -> [String] {
        ["--dump-single-json", "--no-playlist", "--skip-download", "--no-warnings", "--no-colors"]
    }
}
