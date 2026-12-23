import Foundation
import Testing
@testable import SegueKit

@Suite("Practice studio") struct StudioTests {
    func track(_ id: String, _ bpm: Double?, _ key: String = "8A", _ length: Int = 300) -> SetItem {
        SetItem(id: id, title: id, key: CamelotKey(key), bpm: bpm, durationSeconds: length)
    }

    @Test func tempoBeatsKeyWhenFar() {
        let a = MixCandidate(id: "a", key: CamelotKey("8A"), bpm: 126)
        let b = MixCandidate(id: "b", key: CamelotKey("8A"), bpm: 140)
        let c = MixCandidate(id: "c", key: CamelotKey("9A"), bpm: 127)
        let d = MixCandidate(id: "d", key: CamelotKey("8A"), bpm: nil)
        let result = MixFinder.suggestions(for: a, in: [a,b,c,d])
        #expect(result.map(\.id) == ["c", "b", "d"])
        #expect(result.last?.score == nil)
    }

    @Test func unknownTempoNeverSmooth() {
        #expect(SetPlanner.join(from: track("a",126), to: track("b",nil)).level == .unknown)
        #expect(SetPlanner.join(from: track("a",nil), to: track("b",126)).level == .unknown)
    }

    @Test func pitchMovesBRelativeToB() throws {
        let value = try #require(Transition.pitch(126,128))
        #expect(abs(value + 1.5625) < 0.00001)
        #expect(Transition.pitch(120,0) == nil)
        #expect(Transition.seconds(beats: 16, bpm: 120) == 8)
    }

    @Test func coachingAdaptsToDifficulty() {
        let a = track("a", 126)
        #expect(Transition.plan(a,track("b",128),bars: 16).count == 4)
        #expect(Transition.plan(a,track("b",150),bars: 16).first?.contains("cut") == true)
        #expect(Transition.plan(a,track("b",nil),bars: 16).count == 1)
    }

    @Test func overlapUsesFourFourAndIsBounded() {
        let a = track("a",120)
        #expect(SetPlanner.playingTime([a,a,a], bars: 16) == 836)
        #expect(SetPlanner.playingTime([a,track("b",120,"8A",10)], bars: 16) == 305)
        #expect(SetPlanner.playingTime([], bars: 16) == 0)
    }

    @Test func generatorPreservesUniqueTracksAndRespectsStart() {
        let all = (120...130).map { track(String($0), Double($0)) } + [track("unknown", nil)]
        for flow in SetFlow.allCases {
            let set = SetPlanner.generate(all, minutes: 15, bars: 16, flow: flow)
            #expect(Set(set.map(\.id)).count == set.count)
            #expect(set.count == 3)
            #expect(set.first?.bpm == (flow == .rise ? 120 : flow == .fall ? 130 : 125))
            #expect(!set.contains { $0.id == "unknown" })
        }
    }

    @Test func exportChecksActualFile() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let track = SetItem(id: "a", title: "Track", path: url.path)
        #expect(SetPlanner.exportIssues([track]) == ["Track"])
        try Data([1]).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(SetPlanner.exportIssues([track]).isEmpty)
    }

    @Test func bulkLinksAreCanonicalAndUnique() {
        let links = MusicLinks.batch("https://youtu.be/abcdefg\nhttps://music.youtube.com/watch?v=abcdefg\nhello\nhttps://youtube.com/watch?v=hijklmn")
        #expect(links.compactMap(\.videoID) == ["abcdefg","hijklmn"])
    }

    @Test func readsStreamDetails() {
        let json = #"{"format":{"tags":{"tempo":"inf"}},"streams":[{"codec_name":"aac","bit_rate":"128000"}]}"#
        let info = TrackTags.parse(probeJSON: Data(json.utf8), path: "song.m4a")
        #expect(info.bpm == nil && info.codec == "AAC" && info.bitrate == 128)
    }
}

import SQLite3

extension StudioTests {
    @Test func recoveryCopyIsStableAndIncludesWAL() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("example.store")
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        #expect(sqlite3_open(file.path, &db) == SQLITE_OK)
        #expect(sqlite3_exec(db,"PRAGMA journal_mode=WAL; CREATE TABLE tracks(title TEXT); INSERT INTO tracks VALUES ('demo');", nil,nil,nil) == SQLITE_OK)
        try StoreBackup.beforeUpgrade(at: file)
        let backup = file.appendingPathExtension("before-studio")
        let initial = try Data(contentsOf: backup)
        #expect(initial.range(of: Data("demo".utf8)) != nil)
        #expect(sqlite3_exec(db,"DELETE FROM tracks;",nil,nil,nil) == SQLITE_OK)
        try StoreBackup.beforeUpgrade(at: file)
        #expect(try Data(contentsOf: backup) == initial)
    }
}
