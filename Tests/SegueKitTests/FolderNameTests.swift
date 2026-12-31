import Testing
@testable import SegueKit

@Suite("The name of a new folder") struct FolderNameTests {
    let here = ["House", "Melodic & Progressive", "Poli\u{C7}a"]

    @Test func aNewNameLosesTheSpacesAroundIt() {
        #expect(FolderName.check("  Afro House ", among: here) == .new("Afro House"))
        #expect(FolderName.check("#DJ 2026 (new)", among: here) == .new("#DJ 2026 (new)"))
        #expect(FolderName.check(" \n", among: here) == .empty)
    }

    @Test func aNameThatIsThereAlreadyIsFoundHoweverItIsTyped() {
        #expect(FolderName.check("house ", among: here) == .taken("House"))
        #expect(FolderName.check("poli\u{43}\u{327}A", among: here) == .taken("Poli\u{C7}a"))
        #expect(FolderName.check("Hous", among: here) == .new("Hous"))
    }

    @Test func namesADiskOrFinderCannotShowAreRefused() {
        for name in ["Hip-Hop/R&B", "12:30", ".hidden", "..", "One\nTwo", String(repeating: "é", count: 200)] {
            guard case .refused(let why) = FolderName.check(name, among: here) else { Issue.record("\(name) was allowed"); continue }
            #expect(why.hasSuffix("."))
        }
        #expect(FolderName.check(String(repeating: "e", count: 255), among: here) == .new(String(repeating: "e", count: 255)))
    }

    @Test func typingMakesTheListShorter() {
        #expect(FolderName.matching("", in: here) == here)
        #expect(FolderName.matching("prog mel", in: here) == ["Melodic & Progressive"])
        #expect(FolderName.matching("polica", in: here) == ["Poli\u{C7}a"])
        #expect(FolderName.matching("techno", in: here).isEmpty)
    }

    @Test func tickingClearsAnOldUntick() {
        var folder = WatchedFolder(root: "/Music", skipped: ["practice", "Stems"])
        #expect(!folder.isTicked("Practice") && folder.isTicked("House"))
        folder.tick("Practice")
        #expect(folder.skipped == ["Stems"])
    }
}
