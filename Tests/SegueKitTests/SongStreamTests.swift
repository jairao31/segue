import Foundation
import Testing
@testable import SegueKit

@Suite("Song stream") struct SongStreamTests {
    @Test func theAddressAndLengthAreRead() {
        #expect(SongStream(output: "note\n251\thttps://a.example/x?y=1\n") == SongStream(url: URL(string: "https://a.example/x?y=1")!, seconds: 251))
        #expect(SongStream(output: "NA\thttps://a.example/x") == SongStream(url: URL(string: "https://a.example/x")!))
        #expect(SongStream(output: "") == nil && SongStream(output: "251\tNA") == nil)
    }
}
