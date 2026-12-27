import Testing
@testable import SegueKit

@Suite struct FolderMovesTests {
    @Test func aFileFollowsTheClosestFolderThatMoved() {
        let moves = ["/m/#DJ": "/m/#Music", "/m/#DJ/House": "/m/#Music/Deep House"]
        #expect(FolderMoves.path("/m/#DJ/House/Late/One.mp3", after: moves) == "/m/#Music/Deep House/Late/One.mp3")
        #expect(FolderMoves.path("/m/#DJ/Melodic/Two.mp3", after: moves) == "/m/#Music/Melodic/Two.mp3")
        #expect(FolderMoves.path("/m/#DJ", after: moves) == "/m/#Music")
        // A folder whose name only starts the same.
        #expect(FolderMoves.path("/m/#DJ 2/House/One.mp3", after: moves) == nil)
        #expect(FolderMoves.path("/m/#DJ/One.mp3", after: [:]) == nil)
    }

    @Test func anUntickedFolderStaysUntickedUnderItsNewName() {
        let folder = WatchedFolder(root: "/m/#DJ", skipped: ["Practice", "Stems", ""], ignored: ["/m/#DJ/House/Out.mp3"])
        let new = FolderMoves.folder(folder, after: ["/m/#DJ/Practice": "/m/#DJ/Rehearsal", "/m/#DJ/House": "/m/#DJ/Deep House"])
        #expect(new == WatchedFolder(root: "/m/#DJ", skipped: ["Rehearsal", "Stems", ""], ignored: ["/m/#DJ/Deep House/Out.mp3"]))
        // The main folder and a folder in it, both renamed.
        let both = FolderMoves.folder(folder, after: ["/m/#DJ": "/m/#Music", "/m/#DJ/Practice": "/m/#Music/Rehearsal"])
        #expect(both.root == "/m/#Music" && both.skipped == ["Rehearsal", "Stems", ""] && both.ignored == ["/m/#Music/House/Out.mp3"])
        // Out of the main folder.
        #expect(FolderMoves.folder(folder, after: ["/m/#DJ/Practice": "/m/Else/Practice"]).skipped == folder.skipped)
    }

    @Test func foldersInUseGoUpToTheMainFolder() {
        #expect(FolderMoves.folders(of: ["/m/#DJ/House/Late/One.mp3", "/x/y/Two.mp3"], root: "/m/#DJ") == ["/m/#DJ/House/Late", "/m/#DJ/House", "/m/#DJ", "/x/y"])
    }

    @Test func theMainFolderIsFoundUnderItsNewName() {
        let songs = (0..<100).map { "/m/Old/House/\($0).mp3" }
        var disk = Set(songs.map { $0.replacing("/m/Old/", with: "/m/New/") })
        func find() -> String? { FolderMoves.mainFolder("/m/Old", songs: songs, candidates: { ["/m/Old", "/m/Other", "/m/New"] }) { disk.contains($0) } }
        #expect(find() == "/m/New")
        // One download made the old folder again.
        disk.insert(songs[0])
        #expect(find() == "/m/New")
        // Most songs are where they were: some were deleted, nothing moved.
        disk.formUnion(songs.prefix(70))
        #expect(find() == nil)
        // Gone, and nowhere else.
        disk = []
        #expect(find() == nil)
    }
}
