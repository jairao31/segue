import Testing
@testable import SegueKit

struct MissingSongsTests {
    private let gone = ["/Users/me/#DJ/House/One.mp3", "/Volumes/USB/Two.mp3", "/Users/me/Music/Three.mp3"]

    @Test func deletedSongsCountWhileTheirPlaceIsThere() {
        #expect(MissingSongs.deleted(gone, mainFolder: "/Users/me/#DJ") { _ in true } == gone)
        #expect(MissingSongs.deleted(gone, mainFolder: nil) { _ in true } == gone)
        #expect(MissingSongs.deleted([], mainFolder: "/Users/me/#DJ") { _ in true }.isEmpty)
    }

    @Test func nothingCountsWhileTheMainFolderIsAway() {
        #expect(MissingSongs.deleted(gone, mainFolder: "/Users/me/#DJ") { $0 != "/Users/me/#DJ" }.isEmpty)
    }

    @Test func aDriveThatIsNotConnectedKeepsItsSongs() {
        #expect(MissingSongs.deleted(gone, mainFolder: "/Users/me/#DJ") { $0 != "/Volumes/USB" } == [gone[0], gone[2]])
    }

    @Test func drives() {
        #expect(MissingSongs.drive(of: "/Volumes/USB/House/One.mp3") == "/Volumes/USB")
        #expect(MissingSongs.drive(of: "/Users/me/One.mp3") == nil)
        #expect(MissingSongs.drive(of: "/Users/me/Volumes/USB/One.mp3") == nil)
    }
}
