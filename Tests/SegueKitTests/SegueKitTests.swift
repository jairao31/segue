import Foundation
import Testing
@testable import SegueKit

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
        #expect(OutputParser.parse("GRABFILE\t/Users/a/Segue/Big Buck Bunny.mp4") == .file(path: "/Users/a/Segue/Big Buck Bunny.mp4"))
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
        ("ERROR: ffmpeg not found. Please install", "The Converter is missing. Reopen Segue to get it again."),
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
    @Test func emptyGenreWordsCountAsNoGenre() {
        #expect(TrackTags.usefulGenre("Music") == "")
        #expect(TrackTags.usefulGenre(" other ") == "")
        #expect(TrackTags.usefulGenre("Tech House") == "Tech House")
    }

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
        let url = FileManager.default.temporaryDirectory.appending(path: "segue-sum-\(UUID().uuidString)")
        try Data("abc".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(try Checksum.sha256Hex(of: url) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }
}

@Suite("Playlists") struct PlaylistTests {
    private let json = """
    {"title":"Open Movies","uploader":"Blender","entries":[
      {"id":"aaaaaaaaaaa","title":"Sintel","url":"https://www.youtube.com/watch?v=aaaaaaaaaaa","duration":888,
       "thumbnails":[{"url":"https://i.ytimg.com/small.jpg"},{"url":"https://i.ytimg.com/big.jpg"}]},
      {"id":"bbbbbbbbbbb","title":"[Private video]"},
      {"id":"ccccccccccc","title":"Spring","duration":464.5},
      {"title":"no id"}
    ]}
    """

    @Test func parsesEntries() throws {
        let info = try PlaylistParser.parse(Data(json.utf8))
        #expect(info.title == "Open Movies")
        #expect(info.entries.count == 3)
        #expect(info.availableEntries.map(\.id) == ["aaaaaaaaaaa", "ccccccccccc"])
        #expect(info.entries[0].thumbnail?.lastPathComponent == "big.jpg")
        #expect(info.entries[2].url.absoluteString == "https://www.youtube.com/watch?v=ccccccccccc")
        #expect(info.entries[2].durationSeconds == 464)
    }

    @Test func rejectsEmptyOrBad() {
        #expect(throws: PlaylistParser.ParseError.self) { try PlaylistParser.parse(Data("x".utf8)) }
        #expect(throws: PlaylistParser.ParseError.self) { try PlaylistParser.parse(Data(#"{"entries":[]}"#.utf8)) }
    }

    @Test func linkInAPlaylistOffersBothWays() throws {
        let link = try #require(LinkParser.parse("https://www.youtube.com/watch?v=aqz-KE-bpKQ&list=PLabc123XYZ"))
        #expect(link.asVideo?.kind == .video(id: "aqz-KE-bpKQ"))
        #expect(link.asPlaylist?.kind == .playlist(id: "PLabc123XYZ"))
        #expect(link.asPlaylist?.url.absoluteString == "https://www.youtube.com/playlist?list=PLabc123XYZ")
        let plain = try #require(LinkParser.parse("https://youtu.be/aqz-KE-bpKQ"))
        #expect(plain.asPlaylist == nil)
    }
}

@Suite("Queue") struct QueueTests {
    private func ids(_ n: Int) -> [UUID] { (0..<n).map { _ in UUID() } }

    @Test func neverMoreThanTheLimit() {
        let a = ids(5)
        let states: [(UUID, DownloadState)] = [(a[0], .downloading), (a[1], .queued), (a[2], .queued), (a[3], .queued), (a[4], .done)]
        let planner = QueuePlanner(limit: 2)
        #expect(planner.next(states: states.map { (id: $0.0, state: $0.1) }, paused: false) == [a[1]])
    }

    @Test func startsInOrderUpToTheLimit() {
        let a = ids(4)
        let states = a.map { (id: $0, state: DownloadState.queued) }
        #expect(QueuePlanner(limit: 3).next(states: states, paused: false) == Array(a.prefix(3)))
        #expect(QueuePlanner(limit: 1).next(states: states, paused: false) == [a[0]])
    }

    @Test func convertingStillUsesASlot() {
        let a = ids(3)
        let states: [(id: UUID, state: DownloadState)] = [(a[0], .converting), (a[1], .downloading), (a[2], .queued)]
        #expect(QueuePlanner(limit: 2).next(states: states, paused: false).isEmpty)
    }

    @Test func pausedStartsNothing() {
        let a = ids(2)
        let states = a.map { (id: $0, state: DownloadState.queued) }
        #expect(QueuePlanner(limit: 4).next(states: states, paused: true).isEmpty)
    }

    @Test func limitIsAtLeastOne() {
        #expect(QueuePlanner(limit: 0).limit == 1)
    }

    @Test func batchWords() {
        let summary = BatchSummary(items: [(.done, 1), (.done, 1), (.failed, 0.3), (.downloading, 0.5), (.queued, 0)])
        #expect(summary.text == "2 of 5 done · 1 failed")
        #expect(summary.hasFailures && summary.hasActive)
        #expect(abs(summary.fraction - (2 + 0.3 + 0.5) / 5) < 0.0001)
        #expect(BatchSummary(items: []).fraction == 0)
        #expect(BatchSummary(items: [(.done, 1)]).text == "1 of 1 done")
    }
}

@Suite("Updates") struct UpdateTests {
    @Test func newerVersionIsDetected() {
        #expect(VersionCompare.isNewer("2026.12.02", than: "2026.11.23"))
        #expect(VersionCompare.isNewer("v2026.11.23.1", than: "2026.11.23"))
        #expect(!VersionCompare.isNewer("2026.11.23", than: "2026.11.23"))
        #expect(!VersionCompare.isNewer("2026.11.22", than: "2026.11.23"))
        #expect(!VersionCompare.isNewer("", than: "2026.11.23"))
    }

    @Test func releaseTagIsRead() {
        #expect(VersionCompare.releaseTag(in: Data(#"{"tag_name":"2026.12.02","name":"x"}"#.utf8)) == "2026.12.02")
        #expect(VersionCompare.releaseTag(in: Data("nope".utf8)) == nil)
    }

    @Test func dailyCheckRunsOncePerDay() {
        let now = Date.now
        #expect(UpdatePolicy.shouldCheck(last: nil, now: now))
        #expect(!UpdatePolicy.shouldCheck(last: now.addingTimeInterval(-3600), now: now))
        #expect(UpdatePolicy.shouldCheck(last: now.addingTimeInterval(-25 * 3600), now: now))
    }

    @Test func siteChangeUpdatesOnceThenStops() {
        var guardrail = AutoUpdateGuard()
        let id = UUID()
        let error = "ERROR: [youtube] abc: Unable to extract player response; please report this issue"
        let first = guardrail.shouldUpdateAndRetry(id: id, errorText: error)
        let second = guardrail.shouldUpdateAndRetry(id: id, errorText: error)
        let other = guardrail.shouldUpdateAndRetry(id: UUID(), errorText: "ERROR: Private video")
        #expect(first)
        #expect(!second)
        #expect(!other)
    }
}

@Suite("Default choices") struct DefaultChoiceTests {
    @Test func everyChoiceMapsToArguments() {
        for quality in VideoQuality.allCases {
            let args = DownloadOptions(kind: .video, videoQuality: quality).arguments(saveFolder: "/s", tempFolder: "/t", ffmpegDirectory: nil)
            let format = args[args.firstIndex(of: "-f")! + 1]
            switch quality {
            case .best: #expect(format == "bv*+ba/b")
            case .p1080: #expect(format.contains("height<=?1080"))
            case .p720: #expect(format.contains("height<=?720"))
            case .p480: #expect(format.contains("height<=?480"))
            }
        }
        func audio(_ f: AudioFormat) -> [String] {
            DownloadOptions(kind: .audio, audioFormat: f).arguments(saveFolder: "/s", tempFolder: "/t", ffmpegDirectory: nil)
        }
        #expect(audio(.mp3High).contains("320K") && audio(.mp3High).contains("mp3"))
        #expect(audio(.mp3Low).contains("128K"))
        #expect(audio(.m4a).contains("m4a") && !audio(.m4a).contains("--audio-quality"))
    }
}

@Suite("History") struct HistoryTests {
    @Test func searchIgnoresCaseAndAccents() {
        #expect(HistorySearch.matches(title: "Café Société", query: "cafe"))
        #expect(HistorySearch.matches(title: "Big Buck Bunny", query: "  BUCK "))
        #expect(HistorySearch.matches(title: "anything", query: ""))
        #expect(!HistorySearch.matches(title: "Sintel", query: "bunny"))
    }

    @Test func filtersCombineWithSearch() {
        func m(_ kind: MediaKind, _ state: DownloadState, _ query: String, _ filter: HistoryFilter) -> Bool {
            HistorySearch.matches(title: "Sintel", kind: kind, state: state, query: query, filter: filter)
        }
        #expect(m(.video, .done, "sin", .video))
        #expect(!m(.audio, .done, "sin", .video))
        #expect(m(.audio, .failed, "", .failed))
        #expect(!m(.audio, .done, "", .failed))
        #expect(!m(.video, .done, "zzz", .all))
    }
}

@Suite("Playlist pages") struct PlaylistPageTests {
    private func entries(_ n: Int) -> [PlaylistEntry] {
        (0..<n).map { PlaylistEntry(id: "v\($0)", title: "T\($0)", url: URL(string: "https://example.com/\($0)")!, isAvailable: $0 != 1) }
    }

    @Test func pagesOfTwenty() {
        let pager = Pager(total: 1859)
        #expect(pager.pageCount == 93)
        #expect(pager.range(page: 1) == 0..<20)
        #expect(pager.range(page: 93) == 1840..<1859)
        #expect(pager.clamped(200) == 93 && pager.clamped(0) == 1)
        #expect(Pager(total: 0).pageCount == 1 && Pager(total: 0).range(page: 1).isEmpty)
        #expect(Pager(total: 20).pageCount == 1 && Pager(total: 21).pageCount == 2)
    }

    @Test func nothingIsTickedAtFirst() {
        let selection = ItemSelection(entries: entries(5))
        #expect(selection.count == 0 && selection.total == 4)
    }

    @Test func tickingAPageAtOnce() {
        var selection = ItemSelection(entries: entries(5))
        selection.set(["v0", "v1", "v2"], on: true)
        #expect(selection.chosenIDs == ["v0", "v2"])
        #expect(selection.allSelected(in: ["v0", "v1", "v2"]))
        selection.set(["v0", "v1", "v2"], on: false)
        #expect(selection.count == 0 && !selection.allSelected(in: ["v0"]))
        #expect(!selection.allSelected(in: []))
    }

    @Test func oneClickTogglesOnce() {
        var selection = ItemSelection(entries: entries(3))
        selection.toggle("v0")
        #expect(selection.contains("v0"))
        selection.toggle("v0")
        #expect(!selection.contains("v0"))
        selection.toggle("v1")
        #expect(selection.count == 0)
    }
}

@Suite("Speed limit") struct SpeedLimitTests {
    @Test func unlimitedHasNoArgument() {
        #expect(SpeedLimit.argument(totalKilobytesPerSecond: 0, parallel: 2) == nil)
        let args = DownloadOptions().arguments(saveFolder: "/s", tempFolder: "/t", ffmpegDirectory: nil)
        #expect(!args.contains("--limit-rate"))
    }

    @Test func capIsSharedByRunningDownloads() {
        #expect(SpeedLimit.argument(totalKilobytesPerSecond: 2_000, parallel: 1) == "2000K")
        #expect(SpeedLimit.argument(totalKilobytesPerSecond: 2_000, parallel: 4) == "500K")
        #expect(SpeedLimit.argument(totalKilobytesPerSecond: 100, parallel: 4) == "50K")
        let args = DownloadOptions().arguments(saveFolder: "/s", tempFolder: "/t", ffmpegDirectory: nil, rateLimit: "500K")
        #expect(args[args.firstIndex(of: "--limit-rate")! + 1] == "500K")
    }

    @Test func titlesAreReadable() {
        #expect(SpeedLimit.title(0) == "Unlimited")
        #expect(SpeedLimit.title(500) == "500 KB/s")
        #expect(SpeedLimit.title(2_000) == "2 MB/s")
    }
}

@Suite("Duplicates") struct DuplicateTests {
    @Test func findsAccentsSpelledEitherWay() {
        let files = ["El Alfa - La Mam\u{E1} de la Mam\u{E1}.mp3".decomposedStringWithCanonicalMapping]
        #expect(DuplicateFinder.existing(title: "La Mam\u{E1} de la Mam\u{E1}", fileExtension: "mp3", in: files) != nil)
        #expect(DuplicateFinder.normalize("Дорога 東京") == "дорога東京")
    }

    @Test func knowsSongsInAnyFolder() {
        var owned = OwnedSongs()
        owned.add(link: "https://a")
        owned.add(artist: "KAYTRANADA, Kali Uchis", title: "10%", seconds: 187)
        #expect(owned.contains(link: "https://a", title: "Anything", seconds: nil))
        #expect(owned.contains(link: "https://b", title: "10 %", seconds: 188))
        #expect(!owned.contains(link: "https://b", title: "10%", seconds: 240))
        #expect(!owned.contains(link: "https://b", title: "10%", seconds: nil))
        #expect(owned.contains(link: "https://b", title: "Kaytranada, Kali Uchis - 10%", seconds: nil))
        #expect(!owned.contains(link: "https://b", title: "!!!", seconds: 187))
    }

    @Test func findsAVideoByTitle() {
        let files = ["Other.mp4", "Big Buck Bunny.mp4", "Big Buck Bunny.mp3"]
        #expect(DuplicateFinder.existing(title: "Big Buck Bunny", fileExtension: "mp4", in: files) == "Big Buck Bunny.mp4")
        #expect(DuplicateFinder.existing(title: "Big Buck Bunny", fileExtension: "m4a", in: files) == nil)
    }

    @Test func findsAudioNamedWithTheArtist() {
        let files = ["Lauren Marvellous - Oden & Fatzo (Official Video).mp3"]
        #expect(DuplicateFinder.existing(title: "Oden & Fatzo (Official Video)", fileExtension: "mp3", in: files) != nil)
        #expect(DuplicateFinder.existing(title: "Something Else", fileExtension: "mp3", in: files) == nil)
    }

    @Test func ignoresPunctuationAndHiddenFiles() {
        #expect(DuplicateFinder.existing(title: "Tears: of Steel?", fileExtension: "mp4", in: ["Tears - of Steel.mp4"]) != nil)
        #expect(DuplicateFinder.existing(title: "Song", fileExtension: "mp3", in: [".Song.mp3"]) == nil)
        #expect(DuplicateFinder.existing(title: "!!!", fileExtension: "mp3", in: ["a.mp3"]) == nil)
    }

    @Test func aBigPlaylistIsCheckedQuickly() {
        let index = DuplicateFinder.Index((0..<2_000).map { "Artist \($0) - Song Number \($0).mp3" }, fileExtension: "mp3")
        // Processor time, not the clock on the wall, so other tests running beside this one do not count.
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        let hits = (0..<500).filter { index.existing(title: "Song Number \($0 * 5)") != nil }
        #expect(hits.count == 400)
        #expect(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start < 2_000_000_000)
    }

    @Test func keepBothPicksAFreeName() {
        var taken: Set<String> = ["Song.mp3"]
        #expect(DuplicateFinder.uniqueName("Song.mp3") { taken.contains($0) } == "Song 2.mp3")
        taken.insert("Song 2.mp3")
        #expect(DuplicateFinder.uniqueName("Song.mp3") { taken.contains($0) } == "Song 3.mp3")
        #expect(DuplicateFinder.uniqueName("Free.mp3") { taken.contains($0) } == "Free.mp3")
    }
}

@Suite("Camelot keys") struct CamelotTests {
    @Test func rekordboxNamesMapToCodes() {
        let expected = ["Em": "9A", "Am": "8A", "Fm": "4A", "F#m": "11A", "Abm": "1A", "Ebm": "2A", "Bbm": "3A",
                        "Dbm": "12A", "Cm": "5A", "Dm": "7A", "Bm": "10A", "Gm": "6A", "Ab": "4B", "C": "8B",
                        "G": "9B", "B": "1B", "F#": "2B", "E": "12B"]
        for (name, code) in expected {
            #expect(CamelotKey(name)?.code == code, "\(name)")
        }
    }

    @Test func otherSpellingsMeanTheSameKey() {
        #expect(CamelotKey("G#m")?.code == "1A")
        #expect(CamelotKey("C#m")?.code == "12A")
        #expect(CamelotKey("Gb")?.code == "2B")
        #expect(CamelotKey("F♯ minor")?.code == "11A")
        #expect(CamelotKey("E flat major")?.code == "5B")
        #expect(CamelotKey("a minor")?.code == "8A")
        #expect(CamelotKey("8a")?.code == "8A")
        #expect(CamelotKey("12B")?.name == "E")
    }

    @Test func notKeysAreRejected() {
        for text in ["", "H", "13A", "0B", "Hm", "H#", "X minor", "hello"] { #expect(CamelotKey(text) == nil, "\(text)") }
    }

    @Test func everyKeyRoundTrips() {
        for number in 1...12 {
            for minor in [true, false] {
                let key = CamelotKey(number: number, isMinor: minor)!
                #expect(CamelotKey(key.name) == key)
                #expect(CamelotKey(key.code) == key)
            }
        }
    }

    @Test func movesWrapAroundTheWheel() {
        let a12 = CamelotKey("12A")!
        #expect(a12.shifted(by: 1).code == "1A")
        #expect(CamelotKey("1A")!.shifted(by: -1).code == "12A")
        #expect(CamelotKey("8A")!.shifted(by: 2).code == "10A")
        #expect(CamelotKey("8A")!.shifted(by: -5).code == "3A")
        #expect(CamelotKey("8A")!.shifted(by: -3).code == "5A")
    }

    @Test func safeMovesAreFourKeys() {
        let eight = CamelotKey("8A")!
        let safe = MixFinder.compatibleKeys(of: eight).map(\.code).sorted()
        #expect(safe == ["7A", "8A", "8B", "9A"])
        #expect(MixMove.between(eight, CamelotKey("9A")!) == .oneStepUp)
        #expect(MixMove.between(eight, CamelotKey("8B")!) == .relative)
        #expect(MixMove.between(eight, CamelotKey("10A")!) == .energyBoost)
        #expect(MixMove.between(eight, CamelotKey("3A")!) == .jawsMix)
        #expect(MixMove.between(eight, CamelotKey("5A")!) == .payAttention)
        #expect(MixMove.between(eight, CamelotKey("4B")!) == nil)
    }
}

@Suite("Mix Finder") struct MixFinderTests {
    private func c(_ id: String, _ key: String?, _ bpm: Double?) -> MixCandidate {
        MixCandidate(id: id, key: key.flatMap { CamelotKey($0) }, bpm: bpm)
    }

    @Test func safeFirstThenNearestTempo() {
        let base = c("base", "8A", 126)
        let all = [base, c("far", "9A", 140), c("same", "8A", 128), c("boost", "10A", 126), c("near", "9A", 127), c("none", "2B", 126)]
        let result = MixFinder.suggestions(for: base, in: all)
        #expect(result.map(\.id) == ["same", "near", "far", "boost"])
        #expect(result[0].move == .sameKey && result[0].bpmDifference == 2)
        #expect(result[2].tempoIsFar && !result[1].tempoIsFar)
    }

    @Test func advancedMovesCanBeHidden() {
        let base = c("base", "8A", 126)
        let all = [base, c("boost", "10A", 126), c("safe", "7A", 126)]
        #expect(MixFinder.suggestions(for: base, in: all, includeAdvanced: false).map(\.id) == ["safe"])
    }

    @Test func tracksWithoutAKeyGiveNothing() {
        let base = c("base", nil, 126)
        #expect(MixFinder.suggestions(for: base, in: [base, c("x", "8A", 126)]).isEmpty)
    }

    @Test func unknownTempoGoesLast() {
        let base = c("base", "8A", 126)
        let all = [base, c("blank", "8A", nil), c("known", "8A", 130)]
        #expect(MixFinder.suggestions(for: base, in: all).map(\.id) == ["known", "blank"])
    }

    @Test func practicePairNeedsCloseTempoAndSafeKey() {
        var rng = SystemRandomNumberGenerator()
        let all = [c("a", "8A", 126), c("b", "9A", 127), c("c", "3B", 126), c("d", "8A", 140)]
        let pair = PracticePair.pick(from: all, using: &rng)
        #expect(pair.map { Set([$0.0.id, $0.1.id]) } == ["a", "b"])
        #expect(PracticePair.pick(from: [c("a", "8A", 126), c("d", "8A", 140)], using: &rng) == nil)
        #expect(PracticePair.pick(from: [], using: &rng) == nil)
    }
}

@Suite("Crate import") struct CrateImportTests {
    @Test func readsTagsFromProbeOutput() {
        let json = #"{"format":{"duration":"187.4","tags":{"title":"Ocean","artist":"FISHER","genre":"House","TBPM":"128","TKEY":"Am"}}}"#
        let info = TrackTags.parse(probeJSON: Data(json.utf8), path: "/m/Ocean.mp3")
        #expect(info.title == "Ocean" && info.artist == "FISHER" && info.genre == "House")
        #expect(info.bpm == 128 && info.key?.code == "8A" && info.durationSeconds == 187)
    }

    @Test func missingTagsGiveNoKeyAndNoTempo() {
        let json = #"{"format":{"tags":{"title":"X","TBPM":"0","TKEY":"nonsense"}}}"#
        let info = TrackTags.parse(probeJSON: Data(json.utf8), path: "/m/X.mp3")
        #expect(info.bpm == nil && info.key == nil)
        let bare = TrackTags.parse(probeJSON: Data("{}".utf8), path: "/m/Some Song.flac")
        #expect(bare.title == "Some Song" && bare.artist == "" && bare.key == nil)
        #expect(TrackTags.parse(probeJSON: Data("oops".utf8), path: "/m/a.mp3").title == "a")
    }

    @Test func audioFilesAreRecognized() {
        #expect(TrackTags.isAudio("/a/b.MP3") && TrackTags.isAudio("/a/b.flac") && TrackTags.isAudio("/a/b.aiff"))
        #expect(!TrackTags.isAudio("/a/b.jpg") && !TrackTags.isAudio("/a/b.txt") && !TrackTags.isAudio("/a/b"))
    }
}

@Suite("Crate filter") struct CrateFilterTests {
    private let rows = [
        CrateEntry(id: "1", title: "Ocean", artist: "FISHER", genre: "House", key: CamelotKey("Am"), bpm: 128),
        CrateEntry(id: "2", title: "Café del Mar", artist: "Energy 52", genre: "Trance", key: CamelotKey("Em"), bpm: 136),
        CrateEntry(id: "3", title: "Nothing Known", artist: "", genre: "", key: nil, bpm: nil),
    ]

    @Test func emptyFilterShowsEverything() {
        #expect(CrateFilter().apply(to: rows).count == 3 && !CrateFilter().isActive)
    }

    @Test func searchIgnoresCaseAndAccents() {
        var filter = CrateFilter()
        filter.search = "cafe MAR"
        #expect(filter.apply(to: rows).map(\.id) == ["2"])
        filter.search = "fisher ocean"
        #expect(filter.apply(to: rows).map(\.id) == ["1"])
    }

    @Test func filtersCombine() {
        var filter = CrateFilter()
        filter.keys = [CamelotKey("Am")!, CamelotKey("Em")!]
        filter.minBPM = 130
        #expect(filter.apply(to: rows).map(\.id) == ["2"])
        filter.genre = "house"
        #expect(filter.apply(to: rows).isEmpty)
        #expect(filter.isActive)
    }
}

/// Audio made in code, so the detectors can be checked against answers we know.
private enum Synth {
    static let rate = AudioAnalysis.sampleRate

    /// A four-on-the-floor loop: kick on every beat, clap on 2 and 4, hat between beats.
    static func dance(bpm: Double, seconds: Double) -> [Float] {
        var out = [Float](repeating: 0, count: Int(seconds * rate))
        let beat = 60 / bpm
        var seed: UInt32 = 12345
        func noise() -> Float { seed = seed &* 1664525 &+ 1013904223; return Float(seed >> 8) / Float(1 << 24) * 2 - 1 }
        var n = 0
        var t = 0.0
        while t < seconds {
            let start = Int(t * rate)
            // Kick
            for i in 0..<Int(0.18 * rate) where start + i < out.count {
                let time = Double(i) / rate
                out[start + i] += Float(sin(2 * .pi * (55 + 90 * exp(-time * 40)) * time) * exp(-time * 18)) * 0.9
            }
            // Hat halfway to the next beat
            let hat = Int((t + beat / 2) * rate)
            for i in 0..<Int(0.04 * rate) where hat + i < out.count { out[hat + i] += noise() * Float(exp(-Double(i) / rate * 90)) * 0.25 }
            // Clap on beats 2 and 4
            if n % 2 == 1 {
                for i in 0..<Int(0.08 * rate) where start + i < out.count { out[start + i] += noise() * Float(exp(-Double(i) / rate * 45)) * 0.4 }
            }
            n += 1
            t += beat
        }
        return out
    }

    /// Chords one after another, each with a bass note and a few overtones. `chords` hold note numbers (0 is C).
    static func chords(_ chords: [[Int]], each seconds: Double, repeats: Int) -> [Float] {
        var out: [Float] = []
        for _ in 0..<repeats {
            for chord in chords {
                let count = Int(seconds * rate)
                var block = [Float](repeating: 0, count: count)
                for (index, note) in chord.enumerated() {
                    let octave = index == 0 ? 2 : 4
                    let frequency = 440 * pow(2, Double(note - 9 + 12 * (octave - 4)) / 12)
                    for harmonic in 1...3 {
                        let amplitude = Float(1 / Double(harmonic)) * (index == 0 ? 1.4 : 1)
                        for i in 0..<count { block[i] += amplitude * Float(sin(2 * .pi * frequency * Double(harmonic) * Double(i) / rate)) }
                    }
                }
                out += block
            }
        }
        return out
    }
}

@Suite("Audio analysis") struct AnalysisTests {
    @Test func findsTempoOfADanceLoop() {
        for bpm in [100.0, 124.0, 128.0, 140.0] {
            let found = AudioAnalysis.analyse(Synth.dance(bpm: bpm, seconds: 20)).bpm
            #expect(found != nil && abs(found! - bpm) <= 0.6, "wanted \(bpm), got \(String(describing: found))")
        }
    }

    @Test func findsAMinorFromChords() {
        // Am, Dm, E, Am
        let audio = Synth.chords([[9, 0, 4], [2, 5, 9], [4, 8, 11], [9, 0, 4]], each: 2, repeats: 2)
        #expect(AudioAnalysis.analyse(audio).key?.code == "8A")
    }

    @Test func findsEMajorFromChords() {
        // E, A, B, E
        let audio = Synth.chords([[4, 8, 11], [1, 4, 8], [9, 1, 4], [4, 8, 11]], each: 2, repeats: 2)
        #expect(AudioAnalysis.analyse(audio).key?.code == "12B")
    }

    @Test func tooShortOrSilentGivesNothing() {
        #expect(AudioAnalysis.analyse([Float](repeating: 0.3, count: 22_050 * 2)) == AudioAnalysis.Result())
        let silent = AudioAnalysis.analyse([Float](repeating: 0, count: 22_050 * 10))
        #expect(silent.key == nil && silent.bpm == nil)
    }

    @Test func transformFindsASineWave() {
        let fft = FFT(size: 1024)
        var re = (0..<1024).map { Float(sin(2 * Double.pi * 64 * Double($0) / 1024)) }
        var im = [Float](repeating: 0, count: 1024)
        fft.transform(re: &re, im: &im)
        let magnitudes = (0..<512).map { (re[$0] * re[$0] + im[$0] * im[$0]).squareRoot() }
        #expect(magnitudes.firstIndex(of: magnitudes.max()!) == 64)
    }
}

@Suite("Learning content") struct LearningTests {
    @Test func deckControlsHaveUniqueIDsAndStayInsidePicture() {
        let ids = DeckLayout.controls.map(\.id)
        #expect(Set(ids).count == ids.count)
        for control in DeckLayout.controls {
            #expect(control.x >= 0 && control.y >= 0 && control.x + control.width <= 1.0001 && control.y + control.height <= 1.0001, "\(control.id)")
            #expect(!control.what.isEmpty)
        }
    }

    @Test func deckControlsDoNotOverlap() {
        let all = DeckLayout.controls
        for (i, a) in all.enumerated() {
            for b in all[(i + 1)...] {
                let overlapX = min(a.x + a.width, b.x + b.width) - max(a.x, b.x)
                let overlapY = min(a.y + a.height, b.y + b.height) - max(a.y, b.y)
                #expect(!(overlapX > 0.0005 && overlapY > 0.0005), "\(a.id) overlaps \(b.id)")
            }
        }
    }

    @Test func bothDecksHaveTheSameControls() {
        let left = DeckLayout.controls.filter { $0.place == .left }.map { String($0.id.dropFirst(5)) }
        let right = DeckLayout.controls.filter { $0.place == .right }.map { String($0.id.dropFirst(6)) }
        #expect(left == right && !left.isEmpty)
    }

    @Test func drillsAreComplete() {
        let ids = Drills.all.map(\.id)
        #expect(Set(ids).count == ids.count)
        for drill in Drills.all { #expect(drill.steps.count >= 3 && !drill.goal.isEmpty, "\(drill.id)") }
        #expect(Drills.all.contains { $0.needsPair } && Drills.all.contains { !$0.needsPair })
    }

    @Test func glossaryLinksPointToRealTerms() {
        let names = Set(Glossary.all.map(\.name))
        #expect(names.count == Glossary.all.count)
        for term in Glossary.all {
            for link in term.related { #expect(names.contains(link), "\(term.name) links to missing \(link)") }
        }
    }

    @Test func glossarySearchFindsByNameAndText() {
        #expect(Glossary.search("bass swap").first?.name == "Bass swap")
        #expect(Glossary.search("kick").contains { $0.name == "Beat" })
        #expect(Glossary.search("", in: .keys).allSatisfy { $0.group == .keys })
    }
}

@Suite("Set planner") struct SetPlannerTests {
    func item(_ id: String, _ key: String?, _ bpm: Double?, seconds: Int = 300) -> SetItem {
        SetItem(id: id, title: id, artist: "A", key: key.flatMap { CamelotKey($0) }, bpm: bpm, durationSeconds: seconds, path: "/m/\(id).mp3")
    }

    @Test func joinsAreJudgedByKeyAndTempo() {
        #expect(SetPlanner.join(from: item("a", "8A", 124), to: item("b", "9A", 126)).level == .smooth)
        #expect(SetPlanner.join(from: item("a", "8A", 124), to: item("b", "10A", 126)).level == .bold)
        #expect(SetPlanner.join(from: item("a", "8A", 124), to: item("b", "2B", 126)).level == .risky)
        #expect(SetPlanner.join(from: item("a", "8A", 124), to: item("b", "8A", 140)).level == .risky)
        #expect(SetPlanner.join(from: item("a", nil, 124), to: item("b", "8A", 124)).level == .unknown)
        #expect(SetPlanner.join(from: item("a", "8A", 124), to: item("b", "9A", 126)).bpmDifference == 2)
    }

    @Test func orderStartsSlowAndKeepsJoinsSmooth() {
        let tracks = [item("hi", "8A", 130), item("lo", "7A", 122), item("mid", "8A", 126), item("odd", "2B", 128), item("mid2", "9A", 127)]
        let order = SetPlanner.suggestedOrder(tracks)
        #expect(order.first?.id == "lo" && Set(order.map(\.id)) == Set(tracks.map(\.id)))
        #expect(SetPlanner.riskyCount(order) <= SetPlanner.riskyCount(tracks))
        let smoothOnly = [item("a", "8A", 124), item("c", "9A", 128), item("b", "8A", 126), item("d", "9A", 124)]
        #expect(SetPlanner.riskyCount(SetPlanner.suggestedOrder(smoothOnly)) == 0)
    }

    @Test func totalsAndExport() {
        let tracks = [item("one", "8A", 124, seconds: 200), item("two", "9A", 126, seconds: 250)]
        #expect(SetPlanner.totalSeconds(tracks) == 450)
        let m3u = SetPlanner.m3u(tracks)
        #expect(m3u.hasPrefix("#EXTM3U\n#EXTINF:200,A - one\n/m/one.mp3\n"))
        #expect(m3u.hasSuffix("/m/two.mp3\n"))
    }

    @Test func tracksWithoutFilesAreLeftOutOfTheExport() {
        let missing = SetItem(id: "x", title: "x")
        #expect(SetPlanner.m3u([missing]) == "#EXTM3U\n")
    }

    @Test func copiesAreNumberedAndSafe() {
        let tracks = [item("a/b", "8A", 124), item("c", "9A", 126), item("c", "9A", 126)]
        let plan = SetPlanner.copyPlan(tracks)
        #expect(plan.map(\.fileName) == ["01 A - a-b.mp3", "02 A - c.mp3", "03 A - c.mp3"])
        #expect(Set(plan.map(\.fileName)).count == 3)
        #expect(SetPlanner.copyPlan([SetItem(id: "x", title: "no file")]).isEmpty)
    }

    @Test func folderPlaylistPointsAtTheCopies() {
        let plan = SetPlanner.copyPlan([item("one", "8A", 124, seconds: 100)])
        let text = SetPlanner.m3u(for: plan, in: "/out/Set 1")
        #expect(text == "#EXTM3U\n#EXTINF:100,A - one\n/out/Set 1/01 A - one.mp3\n")
    }
}

@Suite("Carry over from Grab")
struct LegacyDataTests {
    private func support() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("segue-legacy-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url.appendingPathComponent("Grab/tools"), withIntermediateDirectories: true)
        return url
    }

    private func write(_ text: String, _ url: URL) throws { try text.write(to: url, atomically: true, encoding: .utf8) }
    private func read(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    @Test func copiesTheDatabaseAndToolsOnce() throws {
        let root = try support()
        defer { try? FileManager.default.removeItem(at: root) }
        try write("db", root.appendingPathComponent("Grab/Grab.store"))
        try write("wal", root.appendingPathComponent("Grab/Grab.store-wal"))
        try write("tool", root.appendingPathComponent("Grab/tools/yt-dlp"))
        let url = LegacyData.store(in: root)
        #expect(url.path == root.appendingPathComponent("Segue/Segue.store").path)
        #expect(read(url) == "db")
        #expect(read(root.appendingPathComponent("Segue/Segue.store-wal")) == "wal")
        #expect(read(root.appendingPathComponent("Segue/tools/yt-dlp")) == "tool")
        #expect(read(root.appendingPathComponent("Grab/Grab.store")) == "db")
        try write("changed", url)
        #expect(read(LegacyData.store(in: root)) == "changed")
    }

    @Test func aFreshMacGetsAnEmptyPlace() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("segue-fresh-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let url = LegacyData.store(in: root)
        #expect(url.lastPathComponent == "Segue.store")
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test func settingsComeOverWithoutOverwriting() {
        let name = "segue-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("mine", forKey: "appearance.accent")
        LegacyData.carryOverSettings(["appearance.accent": "old", "saveFolder": "/music"], into: defaults)
        #expect(defaults.string(forKey: "appearance.accent") == "mine")
        #expect(defaults.string(forKey: "saveFolder") == "/music")
        defaults.removeObject(forKey: "saveFolder")
        LegacyData.carryOverSettings(["saveFolder": "/music"], into: defaults)
        #expect(defaults.string(forKey: "saveFolder") == nil)
    }
}

