import Foundation

/// What a song sounds like in each short step: how loud nine bands are, how hard they hit, and which notes sound.
/// Everything is kept as running sums, so the average over any stretch costs the same.
struct SongSound {
    static let bands = 9, notes = 24
    /// The steps of the spectrum where each band starts, for a window of 1,024 samples at 22,050 Hz.
    static let edges = [1, 3, 5, 8, 14, 28, 60, 120, 230, 418]

    let count: Int
    /// The average and the spread of each band over the song, on the scale of the levels.
    private(set) var usual: [Double], spread: [Double]
    private var level: [Double], hits: [Double], sums: [Double], hitSums: [Double], plain: [Double], loud: [Double]
    private var tones: [Double], toneCount: Int

    /// `levels` has nine values for each step.
    init(levels: [Float], samples: [Float]) {
        let bands = Self.bands, count = levels.count / bands
        self.count = count
        var usual = [Double](repeating: 0, count: bands), spread = usual
        for i in 0..<count { for b in 0..<bands { usual[b] += Double(levels[i * bands + b]) } }
        for b in 0..<bands { usual[b] /= Double(max(1, count)) }
        for i in 0..<count { for b in 0..<bands { let gap = Double(levels[i * bands + b]) - usual[b]; spread[b] += gap * gap } }
        for b in 0..<bands { spread[b] = (spread[b] / Double(max(1, count))).squareRoot() }

        var level = [Double](repeating: 0, count: count * bands), rise = level, hits = level
        for i in 0..<count { for b in 0..<bands { level[i * bands + b] = (Double(levels[i * bands + b]) - usual[b]) / (spread[b] + 0.05) } }
        for i in 1..<max(1, count) { for b in 0..<bands { rise[i * bands + b] = max(0, level[i * bands + b] - level[(i - 1) * bands + b]) } }
        for i in 0..<count {
            let before = max(0, i - 1) * bands, after = min(count - 1, i + 1) * bands
            for b in 0..<bands { hits[i * bands + b] = max(rise[i * bands + b], rise[before + b], rise[after + b]) }
        }
        var sums = [Double](repeating: 0, count: (count + 1) * bands), hitSums = sums
        var plain = [Double](repeating: 0, count: (count + 1) * 3), loud = [Double](repeating: 0, count: count + 1)
        for i in 0..<count {
            let at = i * bands
            for b in 0..<bands {
                sums[at + bands + b] = sums[at + b] + level[at + b]
                hitSums[at + bands + b] = hitSums[at + b] + hits[at + b]
            }
            func most(_ part: Range<Int>) -> Double { Double(part.reduce(-Float.infinity) { max($0, levels[at + $1]) }) }
            for (k, part) in [0..<4, 4..<7, 7..<9].enumerated() { plain[(i + 1) * 3 + k] = plain[i * 3 + k] + most(part) }
            loud[i + 1] = loud[i] + (0..<bands).reduce(0) { $0 + Double(levels[at + $1]) } / Double(bands)
        }
        (tones, toneCount) = Self.tones(samples)
        self.usual = usual; self.spread = spread; self.level = level; self.hits = hits
        self.sums = sums; self.hitSums = hitSums; self.plain = plain; self.loud = loud
    }

    /// The strength of the twelve notes, first for the melody and then for the bass, as running sums over every second step.
    private static func tones(_ samples: [Float]) -> ([Double], Int) {
        let size = 4_096, fft = FFT(size: size), hann = FFT.hann(size), width = AudioAnalysis.sampleRate / Double(size)
        let first = Int((60 / width).rounded(.up)), last = Int(2_100 / width)
        let place = (first...last).map { bin -> Int in
            let hertz = Double(bin) * width
            return (Int((12 * log2(hertz / 440)).rounded()) + 1_200) % 12 + (hertz < 260 ? 12 : 0)
        }
        var sums = [Double](repeating: 0, count: notes), count = 0
        var re = [Float](repeating: 0, count: size), im = re, at = 512 - size / 2
        while at + size / 2 <= samples.count {
            for i in 0..<size { let k = at + i; re[i] = k >= 0 && k < samples.count ? samples[k] * hann[i] : 0; im[i] = 0 }
            fft.transform(re: &re, im: &im)
            var now = [Double](repeating: 0, count: notes)
            for (i, note) in place.enumerated() { let b = first + i; now[note] += Double((re[b] * re[b] + im[b] * im[b]).squareRoot()) }
            for n in 0..<notes { sums.append(sums[count * notes + n] + now[n].squareRoot()) }
            count += 1
            at += 1_024
        }
        return (sums, count)
    }

    /// The steps from `a` to `b`, at least one and always inside the song.
    private func steps(_ a: Double, _ b: Double, of count: Int) -> (Int, Int) {
        let from = min(max(Int(a.rounded(.toNearestOrEven)), 0), count - 1)
        return (from, min(max(Int(b.rounded(.toNearestOrEven)), from + 1), count))
    }
    private func mean(_ sums: [Double], _ width: Int, _ a: Double, _ b: Double) -> [Double] {
        let (from, to) = steps(a, b, of: count)
        return (0..<width).map { (sums[to * width + $0] - sums[from * width + $0]) / Double(to - from) }
    }

    /// The average level of each band, compared with the whole song.
    func mean(_ a: Double, _ b: Double) -> [Double] { mean(sums, Self.bands, a, b) }
    /// How hard each band hits on average.
    func hit(_ a: Double, _ b: Double) -> [Double] { mean(hitSums, Self.bands, a, b) }
    /// How hard each band hits at one moment.
    func hit(at step: Double) -> ArraySlice<Double> {
        let i = steps(step, step, of: count).0 * Self.bands
        return hits[i..<i + Self.bands]
    }
    /// The lows, mids and highs, on the scale of the levels.
    func plain(_ a: Double, _ b: Double) -> [Double] { mean(plain, 3, a, b) }
    /// The average of all bands.
    func loudness(_ a: Double, _ b: Double) -> Double { mean(loud, 1, a, b)[0] }

    /// The notes of a stretch as two directions, melody and bass, so loudness does not count.
    func notes(_ a: Double, _ b: Double) -> [Double] {
        guard toneCount > 0 else { return [Double](repeating: 0, count: Self.notes) }
        let (from, to) = steps(a / 2, b / 2, of: toneCount)
        var out = (0..<Self.notes).map { (tones[to * Self.notes + $0] - tones[from * Self.notes + $0]) / Double(to - from) }
        for part in [0..<12, 12..<24] {
            let middle = out[part].reduce(0, +) / 12
            for n in part { out[n] -= middle }
            let length = out[part].reduce(0) { $0 + $1 * $1 }.squareRoot() + 1e-6
            for n in part { out[n] /= length }
        }
        return out
    }

    /// How much the melody and the bass change their notes at a step: 0 for the same notes on both sides.
    func turn(_ step: Double, reach: Double) -> [Double] {
        let before = notes(step - reach, step), after = notes(step, step + reach)
        return [0..<12, 12..<24].map { part in 1 - part.reduce(0) { $0 + before[$1] * after[$1] } }
    }
}
