import Foundation
import Testing
@testable import SegueKit

struct SmallWaveTests {
    let rate = 22_050.0

    /// A tone that is quiet in the first half and loud in the second.
    private func tone(_ hertz: Double) -> [Float] {
        (0..<Int(rate * 24)).map { Float(sin(2 * .pi * hertz * Double($0) / rate)) * ($0 < Int(rate * 12) ? 0.2 : 0.8) }
    }

    @Test func theLoudHalfIsHigherAndItsBandStandsOut() throws {
        for (hertz, band) in [(60.0, 0), (800, 1), (6_000, 2)] {
            let wave = try #require(SmallWave.make(tone(hertz), rate: rate))
            #expect(wave.count == SmallWave.parts * 3)
            let quiet = SmallWave.bands(wave, from: 0.1, to: 0.4), loud = SmallWave.bands(wave, from: 0.6, to: 0.9)
            #expect(loud[band] > 0.9 && quiet[band] < 0.3 && quiet[band] > 0)
            #expect(loud[band] == loud.max())
        }
    }

    @Test func silenceAndOddDataDoNoHarm() {
        #expect(SmallWave.make([], rate: rate) == nil)
        #expect(SmallWave.make([Float](repeating: 0, count: 50_000), rate: rate) == nil)
        #expect(SmallWave.bands(Data([1, 2]), from: 0, to: 1) == .zero)
        let wave = SmallWave.make(tone(60), rate: rate) ?? Data()
        #expect(SmallWave.bands(wave, from: 1, to: 1.4)[0] > 0.5)
    }
}
