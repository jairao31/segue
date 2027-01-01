import Foundation
@testable import SegueKit
import Testing

struct BeatDriftTests {
    private static let rate = 22_050.0
    private static let beat = 0.5
    private static let places = [CuePlace(kind: .start, time: 1), CuePlace(kind: .drop, time: 65), CuePlace(kind: .breakdown, time: 129), CuePlace(kind: .mixOut, time: 193)]

    /// A kick on every beat of 220 seconds. `late` says how far each one is from the steady beat.
    private static func song(_ late: (Double) -> Double) -> [Float] {
        var out = [Float](repeating: 0, count: Int(rate * 220)), noise = SystemRandom(seed: 7)
        for i in out.indices { out[i] = Float(noise.next()) * 0.002 }
        for n in 1..<436 {
            let time = Double(n) * beat, start = Int((time + BeatDrift.usual + late(time)) * rate)
            for i in 0..<Int(0.2 * rate) where start + i < out.count {
                let t = Double(i) / rate
                out[start + i] += Float(sin(2 * .pi * (55 * t + 2 * (1 - exp(-t * 40)))) * exp(-t * 14))
            }
        }
        return out
    }

    private struct SystemRandom {
        var seed: UInt64
        mutating func next() -> Double { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Double(seed >> 33) / Double(1 << 30) - 1 }
    }

    private static func settled(_ late: (Double) -> Double) -> [CuePlace] { BeatDrift.settle(places, in: song(late), rate: rate, beat: beat) }

    @Test func aSteadySongKeepsEveryCue() {
        #expect(Self.settled { _ in 0 } == Self.places)
        // A little beside the grid cannot be heard.
        #expect(Self.settled { _ in 0.012 } == Self.places)
    }

    @Test func anotherRhythmInOnePartMovesNothing() {
        #expect(Self.settled { (100..<140).contains($0) ? 0.06 : 0 } == Self.places)
        #expect(Self.settled { $0 > 110 ? 0.06 : 0 } == Self.places)
    }

    @Test func cuesFollowADrummerWhoSlowsDown() {
        let late: (Double) -> Double = { ($0 - 60) / 1_000 }
        for (before, after) in zip(Self.places, Self.settled(late)) {
            #expect(after.kind == before.kind)
            if abs(late(before.time)) > 0.03 { #expect(abs(after.time - before.time - late(before.time)) < 0.012, "\(before.kind) \(after.time - before.time)") }
            else { #expect(abs(after.time - before.time) < 0.03) }
        }
    }

    @Test func silenceAndShortSongsAreLeftAlone() {
        #expect(BeatDrift.settle(Self.places, in: [Float](repeating: 0, count: 22_050 * 220), rate: Self.rate, beat: Self.beat) == Self.places)
        #expect(BeatDrift.settle(Self.places, in: [Float](repeating: 0, count: 200), rate: Self.rate, beat: Self.beat) == Self.places)
        #expect(BeatDrift.settle([], in: [], rate: Self.rate, beat: Self.beat).isEmpty)
    }
}
