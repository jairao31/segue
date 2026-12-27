import Foundation
import Testing
@testable import SegueKit

struct MusicSearchTests {
    @Test(arguments: [
        ("fred again delilah", "fred again delilah"), ("  rosalía   despechá ", "rosalía despechá"),
        ("will.i.am", "will.i.am"), ("AC/DC", "AC/DC"), ("AC/DC back in black", "AC/DC back in black"),
        ("https://youtu.be/aqz-KE-bpKQ", nil), ("youtu.be/aqz-KE-bpKQ", nil), ("www.youtube.com", nil), ("https://broken", nil), ("  ", nil),
    ] as [(String, String?)])
    func wordsAndLinksAreToldApart(text: String, query: String?) {
        #expect(MusicSearch.query(from: text) == query)
    }

    private func row(_ id: String, _ title: String, _ second: [String], extra: String = "") -> String {
        let runs = second.map { "{\"text\":\"\($0)\"}" }.joined(separator: ",")
        return """
        {"musicResponsiveListItemRenderer":{\(extra)"playlistItemData":{"videoId":"\(id)"},"flexColumns":[
        {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"\(title)"}]}}},
        {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[\(runs)]}}},
        {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"35M plays"}]}}}]}}
        """
    }

    @Test func songsAreReadInOrder() {
        let extra = #""badges":[{"musicInlineBadgeRenderer":{"icon":{"iconType":"MUSIC_EXPLICIT_BADGE"}}}],"thumbnail":{"musicThumbnailRenderer":{"thumbnail":{"thumbnails":[{"url":"https://a.example/60"},{"url":"https://a.example/120"}]}}},"#
        let json = "{\"contents\":{\"shelf\":[" + [
            row("Q6MhT4n9nKI", "Delilah", ["Fred again..", " & ", "Delilah Montagu", " • ", "Actual Life 3", " • ", "4:11"], extra: extra),
            row("KAx6pPl3D74", "Long One", ["Someone", " • ", "1:02:03"]),
            row("Q6MhT4n9nKI", "Delilah", ["Repeat"]),
            row("bad id", "No", ["x"]),
        ].joined(separator: ",") + "]}}"
        let songs = MusicSearch.parse(Data(json.utf8))
        #expect(songs.map(\.id) == ["Q6MhT4n9nKI", "KAx6pPl3D74"])
        #expect(songs[0] == FoundSong(id: "Q6MhT4n9nKI", title: "Delilah", artist: "Fred again.., Delilah Montagu", album: "Actual Life 3",
                                      seconds: 251, cover: URL(string: "https://a.example/120"), isExplicit: true))
        #expect(songs[1].artist == "Someone" && songs[1].album.isEmpty && songs[1].seconds == 3_723)
        #expect(songs[0].fullName == "Fred again.., Delilah Montagu - Delilah")
        #expect(MusicSearch.parse(Data("{}".utf8)).isEmpty && MusicSearch.parse(Data("oops".utf8)).isEmpty)
    }

    @Test func theRequestCarriesTheWords() throws {
        let request = MusicSearch.request(for: "a \"b\" & c")
        let data = try #require(request.httpBody)
        let body = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(request.httpMethod == "POST" && body["query"] as? String == "a \"b\" & c")
        #expect(MusicSearch.fallbackLink(for: "a & b + c") == "https://music.youtube.com/search?q=a%20%26%20b%20%2B%20c#songs")
    }

    @Test func aPastedLinkIsASongThatPlays() {
        let link = URL(string: "https://music.youtube.com/watch?v=3UGvU6F0hTk&drli=1")!
        let song = MusicSearch.song(link: link, title: "One And Only (Club Mix)", channel: "Reznik - Topic", seconds: 426, cover: nil)
        #expect(song?.id == "3UGvU6F0hTk" && song?.artist == "Reznik" && song?.fullName == "Reznik - One And Only (Club Mix)")
        // The title names the artist already.
        #expect(MusicSearch.song(link: link, title: "Rinzen - Burnin'", channel: "A Label", seconds: 341, cover: nil)?.fullName == "Rinzen - Burnin'")
        #expect(MusicSearch.song(link: URL(string: "https://www.youtube.com/playlist?list=PLabc123")!, title: "A list", channel: nil, seconds: nil, cover: nil) == nil)
    }

    @Test func aFoundSongLeadsToItsTrack() {
        let byLink = UUID(), byName = UUID()
        var owned = OwnedSongs()
        owned.add(link: "https://www.youtube.com/watch?v=abcdef1", track: byLink)
        owned.add(artist: "Nova", title: "Drive", seconds: 200, track: byName)
        #expect(owned.track(link: "https://www.youtube.com/watch?v=abcdef1", title: "Other", seconds: nil) == byLink)
        #expect(owned.track(link: "https://www.youtube.com/watch?v=abcdef2", title: "Nova - Drive", seconds: 201) == byName)
        #expect(owned.track(link: "https://www.youtube.com/watch?v=abcdef3", title: "Nova - Drive", seconds: 380) == nil)
        #expect(owned.track(link: "https://www.youtube.com/watch?v=abcdef4", title: "Drive", seconds: nil) == nil)
    }
}
