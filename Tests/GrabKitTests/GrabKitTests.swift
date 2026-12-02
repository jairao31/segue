import Foundation
import Testing
@testable import GrabKit

@Suite("Links") struct LinkTests {
    @Test("One video id from many forms", arguments: [
        "https://www.youtube.com/watch?v=aqz-KE-bpKQ",
        "https://youtu.be/aqz-KE-bpKQ",
        "https://youtu.be/aqz-KE-bpKQ?si=abcdef123",
        "https://www.youtube.com/watch?v=aqz-KE-bpKQ&utm_source=x&feature=share",
        "https://music.youtube.com/watch?v=aqz-KE-bpKQ",
        "https://m.youtube.com/shorts/aqz-KE-bpKQ",
        "  www.youtube.com/watch?v=aqz-KE-bpKQ  ",
    ])
    func videoID(text: String) {
        let link = LinkParser.parse(text)
        #expect(link?.videoID == "aqz-KE-bpKQ")
        #expect(link?.url.absoluteString == "https://www.youtube.com/watch?v=aqz-KE-bpKQ")
    }

    @Test func playlistLink() {
        let link = LinkParser.parse("https://www.youtube.com/playlist?list=PLabc123XYZ")
        #expect(link?.kind == .playlist(id: "PLabc123XYZ"))
        #expect(link?.isPlaylist == true)
    }

    @Test func watchLinkInsideAPlaylist() {
        let link = LinkParser.parse("https://music.youtube.com/watch?v=aqz-KE-bpKQ&list=PLabc123XYZ")
        #expect(link?.kind == .videoInPlaylist(video: "aqz-KE-bpKQ", playlist: "PLabc123XYZ"))
        #expect(link?.url.absoluteString == "https://www.youtube.com/watch?v=aqz-KE-bpKQ")
    }

    @Test func otherSitesLoseTrackingOnly() {
        let link = LinkParser.parse("https://vimeo.com/76979871?utm_source=x&keep=1#t=5")
        #expect(link?.kind == .other)
        #expect(link?.url.absoluteString == "https://vimeo.com/76979871?keep=1")
    }

    @Test("Not links", arguments: ["", "   ", "hello", "two words.com", "ftp://example.com/a", "https://", "not a link at all"])
    func rejects(text: String) {
        #expect(LinkParser.parse(text) == nil)
    }
}

@Suite("Options") struct OptionTests {
    private func args(_ options: DownloadOptions) -> [String] {
        options.arguments(saveFolder: "/save", tempFolder: "/save/.tmp", ffmpegDirectory: "/tools")
    }

    @Test func videoUsesMP4AndHeightLimit() {
        let a = args(DownloadOptions(kind: .video, videoQuality: .p720))
        #expect(a.contains("bv*[height<=?720]+ba/b[height<=?720]"))
        #expect(a.contains("mp4"))
        #expect(a.contains("vcodec:h264,res,acodec:m4a"))
        #expect(!a.contains("-x"))
        #expect(a.contains("--no-playlist"))
    }

    @Test func bestVideoHasNoLimit() {
        #expect(args(DownloadOptions(kind: .video, videoQuality: .best)).contains("bv*+ba/b"))
    }

    @Test func audioMaps() {
        let high = args(DownloadOptions(kind: .audio, audioFormat: .mp3High))
        #expect(high.contains("-x") && high.contains("mp3") && high.contains("320K"))
        let low = args(DownloadOptions(kind: .audio, audioFormat: .mp3Low))
        #expect(low.contains("128K"))
        let m4a = args(DownloadOptions(kind: .audio, audioFormat: .m4a))
        #expect(m4a.contains("m4a") && !m4a.contains("--audio-quality"))
    }

    @Test func foldersAndToolsArePassed() {
        let a = args(DownloadOptions())
        #expect(a.contains("home:/save") && a.contains("temp:/save/.tmp"))
        #expect(a.contains("--ffmpeg-location") && a.contains("/tools"))
    }
}

@Suite("Output") struct OutputTests {
    @Test func progressLine() {
        let event = OutputParser.parse("GRAB\t500\t1000\tNA\t2000000.5\t12")
        #expect(event == .progress(fraction: 0.5, bytesPerSecond: 2_000_000.5, etaSeconds: 12))
    }

    @Test func estimateIsUsedWhenTotalIsMissing() {
        let event = OutputParser.parse("GRAB\t250\tNA\t1000\tNA\tNA")
        #expect(event == .progress(fraction: 0.25, bytesPerSecond: nil, etaSeconds: nil))
    }

    @Test func fileLine() {
        #expect(OutputParser.parse("GRABFILE\t/Users/a/Grab/Big Buck Bunny.mp4") == .file(path: "/Users/a/Grab/Big Buck Bunny.mp4"))
    }

    @Test func convertingAndOther() {
        #expect(OutputParser.parse("[ExtractAudio] Destination: x.mp3") == .converting)
        #expect(OutputParser.parse("[Merger] Merging formats into x.mp4") == .converting)
        #expect(OutputParser.parse("[youtube] Extracting URL") == .other)
        #expect(OutputParser.parse("GRAB\tbroken") == .other)
    }

    @Test func linesSplitAcrossChunks() {
        let buffer = LineBuffer()
        #expect(buffer.append(Data("GRAB\t1".utf8)).isEmpty)
        #expect(buffer.append(Data("0\t100\nsecond\r\nthi".utf8)) == ["GRAB\t10\t100", "second"])
        #expect(buffer.flush() == "thi")
    }
}

@Suite("Preview and messages") struct PreviewTests {
    @Test func parsesLookup() throws {
        let json = #"{"title":" Big Buck Bunny ","thumbnail":"https://i.ytimg.com/a.jpg","duration":635,"uploader":"Blender"}"#
        let preview = try PreviewParser.parse(Data(json.utf8))
        #expect(preview.title == "Big Buck Bunny")
        #expect(preview.durationSeconds == 635)
        #expect(preview.thumbnail?.host == "i.ytimg.com")
    }

    @Test func rejectsBadLookup() {
        #expect(throws: PreviewParser.ParseError.self) { try PreviewParser.parse(Data("nope".utf8)) }
        #expect(throws: PreviewParser.ParseError.self) { try PreviewParser.parse(Data(#"{"id":"x"}"#.utf8)) }
    }

    @Test("Short, human messages", arguments: [
        ("ERROR: [youtube] abc: Private video. Sign in if you've been granted access", "This video is private."),
        ("ERROR: [youtube] abc: Video unavailable", "This video is unavailable."),
        ("ERROR: [Errno 8] nodename nor servname provided, or not known", "No internet connection."),
        ("ERROR: Unsupported URL: https://example.com", "This link isn't supported."),
        ("HTTP Error 429: Too Many Requests", "Too many requests. Try again later."),
        ("ERROR: ffmpeg not found. Please install", "The Converter is missing. Reopen Grab to get it again."),
        ("something strange", FailureMessage.generic),
    ])
    func messages(text: String, expected: String) {
        #expect(FailureMessage.from(text) == expected)
    }

    @Test func statusWords() {
        #expect(StatusText.line(speed: 12_400_000, eta: 75) == "12.4 MB/s · 1 min left")
        #expect(StatusText.line(speed: nil, eta: 30) == "30 s left")
        #expect(StatusText.line(speed: nil, eta: nil) == "")
        #expect(StatusText.duration(635) == "10:35")
    }
}

@Suite("Checksums") struct ChecksumTests {
    @Test func findsEntryInSums() {
        let b = String(repeating: "b", count: 64), c = String(repeating: "c", count: 64)
        let sums = "aaaa  yt-dlp\n\(b)  yt-dlp_macos\n\(c) *other"
        #expect(Checksum.expected(for: "yt-dlp_macos", in: sums) == b)
        #expect(Checksum.expected(for: "other", in: sums) == c)
        #expect(Checksum.expected(for: "missing", in: sums) == nil)
    }

    @Test func singleHash() {
        let hash = String(repeating: "A", count: 64)
        #expect(Checksum.single(in: "\(hash)  ffmpeg.zip\n") == hash.lowercased())
        #expect(Checksum.single(in: "not a hash") == nil)
    }

    @Test func hashesAFile() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "grab-sum-\(UUID().uuidString)")
        try Data("abc".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(try Checksum.sha256Hex(of: url) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }
}
