import Foundation
import Testing
@testable import SegueKit

@Suite("Energy and phrases") struct ListeningTests {
    /// Drum hits on every beat, with a hat and a held tone from the given beat on.
    static func track(seconds: Double, bpm: Double, first: Double = 0, hats: ClosedRange<Int>? = nil, level: Float = 0.5) -> [Float] {
        let rate = AudioAnalysis.sampleRate
        var out = [Float](repeating: 0, count: Int(seconds * rate))
        var beat = 0, at = first
        var noise: UInt32 = 7
        while at < seconds {
            let start = Int(at * rate)
            for i in 0..<Int(0.12 * rate) where start + i < out.count {
                out[start + i] += level * Float(exp(-Double(i) / 700) * sin(2 * .pi * 60 * Double(i) / rate))
            }
            if hats?.contains(beat) == true {
                for i in 0..<Int(60 / bpm * rate) where start + i < out.count {
                    noise = noise &* 1_664_525 &+ 1_013_904_223
                    out[start + i] += level * 0.4 * (Float(noise >> 16) / 32_768 - 1)
                }
            }
            beat += 1
            at = first + Double(beat) * 60 / bpm
        }
        return out
    }

    @Test func aLoudBusyTrackHasMoreEnergy() throws {
        let calm = try #require(Energy.estimate(Self.track(seconds: 20, bpm: 100, level: 0.05), bpm: 100))
        let hard = try #require(Energy.estimate(Self.track(seconds: 20, bpm: 130, hats: 0...100, level: 0.9), bpm: 130))
        #expect(calm < hard)
        #expect((1...10).contains(calm) && (1...10).contains(hard))
        #expect(Energy.estimate([Float](repeating: 0, count: 100_000), bpm: 120) == nil)
    }

    @Test func phrasesStartWhereTheMusicChanges() throws {
        // The first beat is at 0.3 s and the hats play from beat 36 to 99: phrases start on beats 4, 36, 68, 100.
        let samples = Self.track(seconds: 90, bpm: 120, first: 0.3, hats: 36...99)
        let found = try #require(TrackStructure.find(samples, rate: AudioAnalysis.sampleRate, bpm: 120))
        #expect(abs(found.beat - 0.5) < 0.001)
        #expect(abs((found.phrases.first ?? 0) - 2.3) < 0.08, "\(found.phrases.prefix(3))")
        for time in [18.3, 50.3] { #expect(found.changes.contains { abs($0 - time) < 0.1 }, "\(found.changes)") }
        #expect(found.mixOut.map { found.phrases.contains($0) } == true)
    }

    @Test func aTrackWithoutTempoOrLengthHasNoPhrases() {
        #expect(TrackStructure.find([Float](repeating: 0.1, count: 22_050 * 60), rate: 22_050, bpm: 0) == nil)
        #expect(TrackStructure.find(Self.track(seconds: 10, bpm: 120), rate: 22_050, bpm: 120) == nil)
    }

    /// Every note as loud as the next has no key. Segue still answers, but says it is not sure.
    @Test func soundWithoutAKeyIsUnsure() throws {
        var seed: UInt32 = 7
        let noise = (0..<22_050 * 30).map { _ -> Float in
            seed = seed &* 1664525 &+ 1013904223
            return Float(seed >> 8) / Float(1 << 24) * 2 - 1
        }
        let found = AudioAnalysis.analyse(noise)
        #expect(found.keyConfidence < AudioAnalysis.unsure, "\(found.keyConfidence)")
    }

    /// 1 means that a person or the file gave the key, so an answer never gets there.
    @Test func anAnswerIsNeverFullySure() throws {
        let chord = (0..<22_050 * 20).map { i -> Float in
            [110.0, 220, 261.63, 329.63].reduce(Float(0)) { $0 + Float(sin(2 * .pi * $1 * Double(i) / 22_050)) * 0.2 }
        }
        let found = AudioAnalysis.analyse(chord)
        #expect(found.key?.code == "8A" && found.keyConfidence > AudioAnalysis.unsure && found.keyConfidence < 1)
    }
}

@Suite("Practice memory") struct PracticeMemoryTests {
    let a = UUID(), b = UUID(), c = UUID()
    let now = Date(timeIntervalSince1970: 1_790_000_000)
    func log(_ x: UUID, _ y: UUID, _ rating: Int, daysAgo: Double) -> PracticeLog {
        PracticeLog(a: x, b: y, title: "Pair", drill: "Bass swap", note: "", rating: rating, seconds: 120, date: now.addingTimeInterval(-daysAgo * 86_400))
    }

    @Test func hardPairsComeBackFirst() {
        let due = PracticeMemory.due([log(a, b, 1, daysAgo: 3), log(b, c, 3, daysAgo: 5), log(a, c, 4, daysAgo: 5)], now: now)
        #expect(due.map(\.a) == [b, a] || due.map(\.a) == [a, b])
        #expect(!due.contains { $0.a == a && $0.b == c })
    }

    @Test func everyGoodAttemptWaitsLonger() {
        #expect(PracticeMemory.due([log(a, b, 3, daysAgo: 5)], now: now).count == 1)
        #expect(PracticeMemory.due([log(a, b, 3, daysAgo: 5), log(a, b, 3, daysAgo: 9)], now: now).isEmpty)
        #expect(PracticeMemory.wait(rating: 4, streak: 20) == 90)
        // The latest attempt decides.
        #expect(PracticeMemory.due([log(a, b, 1, daysAgo: 2), log(a, b, 4, daysAgo: 3)], now: now).first?.rating == 1)
    }

    @Test func progressCountsDaysAndWeeks() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let progress = PracticeMemory.progress([log(a, b, 4, daysAgo: 0), log(a, b, 2, daysAgo: 1), log(b, c, 3, daysAgo: 2), log(b, c, 1, daysAgo: 20)], now: now, calendar: calendar)
        #expect(progress.streak == 3)
        #expect(progress.goodPercent == 50)
        #expect(progress.weeks.count == 8)
        #expect(progress.weeks.reduce(0) { $0 + $1.good + $1.rough } == 4)
        #expect(PracticeMemory.progress([], now: now).streak == 0)
    }
}

@Suite("Set lists") struct SetListTests {
    @Test func readsTimedLines() {
        let songs = SetListParser.parse(chapters: [], description: """
        Recorded live. Doors open at 22:00
        00:00 Nova Lane - Midnight Drive [Night Label]
        [04:10] ID - ID
        09:30 Pier 9 – Low Tide [Extended Mix]
        1:02:05 | 04. Mara, Jon - Glass (Club Mix)
        https://example.com/12:30
        """)
        #expect(songs.map(\.title) == ["Midnight Drive", "ID", "Low Tide [Extended Mix]", "Glass (Club Mix)"])
        #expect(songs.map(\.start) == [0, 250, 570, 3725])
        #expect(songs.map(\.artist) == ["Nova Lane", "ID", "Pier 9", "Mara, Jon"])
        #expect(songs[1].isUnknown)
    }

    @Test func readsNumberedLinesAndChapters() {
        let numbered = SetListParser.parse(chapters: [], description: "Tracklist:\n1. A - One\n2. B - Two\n3) C - Three")
        #expect(numbered.map(\.title) == ["One", "Two", "Three"] && numbered[0].start == nil)
        let chapters = [("A - One", 0), ("B - Two", 200), ("C - Three", 400)].map { SetListParser.Chapter(title: $0.0, start: $0.1) }
        #expect(SetListParser.parse(chapters: chapters, description: "").map(\.start) == [0, 200, 400])
        #expect(SetListParser.parse(chapters: [.init(title: "Intro", start: 0), .init(title: "Part 1", start: 60), .init(title: "Part 2", start: 90)], description: "").isEmpty)
        #expect(SetListParser.parse(chapters: [], description: "My day\n10:00 Lunch - great\nBye").isEmpty)
    }

    @Test func readsHandlesAndBareNames() {
        let songs = SetListParser.parse(chapters: [], description: "1) 00:00 A - One (Dub Mix)@label\n2) 04:16 B - Two @other_label\n3) 07:03 C - Three")
        #expect(songs.map(\.title) == ["One (Dub Mix)", "Two", "Three"])
        #expect(songs.map(\.artist) == ["A", "B", "C"])
        let dotted = ["1).A - One@label", "2).B - Two", "3).C - Three"].enumerated().map { SetListParser.Chapter(title: $0.element, start: $0.offset * 200) }
        #expect(SetListParser.parse(chapters: dotted, description: "").map(\.artist) == ["A", "B", "C"])
        let bare = (0..<8).map { SetListParser.Chapter(title: "Song number \($0)", start: $0 * 200) }
        #expect(SetListParser.parse(chapters: bare, description: "", isMusic: true).count == 8)
        #expect(SetListParser.parse(chapters: bare, description: "").isEmpty)
    }

    @Test func aShortVideoIsNotASet() throws {
        func preview(_ seconds: Int) throws -> MediaPreview {
            let object: [String: Any] = ["title": "X", "duration": seconds, "description": "0:00 A - One\n1:00 B - Two\n2:00 C - Three"]
            return try PreviewParser.parse(JSONSerialization.data(withJSONObject: object))
        }
        #expect(try preview(240).songs.isEmpty)
        #expect(try preview(3_600).songs.count == 3)
    }

    @Test func picksTheSongAndNotACover() {
        func entry(_ id: String, _ title: String, _ seconds: Int, _ channel: String = "") -> PlaylistEntry {
            PlaylistEntry(id: id, title: title, url: URL(string: "https://youtu.be/\(id)")!, durationSeconds: seconds, channel: channel)
        }
        let song = SetSong(id: 0, start: 0, artist: "Nova Lane", title: "Midnight Drive")
        let results = [entry("a", "Nova Lane - Midnight Drive karaoke", 200), entry("b", "Nova Lane live at the lake: Midnight Drive", 3_600),
                       entry("c", "Midnight Drive", 210, "Nova Lane - Topic"), entry("d", "Midnight Train", 200, "Nova Lane")]
        #expect(SongMatcher.best(for: song, in: results)?.id == "c")
        #expect(SongMatcher.best(for: SetSong(id: 2, start: 0, artist: "Midnight Drive", title: "Nova Lane"), in: results)?.id == "c")
        #expect(SongMatcher.best(for: song, in: [entry("d", "Something else", 200)]) == nil)
        #expect(SongMatcher.best(for: SetSong(id: 1, start: 0, artist: "ID", title: "ID"), in: results) == nil)
    }
}

@Suite("Lows, mids and highs") struct BandTests {
    /// The strength of each band for a steady tone.
    private func bands(of hertz: Double, rate: Double = 22_050) -> SIMD3<Double> {
        var splitter = BandSplitter(rate: rate), power = [SIMD3<Double>](repeating: .zero, count: 1)
        splitter.add((0..<Int(rate)).map { Float(sin(2 * .pi * hertz * Double($0) / rate)) }, to: &power) { _ in 0 }
        return power[0]
    }

    @Test func eachToneLandsInItsBand() {
        for rate in [22_050.0, 24_000] {
            let kick = bands(of: 60, rate: rate), voice = bands(of: 800, rate: rate), hat = bands(of: 8_000, rate: rate)
            #expect(kick.x > 20 * max(kick.y, kick.z), "\(kick)")
            #expect(voice.y > 20 * max(voice.x, voice.z), "\(voice)")
            #expect(hat.z > 20 * max(hat.x, hat.y), "\(hat)")
        }
    }

    @Test func piecesGiveTheSameAsTheWhole() {
        let sound = (0..<20_000).map { Float(sin(Double($0) * 0.02) + sin(Double($0) * 1.9) * 0.3) }
        var whole = BandSplitter(rate: 22_050), parts = whole
        var a = [SIMD3<Double>](repeating: .zero, count: 1), b = a
        whole.add(sound, to: &a) { _ in 0 }
        parts.add(Array(sound[..<7_001]), to: &b) { _ in 0 }
        parts.add(Array(sound[7_001...]), to: &b) { _ in 0 }
        #expect(abs(a[0].x - b[0].x) < 1e-6 && abs(a[0].z - b[0].z) < 1e-6)
    }
}

@Suite("Songs you already have") struct OwnedCopyTests {
    private func crate() -> OwnedSongs {
        var owned = OwnedSongs()
        owned.add(artist: "Lane 8, Kasablanca", title: "Run", seconds: 230, track: UUID(), place: "Melodic")
        owned.add(artist: "Fred again..", title: "i saw you", seconds: 221, track: UUID(), place: "House")
        owned.add(artist: "This Never Happened", title: "Rinzen - Burnin' feat. Shallou", seconds: 341, place: "Melodic")
        owned.add(artist: "Nova", title: "Drive (Extended Mix)", seconds: 380, place: "House")
        return owned
    }

    @Test func namesTheFolder() {
        #expect(crate().copy(link: "x", artist: "Lane 8, Kasablanca", title: "Run", seconds: 231)?.place == "Melodic")
    }

    @Test(arguments: ["Lane 8 - Run (feat. Kasablanca)", "Lane 8 & Kasablanca - Run [Official Audio]", "Lane 8 - Run ft. Kasablanca", "Lane 8 - Run [Night Records]"])
    func knowsOtherSpellings(title: String) {
        #expect(crate().copy(link: "x", title: title, seconds: 231)?.isSame == true)
    }

    @Test func tellsVersionsApart() {
        let owned = crate()
        for (artist, title, seconds) in [("Fred again.., Brian Eno", "I Saw You", 266), ("Lane 8, Kasablanca", "Run - Extended Mix", 341),
                                         ("Rinzen", "Burnin' (feat. Shallou) [Tim Engelhardt Remix]", 316), ("Nova", "Drive", 200)] {
            #expect(owned.copy(link: "x", artist: artist, title: title, seconds: seconds)?.isSame == false, "\(title)")
        }
        // The same length is not enough when the version has another name.
        #expect(owned.copy(link: "x", artist: "Lane 8", title: "Run (Marsh Remix)", seconds: 230)?.isSame == false)
    }

    @Test func leavesOtherSongsAlone() {
        #expect(crate().copy(link: "x", artist: "Foo Fighters", title: "Run", seconds: 323) == nil)
        var mixes = OwnedSongs()
        mixes.add(artist: "Label", title: "Dirty South - Glacier [Extended Mix]", seconds: 453)
        #expect(mixes.copy(link: "x", artist: "Label", title: "Dirty South - Ravel [Extended Mix]", seconds: 453) == nil)
        // One label, two artists.
        #expect(crate().copy(link: "x", artist: "This Never Happened", title: "Yotto - Burnin'", seconds: 341) == nil)
        #expect(crate().copy(link: "x", artist: "Lane 8", title: "Running", seconds: 230) == nil)
        #expect(crate().copy(link: "x", title: "Run", seconds: nil) == nil)
    }
}
