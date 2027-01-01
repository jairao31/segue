import Foundation
import Testing
@testable import SegueKit

struct RekordboxTests {
    static let xml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <DJ_PLAYLISTS Version="1.0.0"><PRODUCT Name="rekordbox" Version="7.3.0" Company="AlphaTheta"/><COLLECTION Entries="3">
    <TRACK TrackID="7" Name="One &amp; Only" Artist="A" Rating="204" PlayCount="9" Comments="mine" Location="file://localhost/Music/#DJ/House/One%20%26%20Only.mp3">
      <TEMPO Inizio="0.100" Bpm="120.00" Metro="4/4" Battito="1"/>
      <POSITION_MARK Name="1.1Bars" Type="0" Start="0.100" Num="0" Red="255" Green="55" Blue="111"/>
      <POSITION_MARK Name="My drop" Type="0" Start="60.100" Num="2" Red="1" Green="2" Blue="3"/>
      <POSITION_MARK Name="Loop" Type="4" Start="80.100" End="84.100" Num="7"/>
      <POSITION_MARK Name="" Type="0" Start="5.000" Num="-1"/>
    </TRACK>
    <TRACK TrackID="8" Name="Two" Location="file://localhost/Old/Two.mp3"/>
    <TRACK TrackID="9" Name="Live" Location="file://localhost/Music/Live.mp3"><TEMPO Inizio="0.1" Bpm="90" Metro="4/4" Battito="1"/><TEMPO Inizio="9" Bpm="91" Metro="4/4" Battito="1"/></TRACK>
    </COLLECTION><PLAYLISTS/></DJ_PLAYLISTS>
    """
    let library = try! RekordboxLibrary(data: Data(xml.utf8))

    private func song(_ path: String, _ cues: [HotCue]) -> RekordboxSong { RekordboxSong(path: path, title: "T <&\"\u{1} é", artist: "A", seconds: 200, cues: cues) }

    private func make(_ songs: [RekordboxSong], playlist: String, library: RekordboxLibrary?) -> Data {
        RekordboxFile.make(songs, playlists: [RekordboxPlaylist(playlist, songs)], library: library)
    }

    private func tracks(_ data: Data) throws -> [XMLElement] {
        try #require(XMLDocument(data: data).rootElement()?.elements(forName: "COLLECTION").first).elements(forName: "TRACK")
    }
    private func text(_ element: XMLElement?, _ name: String) -> String? { element?.attribute(forName: name)?.stringValue }
    private func marks(_ track: XMLElement) -> [String: XMLElement] {
        Dictionary(track.elements(forName: "POSITION_MARK").map { (text($0, "Num") ?? "", $0) }, uniquingKeysWith: { a, _ in a })
    }

    @Test func locationsAreSpelledLikeRekordbox() {
        let path = "/Users/me/#DJ/Hindi/RAUL - UDI (MIX) ｜ R [x] 'a' & 100%.mp3"
        let location = RekordboxLibrary.location(of: path)
        #expect(location == "file://localhost/Users/me/#DJ/Hindi/RAUL%20-%20UDI%20(MIX)%20%ef%bd%9c%20R%20%5bx%5d%20%27a%27%20%26%20100%25.mp3")
        #expect(RekordboxLibrary.path(of: location) == path)
        #expect(RekordboxLibrary.location(of: "/e\u{301}") == RekordboxLibrary.location(of: "/\u{e9}"))
        #expect(RekordboxLibrary.path(of: "https://example.com") == nil)
    }

    @Test func aSongIsKnownMovedOrNew() {
        #expect(library.count == 3)
        #expect(library.match("/Music/#DJ/house/One & Only.mp3") { _ in true } == .known)
        #expect(library.match("/Music/Two.mp3") { _ in false } == .moved(from: "/old/two.mp3"))
        #expect(library.match("/Music/Two.mp3") { _ in true } == .new, "a second file with the same name")
        #expect(library.match("/Music/Three.mp3") { _ in false } == .new)
    }

    @Test func whatRekordboxHasStays() throws {
        let cues = [HotCue(pad: 0, time: 0.6, name: "Start", isMine: false), HotCue(pad: 2, time: 30, name: "Drop", isMine: false), HotCue(pad: 3, time: 44.09, name: "Breakdown", isMine: false)]
        let track = try #require(tracks(make([song("/Music/#DJ/House/One & Only.mp3", cues)], playlist: "Segue", library: library)).first)
        #expect(text(track, "TrackID") == "7" && text(track, "Rating") == "204" && text(track, "PlayCount") == "9" && text(track, "Comments") == "mine")
        #expect(track.elements(forName: "TEMPO").count == 1)
        let found = marks(track)
        #expect(text(found["0"], "Name") == "Start", "rekordbox sets 1.1Bars by itself")
        #expect(text(found["2"], "Name") == "My drop", "a suggestion never replaces a cue from rekordbox")
        #expect(text(found["3"], "Start") == "44.100", "a cue beside a beat goes on it")
        #expect(text(found["7"], "End") == "84.100" && text(found["-1"], "Start") == "5.000")
        #expect(track.elements(forName: "POSITION_MARK").count == 5)
    }

    @Test func aCueOfThePersonReplacesTheOneInRekordbox() throws {
        let cue = HotCue(pad: 2, time: 30.25, name: "Mine", isMine: true)
        let track = try #require(tracks(make([song("/Music/#DJ/House/One & Only.mp3", [cue])], playlist: "Segue", library: library)).first)
        #expect(text(marks(track)["2"], "Name") == "Mine" && text(marks(track)["2"], "Start") == "30.250", "between two beats it stays there")
        // The library itself is not changed by making a file.
        let again = try #require(tracks(make([song("/Music/#DJ/House/One & Only.mp3", [])], playlist: "Segue", library: library)).first)
        #expect(text(marks(again)["2"], "Name") == "My drop")
    }

    @Test func aNewSongAndThePlaylist() throws {
        let data = make([song("/Music/#DJ/House/One & Only.mp3", []), song("/Music/New.m4a", [HotCue(pad: 1, time: 3, name: "B", isMine: true)]), song("/Music/New 2.mp3", [])], playlist: "Segue", library: library)
        let all = try tracks(data)
        #expect(all.count == 3 && Set(all.compactMap { text($0, "TrackID") }).count == 3)
        #expect(text(all[1], "Name") == "T <&\" é" && text(all[1], "Kind") == "M4A File")
        let list = try XMLDocument(data: data).nodes(forXPath: "//PLAYLISTS/NODE/NODE[@Name='Segue']/TRACK/@Key").compactMap(\.stringValue)
        #expect(list == all.compactMap { text($0, "TrackID") })
        #expect(try RekordboxLibrary(data: data).count == 3)
        #expect(try RekordboxLibrary(data: make([], playlist: "Segue", library: nil)).count == 0)
    }

    @Test func aGridGivesTheNearestBar() {
        let grid = library.grid(of: "/Music/#DJ/House/One & Only.mp3")
        #expect(grid == RekordboxGrid(first: 0.1, bpm: 120))
        #expect(abs((grid?.nearest(45.2, beats: 4) ?? 0) - 46.1) < 0.001 || abs((grid?.nearest(45.2, beats: 4) ?? 0) - 44.1) < 0.001)
        #expect(grid?.nearest(0, beats: 1) == 0.1)
        #expect(library.grid(of: "/Music/Live.mp3") == nil, "its tempo changes")
        #expect(library.grid(of: "/Nowhere.mp3") == nil)
    }

    @Test func aMovedSongKeepsWhatRekordboxHas() throws {
        var moved = song("/Music/New Place/One & Only.mp3", [HotCue(pad: 1, time: 20.9, name: "Build-up", isMine: false)])
        moved.oldPath = "/music/#dj/house/one & only.mp3"
        let track = try #require(tracks(make([moved], playlist: "Segue", library: library)).first)
        #expect(text(track, "Location") == "file://localhost/Music/New%20Place/One%20%26%20Only.mp3" && text(track, "Rating") == "204")
        #expect(text(marks(track)["1"], "Start") == "20.100", "a suggestion goes on a bar of rekordbox")
        #expect(text(marks(track)["2"], "Name") == "My drop")
    }

    @Test func eachFolderIsAPlaylist() throws {
        let songs = ["/M/House/a.mp3", "/M/Hindi/b.mp3", "/M/House/c.mp3", "/M/d.mp3", "/Elsewhere/e.mp3"].map { song($0, []) }
        let places = ["/M/House/a.mp3": "House", "/M/House/c.mp3": "House", "/M/Hindi/b.mp3": "Hindi", "/M/d.mp3": ""]
        let lists = RekordboxPlaylist.perFolder(songs, folders: ["", "Empty", "Hindi", "House"], folder: places)
        #expect(lists.map(\.name) == ["Hindi", "House", "Other Songs"])
        #expect(lists.map(\.paths) == [["/M/Hindi/b.mp3"], ["/M/House/a.mp3", "/M/House/c.mp3"], ["/M/d.mp3", "/Elsewhere/e.mp3"]])
        #expect(RekordboxPlaylist.perFolder(songs, folders: [], folder: [:]).map(\.name) == ["Segue"])
        let same = RekordboxPlaylist.perFolder([song("/M/other songs/a.mp3", []), song("/M/b.mp3", [])], folders: ["other songs"], folder: ["/M/other songs/a.mp3": "other songs"])
        #expect(same.count == 1 && same[0].paths.count == 2, "rekordbox allows a name only once")

        // A song in two playlists is in the file once.
        let data = RekordboxFile.make(songs, playlists: lists + [RekordboxPlaylist("Two", [songs[0], songs[1]])], library: nil)
        let all = try tracks(data), document = try XMLDocument(data: data)
        #expect(all.count == 5)
        let nodes = try document.nodes(forXPath: "/DJ_PLAYLISTS/PLAYLISTS/NODE[@Name='ROOT' and @Count='4']/NODE").compactMap { $0 as? XMLElement }
        #expect(nodes.map { text($0, "Name") } == ["Hindi", "House", "Other Songs", "Two"] && nodes.map { text($0, "Entries") } == ["1", "2", "2", "2"])
        let house = nodes[1].elements(forName: "TRACK").map { text($0, "Key") }
        #expect(house == [text(all[0], "TrackID"), text(all[2], "TrackID")])
    }

    @Test func anotherFileIsRefused() {
        #expect(throws: (any Error).self) { try RekordboxLibrary(data: Data("<a/>".utf8)) }
        #expect(throws: (any Error).self) { try RekordboxLibrary(data: Data("no".utf8)) }
    }
}
