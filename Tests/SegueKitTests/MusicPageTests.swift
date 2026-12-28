import Foundation
import Testing
@testable import SegueKit

@Test func aKnownSongOpensItsPage() {
    #expect(MusicSearch.page(video: "abc_-123456", search: "ignored").absoluteString == "https://music.youtube.com/watch?v=abc_-123456")
}

@Test func anUnknownSongOpensASearch() {
    #expect(MusicSearch.page(video: nil, search: "Chris Lake + Friends & Co").absoluteString == "https://music.youtube.com/search?q=Chris%20Lake%20%2B%20Friends%20%26%20Co")
}
