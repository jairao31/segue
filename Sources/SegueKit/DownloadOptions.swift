import Foundation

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
    public var audioFormat: AudioFormat

    public init(audioFormat: AudioFormat = .mp3High) {
        self.audioFormat = audioFormat
    }

    /// The extension of the file this download makes.
    public var outputExtension: String { audioFormat.fileExtension }

    /// Marks that the output parser looks for.
    public static let progressPrefix = "GRAB\t"
    public static let filePrefix = "GRABFILE\t"

    /// Arguments for one download of one song. The link goes last.
    /// Partial files live in `tempFolder`, which Segue removes when a download ends.
    public func arguments(saveFolder: String, tempFolder: String, ffmpegDirectory: String?, squareCover: Bool = false, rateLimit: String? = nil, prefersParts: Bool = false) -> [String] {
        var args = [
            "--no-playlist", "--newline", "--no-colors", "--progress",
            "--progress-template",
            "download:\(Self.progressPrefix)%(progress.downloaded_bytes)s\t%(progress.total_bytes)s\t"
                + "%(progress.total_bytes_estimate)s\t%(progress.speed)s\t%(progress.eta)s",
            "--print", "after_move:\(Self.filePrefix)%(filepath)s",
            "-P", "home:\(saveFolder)",
            "-P", "temp:\(tempFolder)",
            "-o", "%(artist,creator,uploader|)s - %(title).120B.%(ext)s",
        ]
        if let ffmpegDirectory { args += ["--ffmpeg-location", ffmpegDirectory] }
        if let rateLimit { args += ["--limit-rate", rateLimit] }

        // M4A takes YouTube's own AAC stream when there is one, so nothing is converted twice.
        let source = (prefersParts ? "ba[protocol^=m3u8]/" : "") + (audioFormat == .m4a ? "ba[ext=m4a]/ba/b" : "ba/b")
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
        return args
    }

    /// Arguments that list a playlist's songs, without downloading anything.
    public static func playlistLookupArguments() -> [String] {
        ["--flat-playlist", "--dump-single-json", "--no-warnings", "--no-colors"]
    }

    /// Arguments that only look a link up, without downloading.
    public static func lookupArguments() -> [String] {
        ["--dump-single-json", "--no-playlist", "--skip-download", "--no-warnings", "--no-colors"]
    }
}
