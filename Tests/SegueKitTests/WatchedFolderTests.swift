import Foundation
import Testing
@testable import SegueKit

@Suite("Watched folder")
struct WatchedFolderTests {
    let folder = WatchedFolder(root: "/Users/me/#DJ/", skipped: ["Stems"], ignored: ["/Users/me/#DJ/House/Removed.mp3"])

    @Test func aFileBelongsToTheFirstSubfolder() {
        #expect(folder.subfolder(of: "/Users/me/#DJ/House/2026/One.mp3") == "House")
        #expect(folder.subfolder(of: "/Users/me/#DJ/One.mp3") == "")
        #expect(folder.subfolder(of: "/Users/me/#DJ 2/House/One.mp3") == nil)
    }

    @Test func onlyNewFilesInChosenSubfoldersJoin() {
        let found = ["House/One.mp3", "House/Two.mp3", "House/Removed.mp3", "Stems/Kick.wav", "Added Later/Three.mp3", "Loose.mp3"].map { "/Users/me/#DJ/" + $0 }
        #expect(folder.newFiles(in: found, known: ["/Users/me/#DJ/House/One.mp3"]) == [found[1], found[4], found[5]])
        #expect(folder.skips("/Users/me/#DJ/Stems/Kick.wav") && !folder.skips("/Users/me/Music/Kick.wav"))
    }

    @Test func accentsMatchHoweverTheyAreStored() {
        #expect(folder.newFiles(in: ["/Users/me/#DJ/House/POLI\u{43}\u{327}A.mp3"], known: ["/Users/me/#DJ/House/POLI\u{C7}A.mp3"]).isEmpty)
    }

    @Test func aMovedFileIsRecognisedOnlyWhenThereIsOneOfIt() {
        #expect(WatchedFolder.moved(missing: ["/a/One.mp3"], new: ["/b/One.mp3", "/b/Two.mp3"]) == ["/b/One.mp3": "/a/One.mp3"])
        #expect(WatchedFolder.moved(missing: ["/a/One.mp3"], new: ["/b/One.mp3", "/c/One.mp3"]).isEmpty)
    }

    @Test func theMainFolderIsSuggestedFromTheCrate() {
        #expect(WatchedFolder.commonFolder(of: ["/Users/me/#DJ/House/One.mp3", "/Users/me/#DJ/Hindi/New/Two.mp3"], home: "/Users/me") == "/Users/me/#DJ")
        #expect(WatchedFolder.commonFolder(of: ["/Users/me/#DJ/One.mp3", "/Users/me/Music/Two.mp3"], home: "/Users/me") == nil)
        #expect(WatchedFolder.commonFolder(of: [], home: "/Users/me") == nil)
    }

    @Test func foldersToPickFrom() {
        #expect(folder.ticked(of: ["Trance 10", "Stems", "House", "Trance 9"], hasLooseSongs: false) == ["House", "Trance 9", "Trance 10"])
        #expect(folder.ticked(of: ["House"], hasLooseSongs: true) == ["", "House"])
        #expect(WatchedFolder(root: "/a", skipped: [""]).ticked(of: ["House"], hasLooseSongs: true) == ["House"])
    }
}
