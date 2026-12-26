import Testing
@testable import SegueKit

@Suite("Folder list") struct FolderListTests {
    @Test func theNewestFolderComesFirstAndOnce() {
        #expect(FolderList.adding("/m/House/", to: ["/m/Techno", "/m/House"]) == ["/m/House", "/m/Techno"])
        #expect(FolderList.adding("/m/a", to: ["/m/b", "/m/c"], limit: 2) == ["/m/a", "/m/b"])
    }

    @Test func foldersWithTheSameNameAreToldApart() {
        let all = ["/m/Old/House", "/m/New/House", "/m/House/", "/m/Techno"]
        #expect(FolderList.title(of: "/m/Old/House", among: all) == "House (Old)")
        #expect(FolderList.title(of: "/m/Techno", among: all) == "Techno")
        #expect(FolderList.title(of: "/m/Techno/", among: ["/m/Techno"]) == "Techno")
    }
}
