import Foundation

/// Finds a track's tempo and key from its sound. Input is mono audio at `sampleRate`.
/// Everything here runs on this Mac and needs nothing but the samples.
public enum AudioAnalysis {
    /// The rate the Converter is asked to decode to.
    public static let sampleRate = 22_050.0

    public struct Result: Equatable, Sendable {
        public var bpm: Double?
        public var key: CamelotKey?
        /// 0 to 1: how sure Segue is. Under 0.3, check the key by ear.
        public var keyConfidence: Double
        /// 1 (calm) to 10 (peak time), or nil when the audio is too short or silent.
        public var energy: Int?
        /// What versions of Segue before 0.2 would have answered. It tells an old automatic key from one typed by hand.
        public var earlierKey: CamelotKey?
        /// The same for the tempo: what Segue would have answered before it measured tempo against rekordbox.
        public var earlierBPM: Double?

        public init(bpm: Double? = nil, key: CamelotKey? = nil, keyConfidence: Double = 0, energy: Int? = nil, earlierKey: CamelotKey? = nil, earlierBPM: Double? = nil) {
            self.bpm = bpm
            self.key = key
            self.keyConfidence = keyConfidence
            self.energy = energy
            self.earlierKey = earlierKey
            self.earlierBPM = earlierBPM
        }
    }

    /// Shorter than this and a file is a one-shot sample, not a track.
    public static let minimumSeconds = 5.0

    public static func analyse(_ samples: [Float]) -> Result {
        guard Double(samples.count) / sampleRate >= minimumSeconds else { return Result() }
        let normalized = normalize(samples)
        let onsets = Tempo.onsets(normalized)
        let tempo = Tempo.estimate(onsets)
        let key = KeyFinder.estimate(normalized)
        let earlier = KeyFinder.earlier(normalized)
        return Result(bpm: tempo, key: key?.key, keyConfidence: confidence(key?.key, second: earlier),
                      energy: Energy.estimate(samples, bpm: tempo), earlierKey: earlier,
                      earlierBPM: Tempo.earlier(onsets.all))
    }

    /// Two ways of listening that agree are nearly always right: on 25 tracks checked against rekordbox,
    /// every wrong key was one where they differed.
    static func confidence(_ key: CamelotKey?, second: CamelotKey?) -> Double {
        guard let key else { return 0 }
        guard let second else { return 0.25 }
        if key == second { return 0.9 }
        return MixMove.between(key, second)?.isCompatible == true ? 0.5 : 0.25
    }

    /// Scales the audio to a steady level so quiet and loud files behave alike.
    static func normalize(_ samples: [Float]) -> [Float] {
        var sum: Float = 0
        for s in samples { sum += s * s }
        let rms = (sum / Float(max(samples.count, 1))).squareRoot()
        guard rms > 1e-6 else { return samples }
        let gain = 0.1 / rms
        return samples.map { $0 * gain }
    }
}

/// A plain radix-2 Fourier transform. Slower than a tuned library but exact, and easy to test.
final class FFT {
    let size: Int
    private let rev: [Int]
    private let cosTable: [Float]
    private let sinTable: [Float]

    init(size: Int) {
        precondition(size > 1 && size & (size - 1) == 0, "size must be a power of two")
        self.size = size
        let bits = size.trailingZeroBitCount
        var reversed = [Int](repeating: 0, count: size)
        for i in 0..<size {
            var x = i, r = 0
            for _ in 0..<bits { r = (r << 1) | (x & 1); x >>= 1 }
            reversed[i] = r
        }
        rev = reversed
        cosTable = (0..<size / 2).map { Float(cos(2 * Double.pi * Double($0) / Double(size))) }
        sinTable = (0..<size / 2).map { Float(-sin(2 * Double.pi * Double($0) / Double(size))) }
    }

    /// In place. `re` and `im` hold `size` values each.
    func transform(re: inout [Float], im: inout [Float]) {
        let n = size
        re.withUnsafeMutableBufferPointer { re in
            im.withUnsafeMutableBufferPointer { im in
                for i in 0..<n {
                    let j = rev[i]
                    if j > i { swap(&re[i], &re[j]); swap(&im[i], &im[j]) }
                }
                var length = 2
                while length <= n {
                    let half = length / 2
                    let step = n / length
                    var start = 0
                    while start < n {
                        var k = 0
                        for j in start..<start + half {
                            let wr = cosTable[k], wi = sinTable[k]
                            let xr = re[j + half] * wr - im[j + half] * wi
                            let xi = re[j + half] * wi + im[j + half] * wr
                            re[j + half] = re[j] - xr
                            im[j + half] = im[j] - xi
                            re[j] += xr
                            im[j] += xi
                            k += step
                        }
                        start += length
                    }
                    length <<= 1
                }
            }
        }
    }

    static func hann(_ n: Int) -> [Float] {
        (0..<n).map { Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(n))) }
    }
}

enum Tempo {
    static let window = 1024
    static let hop = 256
    static let lowest = 70.0
    static let highest = 180.0
    /// Dance music sits around here. It decides between a tempo and its double or half.
    static let centre = 130.0
    static let spread = 0.9

    /// The start of new sounds over time: in the low and middle part of the spectrum, and in the kick and bass alone.
    struct Onsets {
        var all: [Double]
        var low: [Double]
    }

    static func estimate(_ samples: [Float]) -> Double? { estimate(onsets(samples)) }

    /// Beats per minute, to two decimals, or nil when the audio has no steady beat.
    ///
    /// Picked by checking 2,018 songs against rekordbox: 93 in 100 give the same tempo (within 0.1), and 96 in 100
    /// the same or its exact double or half. The earlier way gave 84 and 89.
    static func estimate(_ onsets: Onsets) -> Double? {
        let all = onsets.all
        guard all.count > 200, let low = Rhythm(onsets.low), let whole = Rhythm(all) else { return nil }
        let fps = AudioAnalysis.sampleRate / Double(hop)
        let acf = autocorrelation(smooth(all), maxLag: Int(60 / lowest * fps * 4) + 8)
        guard acf[0] > 0 else { return nil }

        // First pass: which tempo. The sound repeats after one to four beats, and the kick keeps the time.
        let steps = Int((highest - lowest) * 10) + 1
        let scores = (0..<steps).map { step in
            let bpm = lowest + Double(step) / 10
            var score = 0.0
            for beats in 1...4 { score += value(acf, at: 60 / bpm * fps * Double(beats)) / acf[0] }
            for part in [0.5, 1, 2, 4] { score += low.peak(at: bpm / 60 * part) }
            return score
        }
        let floor = scores.min() ?? 0
        var best: (bpm: Double, score: Double) = (0, 0)
        for (step, score) in scores.enumerated() {
            let bpm = lowest + Double(step) / 10
            let octaves = log2(bpm / centre) / spread
            let weighted = (score - floor) * exp(-0.5 * octaves * octaves)
            if weighted > best.score { best = (bpm, weighted) }
        }
        guard best.score > 0 else { return nil }

        // Second pass: exactly how fast. The beat is counted over the whole piece, so a small error shows.
        var fine = (bpm: best.bpm, score: -Double.infinity)
        for step in -150...150 {
            let bpm = best.bpm + Double(step) / 100
            var score = 0.0
            for part in [1.0, 2, 4] { score += whole.strength(at: bpm / 60 * part) }
            if score > fine.score { fine = (bpm, score) }
        }
        return rounded(fine.bpm, within: 0.1)
    }

    /// What Segue answered before. It tells an old automatic tempo from one that came with the file.
    static func earlier(_ envelope: [Double]) -> Double? {
        guard envelope.count > 200 else { return nil }
        let fps = AudioAnalysis.sampleRate / Double(hop)
        let acf = autocorrelation(envelope, maxLag: Int(60 / lowest * fps * 8) + 8)
        guard acf[0] > 0 else { return nil }
        var best: (bpm: Double, score: Double) = (0, -.infinity)
        var bpm = lowest
        while bpm <= highest {
            let lag = 60 / bpm * fps
            var score = 0.0
            for k in 1...4 { score += value(acf, at: lag * Double(k)) / Double(k).squareRoot() }
            let octaves = log2(bpm / 124) / 0.7
            score *= exp(-0.5 * octaves * octaves)
            if score > best.score { best = (bpm, score) }
            bpm += 0.1
        }
        guard best.score > 0 else { return nil }
        var fine = (bpm: best.bpm, score: -Double.infinity)
        var candidate = best.bpm - 0.4
        while candidate <= best.bpm + 0.4 {
            let lag = 60 / candidate * fps
            var score = 0.0
            for k in 1...8 { score += value(acf, at: lag * Double(k)) / Double(k) }
            if score > fine.score { fine = (candidate, score) }
            candidate += 0.01
        }
        return rounded(fine.bpm, within: 0.25)
    }

    /// Two decimals. A tempo this close to a whole number is one: most dance tracks are made at one.
    private static func rounded(_ bpm: Double, within limit: Double) -> Double {
        let result = (bpm * 100).rounded() / 100
        return abs(result - result.rounded()) < limit ? result.rounded() : result
    }

    /// The value between two steps of a list.
    private static func value(_ list: [Double], at place: Double) -> Double {
        let i = Int(place)
        guard i >= 0, i + 1 < list.count else { return 0 }
        let f = place - Double(i)
        return list[i] * (1 - f) + list[i + 1] * f
    }

    /// Softens the envelope a little, so a beat that falls between two steps counts as much as one on a step.
    private static func smooth(_ x: [Double]) -> [Double] {
        let radius = 6
        var kernel = (-radius...radius).map { exp(-0.5 * pow(Double($0) / 1.5, 2)) }
        let sum = kernel.reduce(0, +)
        kernel = kernel.map { $0 / sum }
        return x.indices.map { i in
            var total = 0.0
            for (k, weight) in kernel.enumerated() { total += weight * x[min(max(i + k - radius, 0), x.count - 1)] }
            return total
        }
    }

    /// How strongly the sound pulses at each speed, over the whole piece.
    private struct Rhythm {
        private let strengths: [Double]
        private let peaks: [Double]
        private let binsPerHertz: Double

        init?(_ envelope: [Double]) {
            let n = envelope.count
            guard n > 200 else { return nil }
            var size = 1
            while size < n * 8 { size <<= 1 }
            let mean = envelope.reduce(0, +) / Double(n)
            var re = [Float](repeating: 0, count: size), im = re
            for i in 0..<n {
                re[i] = Float((envelope[i] - mean) * (0.5 - 0.5 * cos(2 * Double.pi * Double(i) / Double(n - 1))))
            }
            FFT(size: size).transform(re: &re, im: &im)
            var found = (0...size / 2).map { Double((re[$0] * re[$0] + im[$0] * im[$0]).squareRoot()) }
            let level = (found.reduce(0) { $0 + $1 * $1 } / Double(found.count)).squareRoot() * 10
            guard level > 0 else { return nil }
            found = found.map { $0 / level }
            strengths = found
            // The highest value close by: the first pass moves in steps too coarse to hit every peak.
            peaks = found.indices.map { found[max(0, $0 - 4)...min(found.count - 1, $0 + 4)].max() ?? 0 }
            binsPerHertz = Double(size) / (AudioAnalysis.sampleRate / Double(hop))
        }

        func strength(at hertz: Double) -> Double { Tempo.value(strengths, at: hertz * binsPerHertz) }
        func peak(at hertz: Double) -> Double { Tempo.value(peaks, at: hertz * binsPerHertz) }
    }

    /// How much new sound starts in each step: the rise in the low and middle part of the spectrum.
    static func onsets(_ samples: [Float]) -> Onsets {
        let fft = FFT(size: window)
        let hann = FFT.hann(window)
        let binWidth = AudioAnalysis.sampleRate / Double(window)
        let highBin = Int(5_000 / binWidth)
        // Kick and bass: up to about 170 Hz.
        let lowBin = Int(170 / binWidth) + 1
        var re = [Float](repeating: 0, count: window)
        var im = [Float](repeating: 0, count: window)
        var previous = [Float](repeating: 0, count: highBin)
        var flux: [Double] = [], lowFlux: [Double] = []
        var start = 0
        while start + window <= samples.count {
            for i in 0..<window { re[i] = samples[start + i] * hann[i]; im[i] = 0 }
            fft.transform(re: &re, im: &im)
            var rise: Float = 0, lowRise: Float = 0
            for b in 1..<highBin {
                let level = log1p(0.5 * (re[b] * re[b] + im[b] * im[b]).squareRoot())
                let diff = level - previous[b]
                if diff > 0 {
                    rise += diff
                    if b < lowBin { lowRise += diff }
                }
                previous[b] = level
            }
            flux.append(Double(rise))
            lowFlux.append(Double(lowRise))
            start += hop
        }
        return Onsets(all: beatsOnly(flux), low: beatsOnly(lowFlux))
    }

    /// Takes away the slow average, so only the beats stand out.
    private static func beatsOnly(_ flux: [Double]) -> [Double] {
        let radius = 20
        var cumulative = [Double](repeating: 0, count: flux.count + 1)
        for i in 0..<flux.count { cumulative[i + 1] = cumulative[i] + flux[i] }
        return flux.indices.map { i in
            let lo = max(0, i - radius), hi = min(flux.count, i + radius + 1)
            let mean = (cumulative[hi] - cumulative[lo]) / Double(hi - lo)
            return max(0, flux[i] - mean)
        }
    }

    static func autocorrelation(_ x: [Double], maxLag: Int) -> [Double] {
        let n = x.count
        var out = [Double](repeating: 0, count: maxLag + 2)
        x.withUnsafeBufferPointer { p in
            for lag in 0...maxLag where lag < n {
                var sum = 0.0
                for i in 0..<(n - lag) { sum += p[i] * p[i + lag] }
                // Longer lags have fewer pairs; make them comparable.
                out[lag] = sum * Double(n) / Double(n - lag)
            }
        }
        return out
    }
}

enum KeyFinder {
    static let window = 16_384

    // How much each of the 12 notes belongs to a major or minor key, starting from the key's own note.
    // Profiles for electronic dance music: the key's own note and its fifth dominate.
    static let major: [Double] = [1.0, 0.0, 0.15, 0.0, 0.6, 0.25, 0.0, 0.8, 0.0, 0.2, 0.0, 0.2]
    static let minor: [Double] = [1.0, 0.0, 0.15, 0.6, 0.0, 0.25, 0.0, 0.8, 0.2, 0.0, 0.3, 0.0]
    /// Only these frequencies count: bass and low chords, not hats and vocals' overtones.
    static let lowestHz = 50.0
    static let highestHz = 800.0
    /// Dance music is mostly minor, so minor wins a close call. All of this was picked by checking 25 tracks
    /// against rekordbox: the earlier settings (8192, 70 to 1500 Hz, no lean) matched 15, these match 22.
    static let minorLean = 0.15

    private static let minorNames = ["Cm", "Dbm", "Dm", "Ebm", "Em", "Fm", "F#m", "Gm", "Abm", "Am", "Bbm", "Bm"]
    private static let majorNames = ["C", "Db", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"]

    static func estimate(_ samples: [Float]) -> (key: CamelotKey, score: Double)? {
        estimate(samples, window: window, low: lowestHz, high: highestHz, minorLean: minorLean)
    }

    static func earlier(_ samples: [Float]) -> CamelotKey? {
        estimate(samples, window: 8192, low: 70, high: 1_500, minorLean: 0)?.key
    }

    private static func estimate(_ samples: [Float], window: Int, low: Double, high: Double, minorLean: Double) -> (key: CamelotKey, score: Double)? {
        let chroma = chromagram(samples, window: window, lowestHz: low, highestHz: high)
        guard chroma.reduce(0, +) > 0 else { return nil }
        var scores: [(CamelotKey, Double)] = []
        for tonic in 0..<12 {
            if let key = CamelotKey(majorNames[tonic]) { scores.append((key, correlation(chroma, major, tonic))) }
            if let key = CamelotKey(minorNames[tonic]) { scores.append((key, correlation(chroma, minor, tonic) + minorLean)) }
        }
        scores.sort { $0.1 > $1.1 }
        guard let best = scores.first, best.1 > 0 else { return nil }
        return (best.0, best.1)
    }

    /// The strength of each of the 12 notes over the whole audio.
    static func chromagram(_ samples: [Float], window: Int, lowestHz: Double, highestHz: Double) -> [Double] {
        let hop = window / 2
        let fft = FFT(size: window)
        let hann = FFT.hann(window)
        let binWidth = AudioAnalysis.sampleRate / Double(window)
        let low = Int((lowestHz / binWidth).rounded(.up)), high = Int(highestHz / binWidth)
        // Which note each frequency bin belongs to.
        // A bin close to a note's centre counts fully; one between two notes counts for nothing.
        var weights = [Double](repeating: 0, count: high + 1)
        let notes: [Int] = (0..<high + 1).map { bin in
            guard bin >= low else { return 0 }
            let midi = 69 + 12 * log2(Double(bin) * binWidth / 440)
            weights[bin] = max(0, 1 - abs(midi - midi.rounded()) * 2)
            return ((Int(midi.rounded()) % 12) + 12) % 12
        }
        var re = [Float](repeating: 0, count: window)
        var im = [Float](repeating: 0, count: window)
        var total = [Double](repeating: 0, count: 12)
        var start = 0
        while start + window <= samples.count {
            for i in 0..<window { re[i] = samples[start + i] * hann[i]; im[i] = 0 }
            fft.transform(re: &re, im: &im)
            var frame = [Double](repeating: 0, count: 12)
            for bin in low...high {
                frame[notes[bin]] += Double((re[bin] * re[bin] + im[bin] * im[bin]).squareRoot()) * weights[bin]
            }
            let sum = frame.reduce(0, +)
            if sum > 0 { for n in 0..<12 { total[n] += frame[n] / sum } }
            start += hop
        }
        return total
    }

    /// Pearson correlation of the chroma with a profile whose first value sits on `tonic`.
    static func correlation(_ chroma: [Double], _ profile: [Double], _ tonic: Int) -> Double {
        let rotated = (0..<12).map { profile[(($0 - tonic) % 12 + 12) % 12] }
        let meanC = chroma.reduce(0, +) / 12, meanP = rotated.reduce(0, +) / 12
        var num = 0.0, dc = 0.0, dp = 0.0
        for i in 0..<12 {
            let c = chroma[i] - meanC, p = rotated[i] - meanP
            num += c * p; dc += c * c; dp += p * p
        }
        guard dc > 0, dp > 0 else { return 0 }
        return num / (dc * dp).squareRoot()
    }
}
