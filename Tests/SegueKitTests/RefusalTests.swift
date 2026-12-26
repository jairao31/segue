import Testing
@testable import SegueKit

@Suite("Refusal") struct RefusalTests {
    @Test func onlyARefusedAddressIsTriedAgain() {
        #expect(Refusal.isRefused("ERROR: unable to download video data: HTTP Error 403: Forbidden"))
        #expect(!Refusal.isRefused("ERROR: [youtube] abc: Private video") && !Refusal.isRefused("HTTP Error 429: Too Many Requests"))
        #expect(FailureMessage.from("HTTP Error 403: Forbidden") == "YouTube refused this download. Try again in a few minutes.")
    }

    @Test func theLastTriesTakeTheStreamInParts() {
        #expect((0...Refusal.retries).map(Refusal.usesParts) == [false, false, false, false, true, true])
        func source(_ parts: Bool, _ format: AudioFormat) -> String? {
            let all = DownloadOptions(audioFormat: format).arguments(saveFolder: "/a", tempFolder: "/b", ffmpegDirectory: nil, prefersParts: parts)
            return all.firstIndex(of: "-f").map { all[$0 + 1] }
        }
        #expect(source(false, .mp3High) == "ba/b" && source(true, .mp3High) == "ba[protocol^=m3u8]/ba/b")
        #expect(source(true, .m4a) == "ba[protocol^=m3u8]/ba[ext=m4a]/ba/b")
    }
}
