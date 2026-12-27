import SegueKit
import SwiftUI

/// What a moving wave needs to look like the song you hear: bars that stand on the beats, and a push on each kick for the ring around the wheel.
nonisolated extension Envelope {
    /// The bars of a moving wave: where the first one stands in the song, and the seconds between two.
    /// They stand on the beats and between them, so a kick is always one tall bar.
    var steps: (start: Double, length: Double) {
        guard let structure, let beat = structure.phrases.first, structure.beat > 0 else { return (0, 0.24) }
        var length = structure.beat
        while length > 0.3 { length /= 2 }
        return ((beat + beatShift).truncatingRemainder(dividingBy: length), length)
    }

    /// The lows, mids and highs of the bar that stands at `time`, at their strongest, from 0 to 1.
    /// A bar with a kick in it is twice as tall as one where the sound only goes on, so you can count the beats.
    func bar(at time: Double, length: Double) -> SIMD3<Double> {
        let first = Int(((time - length * 0.3) * Self.perSecond).rounded()), last = Int(((time + length * 0.7) * Self.perSecond).rounded())
        guard strong > 0, last > 0, first < moments.count else { return .zero }
        var most = SIMD3<Float>.zero, hit: Float = 0
        for i in max(0, first)..<min(moments.count, max(last, first + 1)) { most = pointwiseMax(most, moments[i]); hit = max(hit, hits[i]) }
        return (most / strong).steeper(1.3) * Double(0.5 + 0.5 * hit * hit)
    }

    /// How hard a kick just hit, from 0 to 1. It falls back in a fifth of a second, so each beat stands alone.
    func kick(at time: Double) -> CGFloat {
        let now = Int(time * Self.perSecond)
        guard time >= 0, now < hits.count else { return 0 }
        return (0..<min(10, now + 1)).reduce(CGFloat(0)) { max($0, CGFloat(hits[now - $1]) * (1 - CGFloat($1) / 10)) }
    }

    /// A bass or a voice that goes on is no hit: only what is louder than the quarter of a second before it.
    mutating func findHits() {
        let force = moments.map { $0.x + 0.3 * ($0.y + $0.z) }
        let new = force.indices.map { i in force[i] - (force[max(0, i - 12)...i].min() ?? 0) }
        // Against the kicks of this song. In a song with few of them, a small sound stays small.
        let full = max(strong / 4, new.sorted()[Int(Double(max(0, new.count - 1)) * 0.95)])
        hits = full > 0 ? new.map { min(1, $0 / full) } : new
        guard let structure, let beat = structure.phrases.first, structure.beat > 0 else { return }
        // Try every place in a beat, and take the one where the lows rise the most.
        func rise(_ shift: Double) -> Float {
            stride(from: beat.truncatingRemainder(dividingBy: structure.beat) + shift, to: Double(moments.count) / Self.perSecond, by: structure.beat).reduce(Float(0)) { sum, time in
                let i = Int(time * Self.perSecond)
                return i > 0 && i < moments.count ? sum + max(0, moments[i].x - moments[i - 1].x) : sum
            }
        }
        let tries = stride(from: -structure.beat / 2, to: structure.beat / 2, by: 0.01).map { (shift: $0, rise: rise($0)) }
        guard let best = tries.max(by: { $0.rise < $1.rise }), best.rise > 1.5 * tries.reduce(0, { $0 + $1.rise }) / Float(tries.count) else { return }
        beatShift = best.shift
    }
}

nonisolated extension SIMD3<Float> {
    /// Makes the difference between quiet and loud larger, up to 1. The bands keep their size against each other.
    func steeper(_ power: Double) -> SIMD3<Double> {
        let top = Double(self.max())
        guard top > 0 else { return .zero }
        return SIMD3<Double>(self) * (Swift.min(1, pow(top, power)) / top)
    }
}
