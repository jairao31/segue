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

    @Test func moreShelvesUseOtherSongs() {
        let songs = [SuggestionSeed(title: "a", artist: "Nova"), SuggestionSeed(title: "b", artist: "Nova"), SuggestionSeed(title: "c", artist: "Cassia")]
        #expect(SuggestionSeed.pick(from: [songs], leaving: ["Nova a"], count: 4).map(\.title) == ["b", "c"])
        #expect(SuggestionSeed.pick(from: [songs], leaving: Set(songs.map(\.query)), count: 4).isEmpty)
    }

    @Test func artistsWithTheMostSongsComeFirst() {
        #expect(MainArtists.most(in: ["Cassia", "Nova, Pier", "nova", "", "Various Artists", "Tala"], count: 2) == ["Nova", "Cassia"])
        #expect(MainArtists.isSame("NOVA", "Nova") && !MainArtists.isSame("Nova", "Nova Lane"))
    }

    @Test func onlyNewSinglesAreReleases() {
        func card(_ id: String, _ title: String, _ detail: String) -> String {
            #"{"musicTwoRowItemRenderer":{"title":{"runs":[{"text":"\#(title)"}]},"subtitle":{"runs":[{"text":"\#(detail)"}]},"navigationEndpoint":{"browseEndpoint":{"browseId":"\#(id)"}}}}"#
        }
        let page = json("[\([card("MPREb_1", "Old Hits", "2026"), card("MPREb_2", "Drive", "Single • 2026"), card("MPREb_3", "Glass", "EP • 2025"), card("MPREb_4", "First", "Single • 2019")].joined(separator: ","))]")
        #expect(MusicSearch.parseReleases(page, since: 2025).map(\.title) == ["Drive", "Glass"])
    }

    @Test func aSeedKnowsItsOwnSong() {
        let seed = SuggestionSeed(title: "Drive (Extended Mix)", artist: "Nova")
        #expect(seed.query == "Nova Drive (Extended Mix)")
        #expect(seed.matches(FoundSong(id: "1", title: "Drive")) && !seed.matches(FoundSong(id: "2", title: "Harbour")))
    }
}
