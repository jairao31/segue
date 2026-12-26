import Foundation

/// Where a song can be heard without downloading it, as the Downloader answers.
public struct SongStream: Equatable, Sendable {
    public var url: URL
    /// The player reports twice the length for some of these streams, so the length comes from here.
    public var seconds: Double?

    private static let template = "%(duration)s\t%(url)s"

    /// Asks for a stream the Mac can play. The link goes last.
    /// The ones cut into parts (m3u8) come first: YouTube often refuses the others after the first megabyte, and long ones start late.
    public static func arguments() -> [String] {
        ["--no-playlist", "--no-warnings", "--no-colors", "-f", "ba[protocol^=m3u8]/ba[ext=m4a]/b[protocol^=m3u8]/b[ext=mp4]", "--print", template]
    }

    public init(url: URL, seconds: Double? = nil) { self.url = url; self.seconds = seconds }

    public init?(output: String) {
        for line in output.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard parts.count == 2, let url = URL(string: String(parts[1])), ["https", "file"].contains(url.scheme) else { continue }
            self.init(url: url, seconds: Double(parts[0]).flatMap { $0 > 0 ? $0 : nil })
            return
        }
        return nil
    }
}
