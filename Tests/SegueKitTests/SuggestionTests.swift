import Foundation
import Testing
@testable import SegueKit

@Suite("Suggestions") struct SuggestionTests {
    private func json(_ text: String) -> Data { Data(text.utf8) }

    @Test func aRadioIsReadWithoutItsOwnSong() {
        func row(_ id: String, _ title: String, _ line: String) -> String {
            let runs = line.split(separator: "|").map { #"{"text":"\#($0)"}"# }.joined(separator: ",")
            return #"{"playlistPanelVideoRenderer":{"videoId":"\#(id)","title":{"runs":[{"text":"\#(title)"}]},"longBylineText":{"runs":[\#(runs)]},"lengthText":{"runs":[{"text":"3:24"}]}}}"#
        }
        let data = json("[\(row("abcdefghij0", "Seed", "Nova")),\(row("abcdefghij1", "Drive", "Nova| & |Pier| • |Glass| • |2021")),\(row("abcdefghij2", "Clip", "Pier| • |210M views| • |1M likes"))]")
        let songs = MusicSearch.parseRadio(data, from: "abcdefghij0")
        #expect(songs == [FoundSong(id: "abcdefghij1", title: "Drive", artist: "Nova, Pier", album: "Glass", seconds: 204),
                          FoundSong(id: "abcdefghij2", title: "Clip", artist: "Pier", seconds: 204)])
    }

    @Test func aMixTakesTurnsAndRepeatsNothing() {
        func songs(_ ids: String...) -> [FoundSong] { ids.map { FoundSong(id: $0, title: $0) } }
        let mixed = SuggestionMix.mix([songs("a", "b", "c"), songs("x", "a", "y")], leaving: ["c"], limit: 4)
        #expect(mixed.map(\.id) == ["a", "x", "b", "y"])
        #expect(SuggestionMix.mix([], limit: 5).isEmpty)
    }

    @Test func seedsTakeTurnsWithOneSongPerArtist() {
        func seed(_ title: String, _ artist: String) -> SuggestionSeed { SuggestionSeed(title: title, artist: artist) }
        let picked = SuggestionSeed.pick(from: [[seed("a", "Nova, Pier"), seed("b", "nova")], [seed("c", "Cassia"), seed("d", "Tala")]], count: 4)
        #expect(picked.map(\.title) == ["a", "c", "d"])
        #expect(SuggestionSeed.pick(from: [[], []], count: 3).isEmpty)
    }

    @Test func aSeedKnowsItsOwnSong() {
        let seed = SuggestionSeed(title: "Drive (Extended Mix)", artist: "Nova")
        #expect(seed.query == "Nova Drive (Extended Mix)")
        #expect(seed.matches(FoundSong(id: "1", title: "Drive")) && !seed.matches(FoundSong(id: "2", title: "Harbour")))
    }
}
