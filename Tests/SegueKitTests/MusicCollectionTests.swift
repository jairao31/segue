import Foundation
import Testing
@testable import SegueKit

@Suite("Music collections") struct MusicCollectionTests {
    private func json(_ text: String) -> Data { Data(text.utf8) }
    private func column(_ text: String) -> String { #"{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"\#(text)"}]}}}"# }

    @Test func albumsArtistsAndPlaylistsAreRead() {
        func row(_ id: String, _ title: String, _ detail: String) -> String {
            #"{"musicResponsiveListItemRenderer":{"navigationEndpoint":{"browseEndpoint":{"browseId":"\#(id)"}},"flexColumns":[\#(column(title)),\#(column(detail))],"thumbnail":{"musicThumbnailRenderer":{"thumbnail":{"thumbnails":[{"url":"https://a/1"},{"url":"https://a/2"}]}}}}}"#
        }
        let found = MusicSearch.parseCollections(json("[\(row("MPREb_1", "Glass", "Album • Nova • 2026")),\(row("UC1", "Nova", "Artist")),\(row("VLPL1", "House", "Popular")),\(row("UC1", "Nova", "Artist")),\(row("bad id", "X", ""))]"))
        #expect(found.map(\.kind) == [.album, .artist, .playlist] && found.first?.cover == URL(string: "https://a/2") && found.first?.detail == "Album • Nova • 2026")
        #expect(found.last?.link.absoluteString == "https://music.youtube.com/playlist?list=PL1")
    }

    @Test func anAlbumsSongsTakeWhatItsPageSaysOnce() {
        let data = json(#"""
        [{"musicResponsiveListItemRenderer":{"playlistItemData":{"videoId":"abcdefghij1"},"flexColumns":[\#(column("Drive")),{"musicResponsiveListItemFlexColumnRenderer":{}}],"fixedColumns":[{"musicResponsiveListItemFixedColumnRenderer":{"text":{"runs":[{"text":"4:11"}]}}}]}}]
        """#)
        let album = FoundCollection(id: "MPREb_1", title: "Glass", detail: "Album • Nova & Pier • 2026", cover: URL(string: "https://a/2"))
        #expect(MusicSearch.parseSongs(data, of: album) == [FoundSong(id: "abcdefghij1", title: "Drive", artist: "Nova, Pier", album: "Glass", seconds: 251, cover: URL(string: "https://a/2"))])
    }

    @Test func theRestOfTheListIsNotTheRestOfThePage() {
        let list = #"{"contents":{"musicShelfRenderer":{"contents":[],"continuations":[{"nextContinuationData":{"continuation":"a+b"}}]}}}"#
        let other = #"{"contents":{"sectionListRenderer":{"continuations":[{"nextContinuationData":{"continuation":"x"}}]}}}"#
        let more = MusicSearch.more(in: json(list), from: .search)
        #expect(more == MoreResults(token: "a+b", place: .search) && MusicSearch.more(in: json(other), from: .search) == nil)
        #expect(more.map { MusicSearch.request(for: $0).url?.absoluteString.contains("search?prettyPrint=false&ctoken=a%2Bb&continuation=a%2Bb") } == true)
        let next = #"{"onResponseReceivedActions":[{"appendContinuationItemsAction":{"continuationItems":[{"continuationItemRenderer":{"continuationEndpoint":{"continuationCommand":{"token":"n"}}}}]}}]}"#
        #expect(MusicSearch.more(in: json(next), from: .browse) == MoreResults(token: "n", place: .browse))
    }

    @Test func anArtistsPageHasAlbumsAndAllSongs() {
        let page = #"""
        {"a":{"musicShelfRenderer":{"title":{"runs":[{"text":"Top songs","navigationEndpoint":{"browseEndpoint":{"browseId":"VLOLAK1"}}}]},"contents":[]}},
        "b":[{"musicTwoRowItemRenderer":{"title":{"runs":[{"text":"Glass"}]},"subtitle":{"runs":[{"text":"2026"}]},"navigationEndpoint":{"browseEndpoint":{"browseId":"MPREb_1"}}}},
        {"musicTwoRowItemRenderer":{"title":{"runs":[{"text":"Other Artist"}]},"navigationEndpoint":{"browseEndpoint":{"browseId":"UC2"}}}}]}
        """#
        let artist = MusicSearch.parseArtist(json(page))
        #expect(artist.allSongs == "VLOLAK1" && artist.albums == [FoundCollection(id: "MPREb_1", title: "Glass", detail: "2026")])
    }

    @Test func aVideosViewsAreNotAnAlbum() {
        let data = json(#"[{"musicResponsiveListItemRenderer":{"playlistItemData":{"videoId":"abcdefghij1"},"flexColumns":[\#(column("Live")),{"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Nova"},{"text":" • "},{"text":"34M views"},{"text":" • "},{"text":"1:42:08"}]}}}]}}]"#)
        #expect(MusicSearch.parse(data) == [FoundSong(id: "abcdefghij1", title: "Live", artist: "Nova", seconds: 6_128)])
    }
}
