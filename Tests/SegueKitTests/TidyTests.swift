import Foundation
import Testing
@testable import SegueKit

@Suite("Name cleanup")
struct NameCleanerTests {
    @Test func stripsSourceJunkAndTrackNumbers() {
        let change = NameCleaner.suggestion(id: "a", artist: "", title: "01_Daft_Punk_-_One_More_Time_[FREE DL]_320kbps")
        #expect(change?.newArtist == "Daft Punk")
        #expect(change?.newTitle == "One More Time")
    }

    @Test func keepsVersionWords() {
        let change = NameCleaner.suggestion(id: "a", artist: "", title: "Bicep - Glue (Extended Mix) [Promo]")
        #expect(change?.newTitle == "Glue (Extended Mix)")
    }

    @Test func splitsOnlyWhenThereIsNoArtist() {
        // A real artist tag wins: the dash inside the title is part of it.
        let change = NameCleaner.suggestion(id: "a", artist: "Four Tet", title: "Baby - Remix_")
        #expect(change?.newArtist == "Four Tet")
        #expect(change?.newTitle == "Baby - Remix")
    }

    @Test func dropsTheArtistRepeatedInTheTitle() {
        let change = NameCleaner.suggestion(id: "a", artist: "Floating Points", title: "Floating Points - Silhouettes")
        #expect(change?.newTitle == "Silhouettes")
    }

    @Test func cleanNamesGiveNoChange() {
        #expect(NameCleaner.suggestion(id: "a", artist: "Bicep", title: "Glue") == nil)
        #expect(NameCleaner.suggestion(id: "a", artist: "", title: "Untitled") == nil)
    }

    @Test func websiteAndEmptyBracketsGo() {
        #expect(NameCleaner.clean("Track Name www.somesite.com ()") == "Track Name")
        #expect(NameCleaner.clean("A \u{2013} B") == "A - B")
    }

    @Test func aTitleThatIsOnlyJunkIsLeftAlone() {
        #expect(NameCleaner.suggestion(id: "a", artist: "", title: "[FREE DL]") == nil)
    }
}

@Suite("Duplicates")
struct CrateDuplicatesTests {
    private func track(_ id: String, _ artist: String, _ title: String, _ seconds: Int) -> CrateDuplicates.Candidate {
        .init(id: id, artist: artist, title: title, durationSeconds: seconds)
    }

    @Test func messyCopyMatchesTheCleanOne() {
        let groups = CrateDuplicates.groups(in: [
            track("1", "Daft Punk", "One More Time", 320),
            track("2", "", "02_Daft_Punk_-_One_More_Time_[FREE DL]", 321),
            track("3", "Bicep", "Glue", 270),
        ])
        #expect(groups == [["1", "2"]])
    }

    @Test func accentsAndCaseDoNotMatter() {
        let groups = CrateDuplicates.groups(in: [track("1", "Beyoncé", "Halo", 261), track("2", "BEYONCE", "halo!", 261)])
        #expect(groups == [["1", "2"]])
    }

    @Test func differentVersionsAreNotDuplicates() {
        let groups = CrateDuplicates.groups(in: [
            track("1", "Bicep", "Glue (Radio Edit)", 200),
            track("2", "Bicep", "Glue (Extended Mix)", 400),
        ])
        #expect(groups.isEmpty)
    }

    @Test func farApartLengthsAreNotDuplicates() {
        let groups = CrateDuplicates.groups(in: [track("1", "A", "Song", 200), track("2", "A", "Song", 260)])
        #expect(groups.isEmpty)
    }

    @Test func anUnknownLengthStillMatches() {
        let groups = CrateDuplicates.groups(in: [track("1", "A", "Song", 0), track("2", "A", "Song", 200)])
        #expect(groups == [["1", "2"]])
    }

    @Test func threeCopiesFormOneGroup() {
        let groups = CrateDuplicates.groups(in: [track("1", "A", "Song", 200), track("2", "A", "Song", 201), track("3", "A", "Song", 199)])
        #expect(groups == [["1", "2", "3"]])
    }
}

@Suite("Genre lookup")
struct GenreLookupTests {
    private func answer(_ recordings: String) -> Data { Data(#"{"recordings":[\#(recordings)]}"#.utf8) }

    private let strobe = #"""
    {"score":100,"title":"Strobe","artist-credit":[{"name":"deadmau5","artist":{"name":"deadmau5"}}],
     "tags":[{"count":1,"name":"electronic"},{"count":3,"name":"progressive house"},{"count":1,"name":"house"}]}
    """#

    @Test func picksTheMostUsedSpecificTag() {
        #expect(GenreLookup.genre(fromSearch: answer(strobe), artist: "deadmau5", title: "Strobe") == "Progressive House")
    }

    @Test func fallsBackToABroadTagWhenThatIsAllThereIs() {
        let broadOnly = #"{"score":100,"title":"Strobe","artist-credit":[{"name":"deadmau5"}],"tags":[{"count":2,"name":"electronic"}]}"#
        #expect(GenreLookup.genre(fromSearch: answer(broadOnly), artist: "deadmau5", title: "Strobe") == "Electronic")
    }

    @Test func aDifferentArtistLendsNothing() {
        #expect(GenreLookup.genre(fromSearch: answer(strobe), artist: "Someone Else", title: "Strobe") == nil)
    }

    @Test func aWeakScoreLendsNothing() {
        let weak = strobe.replacingOccurrences(of: "\"score\":100", with: "\"score\":60")
        #expect(GenreLookup.genre(fromSearch: answer(weak), artist: "deadmau5", title: "Strobe") == nil)
    }

    @Test func untaggedAndBrokenAnswersGiveNothing() {
        let bare = #"{"score":100,"title":"Strobe","artist-credit":[{"name":"deadmau5"}]}"#
        #expect(GenreLookup.genre(fromSearch: answer(bare), artist: "deadmau5", title: "Strobe") == nil)
        #expect(GenreLookup.genre(fromSearch: Data("not json".utf8), artist: "a", title: "b") == nil)
    }

    @Test func theSearchSendsOnlyArtistAndTitle() throws {
        let url = try #require(GenreLookup.searchURL(artist: "deadmau5", title: "Strobe \"live\""))
        let text = url.absoluteString
        #expect(text.hasPrefix("https://musicbrainz.org/ws/2/recording/"))
        #expect(text.contains("fmt=json"))
        #expect(GenreLookup.searchURL(artist: "", title: "Strobe") == nil)
    }
}

@Suite("Track numbers")
struct TrackNumberTests {
    @Test func numbersInTitlesStay() {
        #expect(NameCleaner.suggestion(id: "a", artist: "Jay-Z", title: "99 Problems") == nil)
        #expect(NameCleaner.suggestion(id: "a", artist: "Adele", title: "21 Guns") == nil)
        #expect(NameCleaner.suggestion(id: "a", artist: "", title: "2 Become 1") == nil)
    }

    @Test func markedNumbersGo() {
        #expect(NameCleaner.suggestion(id: "a", artist: "A", title: "07. Song")?.newTitle == "Song")
        #expect(NameCleaner.suggestion(id: "a", artist: "A", title: "12) Song")?.newTitle == "Song")
    }
}
