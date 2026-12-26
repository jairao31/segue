import Testing
@testable import SegueKit

struct BlendTests {
    private let blend = Blend(aLength: 300, bLength: 240, out: 240, into: 16, length: 32)

    @Test func bLandsWhereALetsGo() {
        #expect(blend.offset == 224)
        #expect(blend.total == 464)
        #expect(blend.position(.a, at: 240) == blend.position(.b, at: 16))
    }

    @Test func placesAndTimesAgree() {
        for time in [0.0, 60, 299] { #expect(abs(blend.time(.a, at: blend.position(.a, at: time))! - time) < 0.001) }
        #expect(blend.time(.b, at: 0.1) == nil)
        #expect(blend.time(.a, at: 0.9) == nil)
    }

    @Test func aClickPicksTheSongUnderIt() {
        #expect(blend.hit(position: 250 / 464, upper: true)?.side == .a)
        #expect(blend.hit(position: 250 / 464, upper: false)?.side == .b)
        // Where only one song plays, both halves play it.
        #expect(blend.hit(position: 0.1, upper: false)?.side == .a)
        #expect(blend.hit(position: 0.95, upper: true)?.side == .b)
    }

    @Test func theLevelHandsOver() {
        #expect(blend.level(.a, at: 0) == 1 && blend.level(.b, at: 0) == 0.25)
        #expect(blend.level(.a, at: 1) == 0.25 && blend.level(.b, at: 1) == 1)
        let middle = blend.position(.a, at: 256)
        #expect(abs(blend.level(.a, at: middle) - blend.level(.b, at: middle)) < 0.001)
    }

    @Test func shortAndUnknownSongsStillFit() {
        for odd in [Blend(aLength: 0, bLength: 0, out: nil, into: nil, length: 0),
                    Blend(aLength: 20, bLength: 300, out: 500, into: 400, length: 90),
                    Blend(aLength: 200, bLength: 10, out: 3, into: 8, length: 32)] {
            #expect(odd.offset >= 0 && odd.total >= 1 && odd.length > 0)
            #expect(odd.closeUp.lowerBound >= 0 && odd.closeUp.upperBound <= 1.0001)
        }
        #expect(Blend(aLength: 200, bLength: 200, out: nil, into: nil, length: 32).start == 168)
    }
}
