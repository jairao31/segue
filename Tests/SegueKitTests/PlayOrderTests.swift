import Testing
@testable import SegueKit

struct PlayOrderTests {
    @Test func theSongBelowIsNext() {
        #expect(Array(PlayOrder.after(2, in: [1, 2, 3, 4])) == [3, 4])
    }

    @Test func theLastSongEndsTheList() {
        #expect(PlayOrder.after(4, in: [1, 2, 3, 4]).isEmpty)
        #expect(PlayOrder.after(4, in: [Int]()).isEmpty)
    }

    @Test func aSongThatLeftTheListStartsItFromTheTop() {
        #expect(Array(PlayOrder.after(9, in: [3, 1, 2])) == [3, 1, 2])
    }
}
