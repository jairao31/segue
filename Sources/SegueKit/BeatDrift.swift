import Foundation

/// The last step for suggested cues. `TrackStructure` lays one steady beat over the whole song, which is right for music
/// made on a computer. Live drums speed up and slow down, so there the real beat drifts away from that grid and a cue ends
/// up early or late. This follows the real beat from bar to bar and moves the cues of such a song onto it.
///
/// A song that keeps to the grid is never touched: its cues are right, and one odd hit says nothing about them.
struct BeatDrift {
    /// Where each bar starts on the steady grid, in seconds.
    let bars: [Double]
    /// How far the real beat is from the grid there, in seconds. Later is more than zero.
    let drift: [Double]
    /// How much the hits stand out there. 1 is no beat at all.
    let clarity: [Double]

    /// A hit starts this long before the time `TrackStructure` gives it, in every song. Only what differs from that counts.
    /// Measured in 158 songs; it belongs to `TrackStructure.lag`.
    static let usual = -0.037
    /// A smaller distance cannot be heard, and stays.
    static let least = 0.020
    /// Below this the hits are too weak to trust.
    static let clear = 3.0

    private static let window = 512, hop = 64

    /// `places` with the cues of a drifting song on the real beat. The same places when the song keeps to the grid.
    static func settle(_ places: [CuePlace], in samples: [Float], rate: Double, beat: Double) -> [CuePlace] {
        guard let first = places.map(\.time).min(), let found = BeatDrift(samples, rate: rate, beat: beat, from: first), found.wanders else { return places }
        return places.map { place in
            var place = place
            if let drift = found.drift(at: place.time), abs(drift) > least { place.time = max(0, place.time + drift) }
            return place
        }
    }

    /// Whether the beat of the song wanders: most of it is off the grid, and it has no other place where it stays.
    /// A song that stays in one or two places was made on a computer. It may have another rhythm there, but no drift.
    var wanders: Bool {
        let sure = bars.indices.filter { clarity(around: $0) > Self.clear }.map { drift[$0] }
        guard sure.count >= 16 else { return false }
        func share(near middle: Double, _ reach: Double) -> Double { Double(sure.count { abs($0 - middle) <= reach }) / Double(sure.count) }
        return share(near: 0, Self.least) < 0.6 && share(near: sure.sorted()[sure.count / 2], 0.015) < 0.5
    }

    /// How far the beat is from the grid at a moment. Nil where no beat can be heard.
    func drift(at time: Double) -> Double? {
        guard let bar = bars.indices.min(by: { abs(bars[$0] - time) < abs(bars[$1] - time) }), clarity(around: bar) > Self.clear else { return nil }
        return drift[bar]
    }

    private func clarity(around bar: Int) -> Double {
        let near = clarity[max(0, bar - 2)..<min(clarity.count, bar + 3)]
        return near.reduce(0, +) / Double(near.count)
    }

    /// `from` is the time of any bar on the grid.
    init?(_ samples: [Float], rate: Double, beat: Double, from: Double) {
        let hits = Self.hits(samples), fps = rate / Double(Self.hop), centre = Double(Self.window / 2) / rate
        let bar = beat * 4, start = from - ((from - 0.2) / bar).rounded(.down) * bar
        let count = Int((Double(samples.count) / rate - start - beat) / bar)
        guard beat > 0.2, count >= 16, !hits.isEmpty else { return nil }
        // The places tried around each beat, three tenths of a beat to both sides.
        let step = 2 / fps, reach = Int(0.3 * beat / step), tries = reach * 2 + 1
        func lag(_ n: Int) -> Double { Double(n - reach) * step }
        func hit(_ time: Double) -> Double {
            let at = (time - centre) * fps, i = Int(at.rounded(.down)), f = at - Double(i)
            guard i >= 0, i + 1 < hits.count else { return 0 }
            return Double(hits[i]) * (1 - f) + Double(hits[i + 1]) * f
        }
        let single = (0..<count).map { n in
            (0..<tries).map { k in (0..<4).reduce(0.0) { $0 + hit(start + Double(n) * bar + Double($1) * beat + Self.usual + lag(k)) } }
        }
        // Four bars together, so one missing kick changes nothing.
        let score = (0..<count).map { n in
            (0..<tries).map { k in (max(0, n - 2)..<min(count, n + 2)).reduce(0.0) { $0 + single[$1][k] } }
        }
        let level = score.map { $0.sorted()[tries / 2] + 1e-3 }
        // The best way through the song. The beat drifts slowly, so a jump costs more than it can bring.
        func worth(_ n: Int, _ k: Int) -> Double {
            let far = lag(k) / (0.15 * beat)
            return min(4, max(0, score[n][k] / level[n] - 1)) - 0.35 * far * far
        }
        let jump = max(1, Int(0.024 / step)), price = 0.9 * step / 0.006
        var best = (0..<tries).map { worth(0, $0) }, back: [[Int]] = []
        for n in 1..<count {
            var next = best, came = Array(0..<tries)
            for k in 0..<tries {
                var top = -Double.infinity
                for other in max(0, k - jump)...min(tries - 1, k + jump) {
                    let value = best[other] - price * Double(abs(other - k))
                    if value > top { top = value; came[k] = other }
                }
                next[k] = top + worth(n, k)
            }
            best = next
            back.append(came)
        }
        var way = [best.indices.max { best[$0] < best[$1] } ?? reach]
        for came in back.reversed() { way.append(came[way[way.count - 1]]) }
        way.reverse()
        bars = (0..<count).map { start + Double($0) * bar }
        drift = way.map(lag)
        clarity = (0..<count).map { score[$0][way[$0]] / level[$0] }
    }

    /// How strongly a sound starts at each moment: the rise of the lows, mids and highs in steps of 3 ms.
    private static func hits(_ samples: [Float]) -> [Float] {
        let count = (samples.count - window) / hop
        guard count > 8 else { return [] }
        let fft = FFT(size: window), hann = FFT.hann(window), edges = [1, 5, 47, 210], weights: [Float] = [2, 0.7, 0.7]
        var levels = [[Float]](repeating: [Float](repeating: 0, count: count), count: 3)
        var re = [Float](repeating: 0, count: window), im = re
        // Two moments in one transform: one in each half of the complex numbers.
        for n in stride(from: 0, to: count, by: 2) {
            let a = n * hop, b = min(n + 1, count - 1) * hop
            for i in 0..<window { re[i] = samples[a + i] * hann[i]; im[i] = samples[b + i] * hann[i] }
            fft.transform(re: &re, im: &im)
            for band in 0..<3 {
                var one: Float = 0, two: Float = 0
                for i in edges[band]..<edges[band + 1] {
                    let j = window - i
                    let ar = re[i] + re[j], ai = im[i] - im[j], br = im[i] + im[j], bi = re[j] - re[i]
                    one += (ar * ar + ai * ai) / 4
                    two += (br * br + bi * bi) / 4
                }
                levels[band][n] = log10(0.001 + one)
                if n + 1 < count { levels[band][n + 1] = log10(0.001 + two) }
            }
        }
        var out = [Float](repeating: 0, count: count)
        for band in 0..<3 {
            var rise = [Float](repeating: 0, count: count)
            for n in 4..<count { rise[n] = max(0, levels[band][n] - levels[band][n - 4]) }
            let strong = rise.sorted()[Int(Double(count - 1) * 0.99)] + 1e-6
            for n in 0..<count { out[n] += weights[band] * rise[n] / strong }
        }
        return out
    }
}
